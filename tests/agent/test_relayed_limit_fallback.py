"""A router (9router) relays an upstream's spent limit as its own 503: ``[429]: ... (reset after 38h 45m 17s)``.

Read as a passing overload, each such 503 sat out a 600 s ``Retry-After`` on the model that had just
said it is out for hours. The turn must move to the next model at once; every other 503 keeps its
retry on the same model. Error bodies are verbatim from production logs (request ids dropped).
"""

from types import SimpleNamespace
from unittest.mock import MagicMock, patch

import httpx
import openai
import pytest

from run_agent import AIAgent

_URL = "http://127.0.0.1:20129/v1"
_PRIMARY, _SAME_ACCOUNT, _OTHER = "cc/claude-opus-5-6(xhigh)", "cc/claude-opus-5-5(medium)", "cx/gpt-6-luna"
_CLAUDE_LIMIT = (
    '[claude/claude-opus-5-5(medium)] [429]: {"type":"error","error":{"type":"rate_limit_error","message":'
    '"This request would exceed your account\'s rate limit. Please try again later."}} (reset after %s)')
_CODEX_LIMIT = "[codex/gpt-6.3-astra] [429]: The usage limit has been reached (reset after 6m 1s)"


def _relayed_503(message):
    body = {"error": {"message": message}}
    response = httpx.Response(
        503, json=body, headers={"Retry-After": "600"}, request=httpx.Request("POST", f"{_URL}/chat/completions"))
    return openai.InternalServerError(f"Error code: 503 - {body}", response=response, body=body["error"])


def _agent():
    with (
        patch("tools.schemas.get_tool_definitions", return_value=[]),
        patch("tools.schemas.check_toolset_requirements", return_value={}),
        patch("agent.process_bootstrap.OpenAI"),
        patch("agent.context_compressor.get_model_context_length", return_value=200_000),
    ):
        agent = AIAgent(
            api_key="test-key", provider="custom", base_url=_URL, model=_PRIMARY, quiet_mode=True,
            skip_context_files=True, skip_memory=True,
            fallback_model=[{"provider": "custom", "model": m, "base_url": _URL} for m in (_SAME_ACCOUNT, _OTHER)],
        )
    agent.client = MagicMock()
    return agent


def _turn(agent, failures):
    """Run one turn whose first calls fail with ``failures``; returns (models called, seconds waited)."""
    failures, calls, waits = list(failures), [], []

    def api_call(_kwargs):
        calls.append(agent.model)
        if failures:
            raise _relayed_503(failures.pop(0))
        message = SimpleNamespace(content="ok", tool_calls=None)
        return SimpleNamespace(
            choices=[SimpleNamespace(message=message, finish_reason="stop")], model=agent.model, usage=None)

    def sleep(_agent, wait_time, *_args, **_kwargs):
        waits.append(wait_time)  # None: the wait completed uninterrupted

    def client_for(_provider, model=None, **_kwargs):
        return MagicMock(api_key="test-key", base_url=_URL, _custom_headers=None, default_headers=None), model

    with (
        patch.object(agent, "_interruptible_api_call", side_effect=api_call),
        patch.object(agent, "_persist_session"),
        patch.object(agent, "_save_trajectory"),
        patch.object(agent, "_cleanup_task_resources"),
        patch("agent.process_bootstrap.OpenAI", return_value=MagicMock()),
        patch("agent.turn_api_error.interruptible_backoff_sleep", side_effect=sleep),
        patch("agent.auxiliary_client.resolve_provider_client", side_effect=client_for),
        patch("agent.model_metadata.get_model_context_length", return_value=200_000),
    ):
        assert agent.run_conversation("hello")["final_response"] == "ok"
    return calls, waits


@pytest.mark.parametrize("limit", [_CLAUDE_LIMIT % "38h 45m 17s", _CODEX_LIMIT])
def test_long_relayed_limit_moves_down_the_chain_without_waiting(limit):
    agent = _agent()
    assert _turn(agent, [limit, limit]) == ([_PRIMARY, _SAME_ACCOUNT, _OTHER], [])
    # Nothing is benched: the next turn asks the primary first, so it is back as soon as the limit lifts.
    assert _turn(agent, []) == ([_PRIMARY], [])


@pytest.mark.parametrize("message", [
    _CLAUDE_LIMIT % "2s",
    "[claude/claude-opus-5-5(medium)] [502]: fetch connect timeout (reset after 13s)",
    "[codex/gpt-6.3-astra] [500]: HTTP 500 (reset after 6m 1s)",
    "service unavailable",
])
def test_other_503_retries_the_same_model(message):
    assert _turn(_agent(), [message]) == ([_PRIMARY, _PRIMARY], [600.0])


def test_exhausted_chain_still_waits():
    limit = _CLAUDE_LIMIT % "38h 45m 17s"
    calls, waits = _turn(_agent(), [limit, limit, limit])
    assert (calls, waits) == ([_PRIMARY, _SAME_ACCOUNT, _OTHER, _OTHER], [600.0])
