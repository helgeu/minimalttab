# Gotchas

Hard-won facts about this project and macOS. Add an entry each time you learn
one. Keep each entry short: the symptom, the cause, the fix.

## Tooling

- **`bd init` copies the global git hook.** It copies the global pre-commit hook
  (with fixed `/nix/store` paths) into `.beads/hooks/pre-commit` and sets
  `core.hooksPath=.beads/hooks`. Fix: this repo uses its own `.githooks/`.
  Run `scripts/install-hooks.sh` after you clone. If a `bd` command changes
  `core.hooksPath` again, run the script again.
- **`swift-format` comes with Xcode.** Call it as `xcrun swift-format`. Do not
  install it separately.
- **macOS has no `timeout` and no `python`.** Use `python3`.

## macOS

- **Accessibility permission is tied to the code signature.** An unsigned or
  ad-hoc build loses the permission after each rebuild. Always sign with the
  Apple Development certificate (team ID in `Local.xcconfig`).
- **Sandboxed apps cannot use the Accessibility API.** That is why there is no
  Mac App Store build.
- **Secure input stops event taps.** Option+Tab does not work in password fields.
