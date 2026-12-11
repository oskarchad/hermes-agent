# ADR 0005: v1.0.2 runtime = clean upstream plus four used behaviours

Status: Accepted (Oskar, Discord 1580947121287331883 and 1580958978853306379; task t_fb7676f5)

## Context

The runtime ran upstream v0.23.0 plus 95 fork commits. Oskar asked for a fast move to upstream
v1.0.2 that keeps only behaviour that is used today and that v1.0.2 lacks (ADR 0002 overlay:
behaviours, not commits). Fork `main` stays the release source (ADR 0004).

## Decision

The candidate is upstream tag `v1.0.2` (`1b2bfa83bc7b`) plus:

| Behaviour | How it is kept |
| --- | --- |
| Block `gh pr merge` (12 profiles) and pushes to `main` (otto, wrench) | Config only: native `approvals.deny` globs replace our `approvals.deny_commands` selector, which v1.0.2 silently ignores. Supersedes ADR 0003. Mild over-blocking (e.g. a commit message ending in "push ... main") is accepted. |
| PR acceptance on a plan-limited private repo (Ecom-Dashboard "Quality gate", app 15368) | Code port: `kanban.required_pr_checks` from the Kanban root config, used when the Rules API answers the plan-limit 403. Native v1.0.2 classifies PR #1483 as `auth` without it. |
| Checkpoints never snapshot SQLite stores or sidecars | Code port: six patterns in `agent/checkpoints/manager.py` `DEFAULT_EXCLUDES` (no native config key exists). |
| otto's Honcho memory provider | Catalog plugin `honcho` (plastic-labs, pinned) replaces the old copy whose `config_schema` import fails on v1.0.2. |

Dropped deliberately: `cron.delivery_routes` (supersedes ADR 0001 in `docs/adr/`; the only
consumer, root job `flota-dziennie`, is paused), Captain inbox/receipts, per-operation goal judge,
per-card toolset limits, `DISCORD_ALLOWED_BOTS` and discord-radar in runtime, the smart-mode
`python -c` carve-out, the proxy-wrapped vision 429 fallback, the OAuth listener, the Honcho
HER-155 filter, the atomic FTS rebuild and fork CI patches. The retained-delta lists in ADR 0001
(delta) and `custom-delta-v2026.8.27.md` are history from here on.

`dashboard.sessions: legacy` keeps today's Dashboard behaviour. The Hermes webhook platform is
not enabled on any profile and no n8n workflow posts to it, so v1.0's signature rule needs no
sender change.

## Consequences

The cutover is `fork/cutover/wdroz-hermes-v1.sh`, run by the operator only. It installs
dependencies with the same tail as `hermes update` (`hermes_cli.venv_sync`,
`source_completion --finish-update`), migrates all 15 configs, applies the config delta, proves
the deny globs with the native matcher and rolls back code, databases and configs on failure.
This ADR authorizes no merge, deploy or restart.
