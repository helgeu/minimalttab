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

Sign with an Apple Development certificate. The permission (see "Permissions") is tied to
the code signature. An unsigned build loses it after each rebuild.

## Permissions

MinimAltTab uses the macOS Accessibility API. It reads the window list of every app
and raises the window that you choose. It also reads the Option+Tab key press. macOS
asks you to allow this once. The name of the setting depends on the macOS version:

| macOS | Setting (System Settings, Privacy & Security) |
|---|---|
| 14 to 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override |

On macOS 27.3 and later, the menu item opens Privacy & Security and shows the steps:
click System & App Protection Override, click +, choose MinimAltTab, and click
Override System Protections, then confirm each warning and click Allow System
& App Protection Override. Choose Apps does not fit a window switcher, because the
switcher must see the windows of every app.

Apple's warning says that an app with this permission can fully control your Mac and
apps, see every window and app, and capture every keystroke. MinimAltTab uses it only to
list and raise windows. It uses no network. The code is open; you can read it.
Apple's pages: https://developer.apple.com/news/?id=oqng0zjk and https://support.apple.com/149699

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

This project is clean-room: all code, structure, and assets are original work;
sources: Apple documentation and this repo.
