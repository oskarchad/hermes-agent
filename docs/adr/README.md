# Fork architecture decisions

This index records durable decisions for this maintained fork. It does not imply
upstream acceptance or authorize merge/deployment.

| ADR | Status | Decision |
| --- | --- | --- |
| [0001](0001-explicit-cron-delivery-binding.md) | Not in runtime since v1.0.2 | Explicit, exact-target cron transport binding |
| [0001 (delta)](../0001-retained-custom-runtime-delta.md) | Not in runtime since v1.0.2 | Retain only upstream-missing custom runtime behavior |
| [0002 (overlay)](../0002-upstream-first-overlay-update.md) | Not used for routine updates (see 0004 amendment) | Upstream-first overlay update pattern for major refactors |
| [0003 (approval)](../0003-command-aware-approval-deny.md) | Not in runtime since v1.0.2 | Opt-in command-aware approval deny |
| [0004](0004-fork-main-tracks-running-runtime.md) | Accepted, amended 2026-12-13 | Fork `main` tracks the running runtime line through one adoption merge per upstream release; `docs/ADR.md` retired |
