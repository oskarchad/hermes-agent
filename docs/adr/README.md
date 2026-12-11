# Fork architecture decisions

This index records durable decisions for this maintained fork. It does not imply
upstream acceptance or authorize merge/deployment.

| ADR | Status | Decision |
| --- | --- | --- |
| [0001](0001-explicit-cron-delivery-binding.md) | Superseded by 0005 | Explicit, exact-target cron transport binding |
| [0001 (delta)](../0001-retained-custom-runtime-delta.md) | Superseded by 0005 | Retain only upstream-missing custom runtime behavior |
| [0002 (overlay)](../0002-upstream-first-overlay-update.md) | Accepted | Upstream-first overlay update pattern for major refactors |
| [0003 (approval)](../0003-command-aware-approval-deny.md) | Superseded by 0005 | Opt-in command-aware approval deny |
| [0004](0004-fork-main-tracks-running-runtime.md) | Accepted | Fork `main` tracks the running runtime line; `docs/ADR.md` retired |
| [0005](0005-v1-0-2-clean-upstream-plus-used-behaviours.md) | Accepted | v1.0.2 runtime = clean upstream plus four used behaviours |
