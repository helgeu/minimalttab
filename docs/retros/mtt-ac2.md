# Step checks: mtt-ac2

One entry per closed issue. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-30 mtt-ac2.2: setup-signing: password can echo before notarytool disables echo
- Went wrong: First fix hid notarytool error text (log_user 0).
- Slowed us: The flake failed gates on several PRs before it was raised to P1.
- Change: none
