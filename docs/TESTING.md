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
