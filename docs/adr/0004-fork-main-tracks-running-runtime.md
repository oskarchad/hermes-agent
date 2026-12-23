# ADR 0004: Fork `main` tracks the running runtime line

Status: Accepted (Oskar, Discord 1565206895629705228; task t_2313e6e4)

## Context

Fork `main` (`a8391c76`, 13 fork PR merges on upstream `79445a49`) and the
running runtime (`44fdc241`, `backup/live-*` on upstream `97a9ae8e` plus
PR30-32) diverged. `main` was not an ancestor of the runtime, so a main-only
release would have rolled the runtime back about 19.5k upstream commits, and
runtime fixes could only land as PRs against `backup/live-*` branches.

## Decision

- One adoption merge joins both histories. Its parents are the old `main` and
  the runtime commit, and its tree is the runtime tree. History is not
  rewritten and nothing is force-pushed. The two lines stay reachable from
  `preserve/main-a8391c76-t_2313e6e4` and `preserve/live-44fdc241-t_2313e6e4`.
- From then on, fork `main` is the only release source for the runtime
  checkout. New work branches from `main`, and PRs target `main`, not
  `backup/live-*`.
- Main-only custom additions are carried forward only when a real consumer
  needs them in this tree. The adoption PR records the KEEP /
  ALREADY_EQUIVALENT / RETIRED disposition for each one.
- `docs/ADR.md` is retired. Upstream deleted it (`0c0875b746`), its index
  entries are covered by this directory's `README.md`, and its remaining
  entry describes upstream plugin-manager code. It stays readable in
  history through the old `main` parent.
- Fork CI keeps the upstream workflows unchanged except for
  `github.repository == 'oskarchad/hermes-agent'` guards: standard-runner
  fallbacks (the fork has no larger hosted runners) and, in `tests.yml`,
  `timeout-minutes: 60` and `HERMES_TEST_WORKERS=4` sized for those runners.
- Main-only Honcho HER-155 noise filter (`plugins/memory/honcho`, source
  `b7a722c6`) is NOT_CARRIED and remains an OPEN GAP: the contract is still
  required, but the active consumer is the out-of-repo catalog plugin
  `profiles/otto/plugins/honcho`, which lacks the filter in the running
  runtime as well. Porting it is a separate card owned by Otto.

## Consequences

Installing the adoption merge does not change any runtime file. Upgrading
upstream stays a separate overlay decision (ADR 0002). This ADR authorizes no
merge, deploy or restart; those stay with the operator gates.

## Amendment 2026-12-13: runtime runs clean upstream releases

Oskar's update rule is now "update Hermes to the clean upstream release first, then
re-add our modules". Since v1.0.2 the runtime checkout runs the release tree with no
fork code, so `main` no longer matched the runtime (task t_08e82634).

- Each upstream update is one adoption merge into `main`: first parent the old `main`,
  second parent the release tag commit. Its tree is the release tree plus this `docs/`
  directory. `main` then fast-forwards to it through a PR. Nothing is force-pushed, and
  the earlier fork commits stay reachable through the first-parent history.
- `docs/` is the only path that may differ from the release tree. Root `AGENTS.md` stays
  upstream's, because its 12k-character cap leaves no room for the old index line.
- A custom behaviour returns only as its own PR on top of such a merge, after a check
  that a live consumer still needs it and that upstream has no native equivalent.
- The fork CI guards described above are not carried: the release workflows are taken
  as they are, and fork Actions have not run since 2026-10-08.
- ADR 0001 and docs 0001–0003 describe fork code that the runtime has not run since
  v1.0.2. They stay as history until a PR brings their behaviour back.

### Fork code on top of the release

An adoption merge takes the release tree, so it silently drops every row below. Each
update re-applies the row as its own PR, or deletes it once upstream has an equivalent.

| Behaviour | Files | Proof | Drop when |
| --- | --- | --- | --- |
| A router 503 that relays a spent limit (`[429]`, reset over 60 s) switches model at once instead of waiting 600 s (t_0dfbecab) | `agent/retry_utils.py`, `agent/turn_recovery.py` | `tests/agent/test_relayed_limit_fallback.py` | that test passes on the clean release |
