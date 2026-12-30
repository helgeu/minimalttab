# Gotchas

- Hard-won facts about this project and macOS. Add an entry each time you learn one. Keep each entry on one line, short: the symptom, the cause, the fix.

## Tooling

- **`bd init` copies the global git hook.** It copies the global pre-commit hook (with fixed Nix store paths) into `.beads/hooks/pre-commit` and sets `core.hooksPath=.beads/hooks`. Fix: this repo uses its own `.githooks/`. Run `scripts/install-hooks.sh` after you clone. If a `bd` command changes `core.hooksPath` again, run the script again.
- **`swift-format` comes with Xcode.** Call it as `xcrun swift-format`. Use that copy.
- **macOS has no `timeout` and no `python`.** Use `python3`.

## Git hooks and secrets

- **Hooks are in `.githooks/`.** `pre-commit` scans staged files with gitleaks and lints shell and Swift files. `commit-msg` checks Conventional Commits. `pre-push` scans the commits that you push. Hooks need `gitleaks` and `shellcheck` on PATH. A missing gitleaks stops the commit.
- **Beads sync uses `bd dolt push`, not `issues.jsonl`.** Auto-export is off and `.beads/issues.jsonl` is git-ignored. The export changed in every PR and caused conflicts. Dolt data lives in `refs/dolt/data` on the git remote.
- **GitHub secret scanning and push protection are on.** Remove the secret and push again.

## macOS

- **The permission is tied to the code signature.** An unsigned or ad-hoc build loses the permission after each rebuild. Sign every build with the Apple Development certificate (team ID in `Local.xcconfig`).
- **Sandboxed apps cannot use the AX window API.** That is why there is no Mac App Store build.
- **"Accessibility" is now "Device Control and Data Access".** macOS 27.0 to 27.2 renamed the pane (System Settings → Privacy & Security). The TCC service (`kTCCServiceAccessibility`, `tccutil reset Accessibility`) and the APIs (`AXIsProcessTrusted*`) keep the old name. User text uses the new name. macOS 27.3 splits the pane in two. Check the name, the URL, and which pane the app needs when we move to 27.3. Sources: https://lapcatsoftware.com/articles/2026/12/2.html and https://tidbits.com/2026/12/08/macos-27-3-makes-app-permissions-scarier-and-more-confusing/
- **Settings URL.** `x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility` opens the pane on 27.2.1 (reported in https://github.com/BlueBubblesApp/bluebubbles-server/issues/902). The code keeps fallbacks. Test URLs only off the owner's Mac (`open` shows UI).
- **`DEBUG` is not set by default.** `project.yml` sets `SWIFT_ACTIVE_COMPILATION_CONDITIONS: DEBUG` for Debug only.
- **The window cache lists windows of all Spaces.** `kAXWindowsAttribute` returns windows from other Spaces for many apps. The cache keeps all of them. Start-up seeding (mtt-zp3.5) puts the on-screen windows of the current Space first. Windows of other Spaces follow. Exact current-Space filtering is not done.
- **Minimized windows and windows of hidden apps report subrole `AXDialog`.** Seen on macOS 27.0.1 (CI recording) and 27.2.1. AX still lists these windows. A filter for `AXStandardWindow` alone drops them. The cache remembers the subrole of each window while it is visible. When the window is minimized or its app is hidden and reports `AXDialog`, the remembered subrole decides: a real dialog stays out, a standard window stays in. Without history the window is accepted. Recorded fixtures: `minimalttabTests/Fixtures` (`scripts/e2e.sh record`).
- **A hung app leaves the cache responsive.** Each app has its own serial queue and AX messaging timeout (0.25 s). A failed read keeps the old windows of that app. The main thread applies results and leaves AX calls to the workers.
- **Cache ids are per session.** The worker assigns `pid << 32 | counter` and matches AX elements with `CFEqual`. The real window number is `windowID` (from `_AXUIElementGetWindow`, looked up with `dlsym`; nil when missing).
- **Start-up order seeds once.** After every app has delivered its first window list (or after 3 s), the order of `CGWindowListCopyWindowInfo` (on-screen, layer 0) ranks the visible windows. Minimized, hidden, and other-Space windows follow.
- **A new `AXObserver` can fail early after app launch.** A failed read retries with back-off (0.5 s, 1 s, 2 s, ... max 10 s) until it works. The old windows stay meanwhile. The log says when an app is unresponsive.
- **Login item pane name.** `SMAppService.mainApp` shows in System Settings → General → Login Items & Extensions (macOS 15 to 27). Status `requiresApproval` means the owner turned the item off there; `register()` does not turn it on again. Use `SMAppService.openSystemSettingsLoginItems()` to open the pane. The background list heading differs by version (App Background Activity on 26, Background App Activity on 27.2); the code names only the pane. The code opens the pane with `SMAppService.openSystemSettingsLoginItems()` (Apple API, no URL string). Sources: https://support.apple.com/guide/mac-help/change-login-items-extensions-settings-mtusr003/27/mac/27 and https://developer.apple.com/documentation/servicemanagement/smappservice/opensystemsettingsloginitems()
- **Secure input stops event taps.** Option+Tab does not work in password fields.
- **The panel must not activate the app.** The panel is a `.nonactivatingPanel` with `orderFrontRegardless`. It never becomes key, so the front app keeps focus and the `mtte2e` key guard stays valid.
- **Focus needs more than `NSRunningApplication.activate()`.** MinimAltTab is not the front app, so a plain `activate()` can be refused. The focus plan also sets the app's `AXFrontmost`, raises the window, and sets it main. Un-minimize is asynchronous: the worker waits until `AXMinimized` is false before the raise.

## Test harness

- **`NSWorkspace.frontmostApplication` can be stale in a CLI tool.** `mtte2e keys` reads the front PID from AX (`kAXFocusedApplicationAttribute`) before each key event.

- **The terminal is the responsible process for TCC.** `mtte2e` run from Ghostty uses the Accessibility permission of Ghostty, not of `mtte2e`. Without it, `AXIsProcessTrusted()` is false and `keys`, `front`, `windows`, and `activate` fail.
- **Posting CGEvents needs Accessibility.** `mtte2e keys` checks it first.
- **Modifier keys are `flagsChanged` events.** `mtte2e keys` posts Option and Shift as `flagsChanged` events with the new flag state. A key event posted while Option is held carries `.maskAlternate`. After `opt-up`, the flags are clear. An event tap must listen for `flagsChanged` to see the Option release, and read `event.flags` (not the key code alone). Events use one `.hidSystemState` source. Check for a stuck modifier with `mtte2e modifiers`.
- **Option+E depends on the keyboard layout.** On a dead-key layout it gives `é` after the next `e`. On Norwegian it gives `é` at once. The `hotkey` scenario only checks that the text starts with `é`.
- **`log` is a zsh builtin.** Use `/usr/bin/log`.
- **PID reuse can make a stale lock look live.** The lock checks only that the owner PID is alive (`kill -0`). If the OS reuses the PID for another process, a dead owner looks alive and the lock waits until the timeout. Remove such a lock by hand after you check the owner (`${TMPDIR}minimalttab-run.lock/owner`).
- **Stop processes by recorded PID.** A kill by name stopped the owner's test instance. Scripts record PIDs and check the binary path before a stop.
- **`#if DEBUG` needs an explicit flag.** `project.yml` sets `SWIFT_ACTIVE_COMPILATION_CONDITIONS: DEBUG` for Debug. Without it, `--dump-windows` is not compiled in and the app starts its UI.
- **Short strings are not visible to `strings`.** Swift stores strings of 15 bytes or less inline in code. To check that Release has no `--dump-windows`, run the Release binary with the flag: it must print nothing and keep running.

## Build and CI

- **`@testable import` needs `ENABLE_TESTABILITY=YES`.** xcodegen without the `configs:` mapping gave `NO` in Debug. `project.yml` sets it for Debug. The test target also needs `PRODUCT_NAME`, `TEST_HOST`, and `BUNDLE_LOADER`.
- **Use an explicit `-destination` (`platform=macOS,arch=<arch>`).** Without it, `build` and `test` pick different architectures and the test build fails with "incompatible module".
- **`Local.xcconfig` is optional.** `Config/Base.xcconfig` uses `#include?`, so a build without the file (CI) works.
- **GitVersion computes the version from git history.** `GitVersion.yml` sets the rules. No file holds the version, so `MARKETING_VERSION` in `project.yml` is a placeholder. The release step passes the computed version to the build.
- **Keep `label: ''` on the `main` branch in `GitVersion.yml`.** An empty label gives a clean `X.Y.Z` on `main`. Any other value gives a prerelease on `main`.
- **GitVersion needs `fetch-depth: 0` in `actions/checkout`.** A shallow clone has no history and no tags, so the version is wrong.
- **The macOS runner (`xcode-27`) can queue for a long time.** A job may show "not acquired" or stay queued while the Linux jobs finish. Only the `check` job needs macOS; `lint` and `pr-title` run on `ubuntu-latest`. Wait or re-run `check`; keep Swift work on macOS.
- **The first tag starts the bumps.** Until a tag exists, every build gives `0.1.0` (`next-version`). The release step `mtt-zp3.9` creates the first tag.
- **Mode names changed meaning in GitVersion 6.** `ContinuousDeployment` gives a plain `X.Y.Z` on every commit. `ContinuousDelivery` gives `X.Y.Z-<label>.N`. Use `ContinuousDelivery` on `feature` to get `-preview.N`.
- **Local Xcode prints CoreSimulator and DVT plug-in errors.** They are noise when the CoreSimulator framework is older than Xcode. Builds still work.
- **CI uses runner image `xcode-27` with `Xcode_27.3` (same as local).** Pin the Xcode path with `xcode-select`. Check the runner-images readme before you change it.
- **CI shellcheck can be newer than local.** CI had 0.12.0 and local had 0.11.0; 0.12 flags `grep -q` in a pipe (SC2337). Use `<<<` or `[[ =~ ]]` instead of a pipe. Compare `shellcheck --version` first.
- **Guards block commands for agents, not for scripts.** The guard plugin (`.opencode/plugins/guards/`) refuses `git worktree add`, `gh pr merge`, and similar commands. A script may call them inside. Agents call the script (`scripts/worktree.sh`, `scripts/merge.sh`).
- **The guard plugin does not scan the diff text of the `patch` tool.** A patch to `/tmp` passes. This gap is accepted. The `edit` and `write` tools are checked.
- **The orchestrator agent cannot pipe.** Each piped part must match the allowlist. Use `--json` and `--jq` flags (for example `gh pr list --json number,title`) instead of `| head`.
- **Worktree sessions may read the main checkout.** `opencode.jsonc` allows `~/git/github/minimalttab/*` as an external directory for this reason.
- **Every gate step must fail when its tool fails.** Use `set -euo pipefail`, never `|| true`, and never pipe a tool through a filter that hides its exit code. `scripts/test.sh` also reads the `.xcresult` and fails when a test fails or when 0 tests ran.
- **Scripts run on macOS (BSD) and on the Linux CI runner (GNU).** Use only portable tools: edit a file through a temp file and `mv -f`, or through bash string replacement. Use the same `stat` and `date` flags on both systems (BSD `sed -i ''`, `stat -f`, `date -j` fail on GNU).
- **zsh does not word-split `$VAR`.** `kill $PIDS` passes one argument (`"1 2 3"`) and fails in zsh, so the processes keep running. Store PIDs in an array (`pids+=("$!")`) and loop: `for pid in "${pids[@]}"; do ...; done`. Incident `mtt-zp3.84` leaked 16 `yes` processes this way.
- **GitHub ignores `.gitattributes` merge drivers.** `scripts/README.md` and `docs/GOTCHAS.md` use `merge=union`, so a local `git merge origin/main` keeps both sides' added lines. GitHub's PR check does not read the driver and can still show the PR as conflicting. Run `git merge origin/main` locally and push; the PR then clears. Keep one entry per line in these files, and let `scripts/tests/readme-sorted.test.sh` catch wrong row order. Source: the discussion https://github.com/orgs/community/discussions/9288 is a user feature request. A commenter quotes a 2017 GitHub Support email there: "GitHub doesn't consider user-defined .gitattributes files". Measured: https://github.com/commandprompt/pgcolumnar/issues/1116.
- **The Accessibility permission follows the code signature.** A Developer ID build needs a new Accessibility grant once after the switch from Apple Development. Release sets `CODE_SIGN_INJECT_BASE_ENTITLEMENTS=NO` (no `get-task-allow`) and `OTHER_CODE_SIGN_FLAGS=--timestamp`; the release step passes `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` to `xcodebuild`. Check a build with `scripts/verify-release.sh <app>`.
- **OpenSSL 3 and later makes a `.p12` that macOS may not import.** Its default PKCS#12 encryption (AES-256-CBC, PBKDF2) can fail in `security import`, also on the CI runner. Add `-legacy` to `openssl pkcs12 -export`, or use the macOS LibreSSL at `/usr/bin/openssl`. Measured in the PR #74 review: OpenSSL 4.1.1 `pkcs12 -export -legacy` writes a SHA-1 MAC and 3DES/RC2 bags that `/usr/bin/openssl` (LibreSSL 3.3.6) reads. A real `security import` of the `.p12` on the runner is tested in mtt-zp3.132. `scripts/setup-signing.sh` detects the version and adds `-legacy`. `security import -P <password>` puts the password in argv, so the script imports the key and the certificate as separate PEM files instead.
- **OpenSSL 3 and later `genrsa` writes PKCS#8; `security import -f openssl` rejects it.** Measured with OpenSSL 4.1.1 (Homebrew): `SecItemImport` returned -25257 ("Unknown format in import") for a PKCS#8 key with the openssl format hint, and status 0 without a hint. Import a private key without `-f` (see `scripts/setup-signing.sh`). Reviewer measurement on PR #74.
- **Apple allows at most 5 Developer ID Application certificates.** A script that fails after the certificate is issued wastes one. `scripts/setup-signing.sh` imports the key into the keychain before the CSR upload, sets the certificate secrets before the notary steps, and resumes with `--cer <path>` or `--skip-cert`.
- **`hdiutil create` and `attach` print a deprecation warning on current macOS.** They still work and make a UDZO dmg; the suggested `diskutil image` has other flags. `release.sh` keeps `hdiutil`, which the Apple packaging guide documents. `release.sh` reads `.status` from the `notarytool submit` JSON and fails unless it is `Accepted`, whatever the exit code. `notarytool` takes a password only as a literal or through `--keychain-profile`; there is no `@env:` form. Only the dmg is stapled, so `stapler validate` runs on the dmg and never on the app inside it.
- **`security export -t identities` exports every identity of the keychain.** It has no single-identity form (types: certs, allKeys, pubKeys, privKeys, identities, all), and `security` has no command to delete a lone private key (only `delete-identity`, `delete-certificate`). `scripts/setup-signing.sh` warns and asks before it exports, keeps only the matching cert and key, and prints the key's SHA-1 label when a run stops before a certificate is paired.
