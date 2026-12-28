# Testing

## Two kinds of tests

1. **Unit tests: automatic.** They test pure logic in `Core/`. They run in
   `scripts/check.sh` and in CI. They must pass before each commit.
2. **Behaviour: manual, by the owner.** The app reads and controls other apps'
   windows. We do not use robots that press keys or read other windows.

## Manual check routine

1. Each issue has a short checklist in its PR.
2. The orchestrator builds the app and starts it with `scripts/run.sh`.
3. The owner does the steps and reports the result.
4. The issue closes only after the check passes.
5. A failed step becomes a new bug issue.

Agents never start the app in a way that shows a permission prompt on the
owner's Mac. Only the orchestrator starts the app for a manual check.

## Checklist: mtt-zp3.2 (Device Control and Data Access permission)

Setup: run `scripts/reset-permissions.sh`.

1. Start the app with `scripts/run.sh`.
2. A macOS prompt appears. It asks for permission.
3. Click the menu bar icon. The menu shows
   `Device Control and Data Access: Not allowed` and
   `Open Device Control and Data Access Settings…`.
4. Click `Open Device Control and Data Access Settings…`. System Settings opens
   at Privacy & Security. Tell us if it opens the wrong page.
5. Allow MinimAltTab in Device Control and Data Access.
6. Wait a few seconds. Open the menu again. It shows
   `Device Control and Data Access: Allowed`. The open-settings item is gone.
   You did not restart the app.
7. Run `scripts/run.sh` again (rebuild). The menu still shows `Allowed`.
   No new prompt appears.

## When must I allow MinimAltTab again?

| When | Allow again? | Why |
|---|---|---|
| Normal rebuilds | No | macOS ties the permission to the bundle ID and the signing certificate. Both stay the same. |
| After a rename of the app bundle | Usually no | Same bundle ID and certificate. The Settings list can show the old name for a while. If the menu says "Not allowed", allow it again. |
| During a first-start test | Yes, on purpose | `scripts/reset-permissions.sh` clears the permission so you can test the first-start request. |
| First install of a released version | Yes, once | Releases use the Developer ID certificate. macOS treats it as a different signer. |
| macOS 27.3 update | Maybe | Apple splits the Device Control and Data Access pane into two. Check the menu status after the update. |

## Checklist: mtt-zp3.4 (window cache)

Setup: start a Debug build with `scripts/run.sh`. Open some windows on the
current Space. Keep one minimized and one app hidden for the steps below.

1. Click the menu bar icon. Open the submenu `Debug: Windows (N)`.
2. Compare the list with your real windows on the current Space. Each line is
   `App — title`. Tell us about missing or extra windows. Windows on other
   Spaces can show too. This is a known limit (mtt-zp3.5 fixes it).
3. Minimize a window. Open the menu again. The line shows `[min]`.
4. Restore it. `[min]` is gone.
5. Hide an app with Cmd+H. Its lines show `[hidden]`. Show it again. The tag goes.
6. Close a window. Its line is gone. No ghost lines stay.
7. Open a new window. It appears in the list.
8. Change a title (for example, open a new Safari tab). The line updates.
9. Quit an app. All its lines go. Start an app. Its windows appear.
10. With about 20 windows open, the menu still opens fast.

## Checklist: mtt-zp3.3 (Hotkey: event tap and switcher steps)

Setup: run `scripts/run.sh`. In a second terminal, run `scripts/logs.sh`.
The log shows `event tap created` after the start. This step has no switcher
window. The app only logs what it would do. Open TextEdit with an empty document.

1. Press Option+Tab. No tab character appears in TextEdit. The log shows
   `show step=1`, then (after you release Option) `commit step=1` and `hide`.
2. Hold Option. Press Tab 3 times. Press Shift+Tab once. Release Option.
   The log shows `show step=1`, `select step=2`, `select step=3`,
   `select step=2`, `commit step=2`, `hide`.
3. Hold Option. Press Shift+Tab. The log shows `show step=-1`. Release Option.
   The log shows `commit step=-1`.
4. Hold Option and keep Tab down. The log shows more `select` lines (repeat).
5. Press Option+e, then e. TextEdit types `é`. The log shows nothing.
6. Press Command+Tab. The macOS app switcher opens as usual. The log shows nothing.
7. Press Tab alone. TextEdit types a tab. The log shows nothing.
8. Press Control+Option+Tab. TextEdit is not blocked by the app. The log shows nothing.
