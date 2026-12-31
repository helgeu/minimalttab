# Step checks: mtt-ac2

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-ac2.2: setup-signing: password can echo before notarytool disables echo
- Went wrong: First fix hid notarytool error text (log_user 0).
- Slowed us: The flake failed gates on several PRs before it was raised to P1.
- Change: none

## 2026-12-30 mtt-ac2.5: Release log leaks the signing identity through the icon script phase environment dump
- Went wrong: The icon script phase from PR #89 dumped its environment into the release log, and the mask missed the shell-escaped identity.
- Slowed us: The 0.2.0 release run was deleted.
- Change: Script phases set showEnvVars false, a guard test, extra masks.

## 2026-12-31 mtt-ac2.1: Homebrew: test the cask bump and `brew upgrade` at the first release after 0.1.0
- Went wrong: The first upgrade saw a stale local tap copy, because the owner's setup does not auto-update brew.
- Slowed us: nothing
- Change: nothing

## 2026-12-31 mtt-ac2.4: required-checks.jq: use only the newest run of each required check
- Went wrong: the fix had to merge with its own merge.sh, because main's gate had the bug it fixes; the first title used fix and failed pr-title
- Slowed us: three review rounds and a retitle
- Change: nothing
