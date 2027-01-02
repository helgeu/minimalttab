# MinimAltTab

A minimal window switcher for macOS. Press Option+Tab to switch windows.
It runs in the menu bar. It has no Dock icon. It can check GitHub for updates, only after you turn that on or click Check for Updates.

<p align="center"><img src="docs/assets/app-icon.png" alt="MinimAltTab app icon" width="128"></p>

<p align="center"><img src="docs/assets/panel.jpg" alt="The MinimAltTab panel listing 15 open windows, one per row, with the second row selected" width="720"></p>
<p align="center"><em>The panel shows one row for each open window. The selected row is blue.</em></p>

<p align="center"><img src="docs/assets/menu.jpg" alt="The MinimAltTab status menu: version, About, Check for Updates, Check automatically, Copy Diagnostics, Show panel on, Launch at login, Quit" width="480"></p>
<p align="center"><em>The menu bar item opens this menu. It holds the settings.</em></p>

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
| Esc (Option held, panel open) | Close the panel. No change. Esc does not reach the app in front. |
| Command or Control (panel open) | Close the panel. No change. |

- The most recent window is first. The list wraps around.
- A window that never got focus goes behind the used windows, in the order it appeared.
- The panel grows with the window list, up to 80% of the display height, and at least 12
  rows (fewer on a display too short for 12). If more windows exist, the panel shows `↑ N more` and `↓ N more` lines for
  the windows above and below the visible rows. The rows scroll with the selection.
- A row shows the app icon and the window title. If the title is empty, it shows the
  app name. A row can end with `(minimized)` or `(hidden)`.
- A minimized window is restored when you choose it.
- The list holds the standard windows of all desktops (Spaces) and displays, and full-screen windows.
  See [the FAQ](#troubleshooting-and-faq) ("Does the panel show windows on all desktops and in full screen?").

## Settings

Click the menu bar item.

- **About MinimAltTab**: shows the version and build, with links to the GitHub repository,
  the releases, the issue list, and the MIT license.
- **Check for Updates…**: looks for a new version. When a scheduled check finds one, the item
  reads **Update to X.Y.Z…** and a small dot shows on the menu bar icon. Every update asks first.
- **Check automatically**: checkmark item. Off until you choose it (the first time, Sparkle asks
  once, on the second launch). The Debug build and builds without an update feed show both items off.
- **Copy Diagnostics**: puts a plain-text report on the clipboard (version, counters, and the
  log lines of the last 15 minutes). It holds no window titles and no app names, so it is safe to
  paste into a public issue. Other apps can read the clipboard, so paste it soon.
- **Show panel on**: Active display, Main display, or one named display. The choice is remembered per set of connected displays (the last 20 sets). A new set starts with Active display. "Forget other setups" clears the others.
- **Show apps without windows**: checkmark item, off by default. When on, a running app that
  has no window (for example Safari after you closed its last window) gets one row at the end of
  the list. Choosing it activates the app and asks it to open a window, like a click on its Dock icon.
- **Launch at login**: starts MinimAltTab when you log in. macOS can ask you to approve
  it in System Settings, General, Login Items & Extensions.
- **Quit MinimAltTab** (Command+Q).

The menu also shows the version and the permission state. You cannot change the
shortcut yet.

## Update

With Homebrew: quit MinimAltTab from the menu. Run `brew upgrade --cask minimalttab`. Open the app. The app also updates itself: use **Check for Updates…** in the menu. What `brew upgrade` does depends on the Homebrew version: see the FAQ "How do updates work, and what about Homebrew?".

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
If you remove MinimAltTab from the list while it runs, the menu shows Not allowed within 5 seconds
and Option+Tab stops. Allow it again; the menu shows Allowed within 2 seconds.

**The menu says Allowed, but Option+Tab does nothing.** MinimAltTab turns its key
listener on again when macOS stops it. If it still does nothing, quit
and open the app. Then remove MinimAltTab from the permission list, add it again, and open the app.

**Option+Tab does nothing in a password field.** macOS secure input blocks all key
listeners there. This is a macOS rule.

**The panel closes when the screen locks, the Mac sleeps, or you switch user.** Nothing
is switched. Press Option+Tab again after you come back.

**Does the panel show windows on all desktops and in full screen?** Yes. The list holds the
standard windows of every app on every desktop (Space) and display, windows in full screen,
minimized windows, and windows of hidden apps. Choose a row and macOS switches to the desktop
of that window and brings the window to the front. This also works while a full-screen desktop
is active and when you start MinimAltTab there. Then macOS hides the windows of other desktops
from apps, so MinimAltTab finds them with two undocumented macOS functions. Apple can change them
in a new macOS version. If macOS removes them, MinimAltTab lists only the windows that
the apps report, and a window that no app has reported since MinimAltTab started can be missing.

**A window is missing.** The list holds only standard windows. Dialogs, panels, and
tool windows are not in it. A window that an app closed or hid leaves the list. These cases are
not checked, so a window can be missing there: a minimized window or a window of a hidden app
while a full-screen desktop is active, and an app with a very large number of internal objects
(element id above 5000). Report a missing window on the
[issue tracker](https://github.com/helgeu/minimalttab/issues/new/choose) with the app name.

**Why does a window on another Space show in the list?** MinimAltTab lists windows of other
desktops and displays on purpose, so you can reach them without a desktop switch first. Choose the row
and macOS switches to that desktop.

**Why is there no App Store version?** The App Sandbox blocks the window API that the
app needs.

**Can I change the shortcut?** Not yet.

**How do updates work, and what about Homebrew?** The app asks before it installs an update and
never installs one silently. The cask sets `auto_updates true` because the app updates itself.
Homebrew 6.0.0 (June 2026) and later still upgrades such a cask with a plain `brew upgrade` when the installed
app is older than the cask, and skips it when the app is the same version or newer (Homebrew FAQ: "The default `brew upgrade`
includes the cask when the installed app appears older and skips reinstalling it when the installed app appears to be the
same version or newer."). `HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1` turns that off. Homebrew before 6.0.0 skips the cask
unless you add `--greedy`. `--greedy` always includes it. Versions before 0.3.0 have no updater: upgrade them once with
`brew upgrade --cask --greedy minimalttab`, which works on every Homebrew version.

## Privacy

The app contacts only GitHub (github.com and its download host
`release-assets.githubusercontent.com`), only to check for and download updates, and only after you
turn on Check automatically or click Check for Updates. It collects no data and sends no system profile. It writes logs only to the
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

## Acknowledgements

MinimAltTab includes [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.2
(software update framework). The app ships its license in
`MinimAltTab.app/Contents/Resources/Acknowledgements.txt`. The text follows.

```text
Copyright (c) 2006-2013 Andy Matuschak.
Copyright (c) 2009-2013 Elgato Systems GmbH.
Copyright (c) 2011-2014 Kornel Lesiński.
Copyright (c) 2015-2017 Mayur Pawashe.
Copyright (c) 2014 C.W. Betts.
Copyright (c) 2014 Petroules Corporation.
Copyright (c) 2014 Big Nerd Ranch.
All rights reserved.

Permission is hereby granted, free of charge, to any person obtaining a copy of
this software and associated documentation files (the "Software"), to deal in
the Software without restriction, including without limitation the rights to
use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of
the Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

=================
EXTERNAL LICENSES
=================

bspatch.c and bsdiff.c, from bsdiff 4.3 <http://www.daemonology.net/bsdiff/>:

Copyright 2003-2005 Colin Percival
All rights reserved

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions 
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.

--

sais.c and sais.h, from sais-lite (2010/08/07) <https://sites.google.com/site/yuta256/sais>:

The sais-lite copyright is as follows:

Copyright (c) 2008-2010 Yuta Mori All Rights Reserved.

Permission is hereby granted, free of charge, to any person
obtaining a copy of this software and associated documentation
files (the "Software"), to deal in the Software without
restriction, including without limitation the rights to use,
copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the
Software is furnished to do so, subject to the following
conditions:

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES
OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND
NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT
HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR
OTHER DEALINGS IN THE SOFTWARE.

--

Portable C implementation of Ed25519, from https://github.com/orlp/ed25519

Copyright (c) 2015 Orson Peters <orsonpeters@gmail.com>

This software is provided 'as-is', without any express or implied warranty. In no event will the
authors be held liable for any damages arising from the use of this software.

Permission is granted to anyone to use this software for any purpose, including commercial
applications, and to alter it and redistribute it freely, subject to the following restrictions:

1. The origin of this software must not be misrepresented; you must not claim that you wrote the
   original software. If you use this software in a product, an acknowledgment in the product
   documentation would be appreciated but is not required.

2. Altered source versions must be plainly marked as such, and must not be misrepresented as
   being the original software.

3. This notice may not be removed or altered from any source distribution.

--

SUSignatureVerifier.m:

Copyright (c) 2011 Mark Hamlin.

All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted providing that the following conditions
are met:
1. Redistributions of source code must retain the above copyright
   notice, this list of conditions and the following disclaimer.
2. Redistributions in binary form must reproduce the above copyright
   notice, this list of conditions and the following disclaimer in the
   documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE AUTHOR ``AS IS'' AND ANY EXPRESS OR
IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE
ARE DISCLAIMED.  IN NO EVENT SHALL THE AUTHOR BE LIABLE FOR ANY
DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS
OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING
IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE
POSSIBILITY OF SUCH DAMAGE.
```
