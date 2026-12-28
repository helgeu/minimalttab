# Scripts

| Script | Use |
|---|---|
| `install-hooks.sh` | Set `core.hooksPath=.githooks` and check that gitleaks is installed. Run once after you clone. |
| `lib.sh` | Shared helpers. Other scripts source it. |
| `gen.sh` | Generate `minimalttab.xcodeproj` from `project.yml`. |
| `build.sh` | Generate and build (Debug) into `build/`. |
| `test.sh` | Generate and run the unit tests. |
| `run.sh` | Stop the old instance, build, and open the app. |
| `logs.sh` | Stream the app logs (subsystem `io.github.helgeu.minimalttab`). |
| `format.sh` | Format Swift files in place. `--check` only lints (strict). |
| `check.sh` | The gate: gen, format check, build, test, gitleaks, shellcheck. |
| `reset-permissions.sh` | Reset the Device Control and Data Access permission for the app. |

Set `CODE_SIGNING_ALLOWED=NO` to build without signing (CI does this).
