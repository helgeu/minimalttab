# Scripts

| Script | Use |
|---|---|
| `install-hooks.sh` | Set `core.hooksPath=.githooks` and check that gitleaks is installed. Run once after you clone. |
| `lib.sh` | Shared helpers. Other scripts source it. |
| `gen.sh` | Generate `minimalttab.xcodeproj` from `project.yml`. |
| `build.sh` | Generate and build (Debug) into `build/`. |
| `test.sh` | Generate and run the unit tests. |
| `run.sh` | Take the run lock, build, and open the app. Stops only the instance this worktree started. Refuses next to a foreign instance. |
| `logs.sh` | Stream the app logs (subsystem `io.github.helgeu.minimalttab`). |
| `format.sh` | Format Swift files in place. `--check` only lints (strict). |
| `check.sh` | The gate: gen, format check, build, test, gitleaks, shellcheck. |
| `build-harness.sh` | Build the test fixture app `mttFixture` and the helper `mtte2e` (Debug). `check.sh` runs it. |
| `stop.sh` | Stop the MinimAltTab that this worktree started (by recorded PID). `--force` is for humans only. |
| `fixture.sh` | Control the fixture: `start [titles]`, `minimize`/`unminimize`/`close <title>`, `hide`, `unhide`, `quit`. |
| `e2e.sh` | Run end-to-end scenarios (`smoke`, `hotkey`, `windows`). Needs a GUI session and Device Control and Data Access for the terminal. Takes the run lock. Not in `check.sh`. See `docs/TESTING.md`. |
| `reset-permissions.sh` | Reset the Device Control and Data Access permission for the app. |

Set `CODE_SIGNING_ALLOWED=NO` to build without signing (CI does this).

## Test harness

- `mttFixture` (`mttFixture/`) is a normal app with titled windows. Start it with
  `--windows "Alpha,Beta,Gamma"`. It reads commands from the distributed
  notification `io.github.helgeu.mttFixture.command` (`action`, `title`).
- `mtte2e` (`mtte2e/`) prints one JSON object per call and exits non-zero on
  failure: `trusted`, `keys <spec> --expect-front-pid <pid> [--delay-ms N]`, `front`, `windows <bundle-id>`,
  `activate <bundle-id> [title]`, `modifiers` (prints held modifier flags), `fixture <action> [title]`.
  Add `--field <key>` to print one raw value (for example `front --field title`). Key spec example: `opt-down tab tab shift-tab opt-up`.
- `minimalttab --dump-windows` (Debug only) prints the window cache and MRU as
  JSON. Schema: `WindowDump` in `minimalttab/Core/WindowDump.swift`
  (`schemaVersion`, `windows`, `mru`). `windows` is the real cache. `mru` is empty until the MRU step.
- Permission: the terminal that runs `e2e.sh` (Ghostty) needs Device Control and Data Access.
  Check with `build/Build/Products/Debug/mtte2e trusted`. `e2e.sh` exits with
  code 3 and a message when the permission is missing.
- Add a scenario: write a `scenario_<name>` function in `e2e.sh` and add the
  name to the `case` list.
- Fixture window titles must be unique. The fixture and `fixture.sh start` reject duplicates.
- The key spec is validated in full before any event is posted. Held modifiers are released on error and on SIGINT/SIGTERM.
- The fixture and helper are separate targets. The app does not depend on them.
