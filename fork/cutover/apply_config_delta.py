"""Apply the v1.0.2 cutover config delta to ONE Hermes home through the native config writer.

    python apply_config_delta.py <hermes_home> [--root]

Idempotent. Prints the flags ``check_deny_globs.py`` must verify for this home (``--gh``/``--git``).

* ``approvals.deny_commands`` (our selector, silently ignored by v1.0.2) becomes native
  ``approvals.deny`` globs: ``gh pr merge`` -> GH, ``git push main`` -> GIT. Existing globs stay.
* ``--root`` only: drop ``cron.delivery_routes`` (flota-dziennie moves to otto, whose own Discord
  adapter delivers natively) and set ``dashboard.sessions: legacy`` (keeps today's Dashboard).
"""
import os
import sys

home, is_root = sys.argv[1], "--root" in sys.argv[2:]
os.environ["HERMES_HOME"] = home  # before any hermes import

from hermes_cli.config import atomic_config_replace, get_config_path, read_user_config_raw  # noqa: E402

# Anchored on the executable: the deny matcher projects every executable word to the start of a
# candidate, so `cd x && gh pr merge 1` still matches while quoted PR bodies do not.
GH = ["gh pr merge", "gh pr merge *", "gh -r * pr merge*", "gh --repo* pr merge*"]
GIT = ["git *push* main", "git *push* main *", "git *push*:main", "git *push*:main *",
       "git *push*+main", "git *push*+main *", "git *push*refs/heads/main", "git *push*refs/heads/main *"]
SELECTORS = {"gh pr merge": ("--gh", GH), "git push main": ("--git", GIT)}

path = get_config_path()
cfg = read_user_config_raw(path)
approvals = cfg.get("approvals") or {}
for selector in approvals.get("deny_commands") or []:
    if selector not in SELECTORS:
        sys.exit(f"{path}: unknown deny_commands selector {selector!r}; refusing to drop it")
    deny = approvals.setdefault("deny", [])
    deny.extend(g for g in SELECTORS[selector][1] if g not in deny)
if "deny_commands" in approvals:
    del approvals["deny_commands"]
if is_root:
    cron = cfg.get("cron") or {}
    cron.pop("delivery_routes", None)
    cfg.setdefault("dashboard", {})["sessions"] = "legacy"
atomic_config_replace(path, cfg)
# Derived from the written globs, so a rerun reports the same expectations.
deny = set(approvals.get("deny") or [])
print(" ".join(flag for flag, globs in SELECTORS.values() if set(globs) <= deny))
