# MinimAltTab

A minimal window switcher for macOS. Press Option+Tab to switch windows.
It runs in the menu bar. It has no Dock icon. It uses no network.

<p align="center"><img src="docs/assets/app-icon.png" alt="MinimAltTab app icon" width="128"></p>

## Install

You need macOS 14 or later. The app runs on Apple silicon and on Intel Macs.

1. Open the [latest release](https://github.com/helgeu/minimalttab/releases/latest).
2. Download `MinimAltTab-X.Y.Z.dmg`.
3. Optional: download `MinimAltTab-X.Y.Z.dmg.sha256` to the same folder. Run
   `cd ~/Downloads` and then `shasum -a 256 -c MinimAltTab-X.Y.Z.dmg.sha256`. The output must say `OK`.
4. Open the dmg. Drag `MinimAltTab` to the `Applications` shortcut.
5. Eject the dmg. Open `MinimAltTab` from Applications.

### Install with Homebrew

```bash
brew install --cask helgeu/tap/minimalttab
```

The cask lives in [helgeu/homebrew-tap](https://github.com/helgeu/homebrew-tap).

## First run

MinimAltTab needs one permission. It reads the window list of every app. It raises the
window that you choose. It reads the Option+Tab key press. The menu bar item shows the
state. Click the menu bar item to see it. If the state is Not allowed, click `Open ... Settings` in the menu.

The name of the setting depends on your macOS version:

| macOS | Setting (System Settings, Privacy & Security) |
|---|---|
| 14 to 26 | Accessibility |
| 27.0 to 27.2 | Device Control and Data Access |
| 27.3 and later | System & App Protection Override |

Steps for macOS 14 to 27.2: turn on MinimAltTab in the list. Click `+` if it is not there.

Steps for macOS 27.3 and later:

1. Click System & App Protection Override.
2. Click `+`. Choose MinimAltTab.
3. Click Override System Protections. Do not click Choose Apps. MinimAltTab must see
   the windows of every app.
4. Click OK next to each warning.
5. Click Allow System & App Protection Override. Enter your password.

Apple says that an app with this permission can control your Mac and apps, see every
window, and read every key press. MinimAltTab uses it only to list and raise windows.
The code is open. You can read it.
Apple's pages: <https://developer.apple.com/news/?id=oqng0zjk> and <https://support.apple.com/149699>.

## Use

| Key | Action |
|---|---|
| Option+Tab | Open the panel. Select the next window. |
| Option+Shift+Tab | Open the panel. Select the previous window. |
| Tab (Option held) | Select the next window. |
| Shift+Tab (Option held) | Select the previous window. |
| Release Option | Go to the selected window. |
| Command or Control (panel open) | Close the panel. No change. |

- The most recent window is first. The list wraps around.
- The panel grows with the window list, up to 80% of the display height, and at least 12
  rows (fewer on a display too short for 12). If more windows exist, the panel shows `↑ N more` and `↓ N more` lines for
  the windows above and below the visible rows. The rows scroll with the selection.
- A row shows the app icon and the window title. If the title is empty, it shows the
  app name. A row can end with `(minimized)` or `(hidden)`.
- A minimized window is restored when you choose it.
- The list holds the standard windows of all Spaces and full-screen windows. Some apps report only
  the windows of the current Space; see [the FAQ](#troubleshooting-and-faq) ("A window is missing").

## Settings

Click the menu bar item.

- **About MinimAltTab**: shows the version and build, with links to the GitHub repository,
  the releases, the issue list, and the MIT license.
- **Show panel on**: Active display, Main display, or one named display. The choice is remembered per set of connected displays (the last 20 sets). A new set starts with Active display. "Forget other setups" clears the others.
- **Launch at login**: starts MinimAltTab when you log in. macOS can ask you to approve
  it in System Settings, General, Login Items & Extensions.
- **Quit MinimAltTab** (Command+Q).

The menu also shows the version and the permission state. You cannot change the
shortcut yet.

## Update

With Homebrew: quit MinimAltTab from the menu. Run `brew upgrade --cask minimalttab`. Open the app.

Without Homebrew:

1. Quit MinimAltTab from the menu.
2. Install the new version as in "Install". Replace the old app.
3. Open the app.

You keep your settings. macOS normally keeps the permission for an update signed by the
same developer. If the menu says Not allowed, remove MinimAltTab from the list and add it again.

## Uninstall

With Homebrew: quit MinimAltTab from the menu. Run `brew uninstall --cask --zap minimalttab`.
`--zap` also removes the settings file. Then remove the permission:
`tccutil reset Accessibility io.github.helgeu.minimalttab`.

Without Homebrew:

1. Turn off Launch at login in the menu. Then quit MinimAltTab from the menu.
2. Delete `MinimAltTab` from Applications.
3. Optional: remove the permission and the settings:

   ```bash
   tccutil reset Accessibility io.github.helgeu.minimalttab
   defaults delete io.github.helgeu.minimalttab
   ```

## Troubleshooting and FAQ

**The menu says Not allowed.** Follow "First run". Use the setting name for your macOS version.

**The menu says Allowed, but Option+Tab does nothing.** MinimAltTab turns its key
listener on again when macOS stops it. If it still does nothing, quit
and open the app. Then remove MinimAltTab from the permission list, add it again, and open the app.

**Option+Tab does nothing in a password field.** macOS secure input blocks all key
listeners there. This is a macOS rule.

**A window is missing.** The list holds only standard windows. Dialogs, panels, and
tool windows are not in it. Some apps tell macOS only about the windows of the current Space. MinimAltTab remembers
a window that it has seen. It keeps the window while macOS still answers for it and the app has
not closed it, also when the app stops listing it (for example after a full-screen window
opens a new Space). A window that MinimAltTab never saw on the current Space can be missing.
This can differ per app. macOS has no public way to list such windows.

**Why is there no App Store version?** The App Sandbox blocks the window API that the
app needs.

**Can I change the shortcut?** Not yet.

## Privacy

MinimAltTab has no network code. It collects no data. It writes logs only to the
macOS system log. Your settings are in the macOS user defaults for
`io.github.helgeu.minimalttab`.

## Support and feedback

Report a bug or ask a question in the
[issue tracker](https://github.com/helgeu/minimalttab/issues/new/choose). Say your macOS
version and the MinimAltTab version from the menu.

## Develop

See `CONTRIBUTING.md`.

## License

MIT. See `LICENSE`.
