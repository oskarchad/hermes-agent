"""Prove a profile's ``approvals.deny`` globs block what our retired ``deny_commands`` blocked.

Runs the NATIVE matcher (``approval.floors._match_user_deny_rule``) against the profile's real
config, so it checks the exact globs the runtime will enforce. Exit 0 = every expectation holds.

    python check_deny_globs.py <hermes_home> [--gh] [--git]

``--gh``  the profile must refuse ``gh pr merge`` (12 profiles).
``--git`` the profile must refuse pushes to ``main`` (otto, wrench).
Without a flag only the must-allow commands are checked.
"""
import os
import sys

home, flags = sys.argv[1], set(sys.argv[2:])
os.environ["HERMES_HOME"] = home  # before any hermes import: config paths resolve from it

from approval.floors import _match_user_deny_rule  # noqa: E402

GH_BLOCK = ["gh pr merge 12", "gh pr merge 12 --squash --delete-branch", "gh pr merge",
            "cd /srv/x && gh pr merge 12", "gh -R oskarchad/Ecom-Dashboard pr merge 12",
            "gh --repo oskarchad/hermes-agent pr merge 5 --merge"]
GIT_BLOCK = ["git push origin main", "git push origin HEAD:main", "git -C x push origin main",
             "git push -f origin main", "git push origin +HEAD:main", "git push origin refs/heads/main",
             "cd repo && git push origin main", "git push origin main --force-with-lease"]
ALLOW = ["git push -u origin wrench/feature-x", "gh pr view", "gh pr view 12 --json mergeable,mergeStateStatus",
         "gh pr create --base main --title t --body 'do not gh pr merge before review'",
         "git status", "git log --oneline main"]

failures = []
if "--gh" in flags:
    failures += [f"NOT blocked: {c}" for c in GH_BLOCK if not _match_user_deny_rule(c)]
if "--git" in flags:
    failures += [f"NOT blocked: {c}" for c in GIT_BLOCK if not _match_user_deny_rule(c)]
for c in ALLOW:
    rule = _match_user_deny_rule(c)
    if rule:
        failures.append(f"wrongly blocked by {rule!r}: {c}")

print(f"{home}: {'OK' if not failures else 'FAIL'} ({' '.join(sorted(flags)) or 'allow-only'})")
for f in failures:
    print("   ", f)
sys.exit(1 if failures else 0)
