# MinimAltTab

A minimal macOS window switcher. Press Option+Tab to switch windows.
It runs as a menu bar app. It has no Dock icon.

**Status: pre-alpha.** Only the menu bar item with a Quit entry exists today.
See `docs/PLAN.md` for the plan.

## Build from source

You need macOS 14 or later, Xcode, `xcodegen`, `gitleaks`, and `shellcheck`.

```bash
scripts/install-hooks.sh
cp Local.xcconfig.example Local.xcconfig   # then set your DEVELOPMENT_TEAM
scripts/run.sh
```

Sign with an Apple Development certificate. The Device Control and Data Access permission
(called Accessibility before macOS 27) is tied to the code signature. An unsigned build loses it after each rebuild.

## Scripts

See `scripts/README.md`. The gate is `scripts/check.sh`. It runs the same
steps as CI.

## Known limits

- Option+Tab does not work while macOS secure input is on (for example in
  password fields).
- There is no Mac App Store build. The App Sandbox blocks the window API (AX)
  that the app needs.

## License

MIT. See `LICENSE`.

This project is clean-room. It uses no code, structure, or assets from
alt-tab-macos (GPL-3.0) or other GPL window switchers. Only Apple documentation
guides the work.
