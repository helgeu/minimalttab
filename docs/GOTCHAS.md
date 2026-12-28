# Gotchas

Hard-won facts about this project and macOS. Add an entry each time you learn
one. Keep each entry short: the symptom, the cause, the fix.

## Tooling

- **`bd init` copies the global git hook.** It copies the global pre-commit hook
  (with fixed Nix store paths) into `.beads/hooks/pre-commit` and sets
  `core.hooksPath=.beads/hooks`. Fix: this repo uses its own `.githooks/`.
  Run `scripts/install-hooks.sh` after you clone. If a `bd` command changes
  `core.hooksPath` again, run the script again.
- **`swift-format` comes with Xcode.** Call it as `xcrun swift-format`. Do not
  install it separately.
- **macOS has no `timeout` and no `python`.** Use `python3`.

## Git hooks and secrets

- **Hooks are in `.githooks/`.** `pre-commit` scans staged files with gitleaks
  and lints shell and Swift files. `commit-msg` checks Conventional Commits.
  `pre-push` scans the commits that you push. Hooks need `gitleaks` and
  `shellcheck` on PATH. A missing gitleaks stops the commit.
- **Beads sync uses `bd dolt push`, not `issues.jsonl`.** Auto-export is off
  and `.beads/issues.jsonl` is git-ignored. The export changed in every PR and
  caused conflicts. Dolt data lives in `refs/dolt/data` on the git remote.
- **GitHub secret scanning and push protection are on.** Do not bypass them.

## macOS

- **Accessibility permission is tied to the code signature.** An unsigned or
  ad-hoc build loses the permission after each rebuild. Always sign with the
  Apple Development certificate (team ID in `Local.xcconfig`).
- **Sandboxed apps cannot use the Accessibility API.** That is why there is no
  Mac App Store build.
- **Secure input stops event taps.** Option+Tab does not work in password fields.

## Test harness

- **The terminal is the responsible process for TCC.** `mtte2e` run from
  Ghostty uses the Accessibility permission of Ghostty, not of `mtte2e`.
  Without it, `AXIsProcessTrusted()` is false and `keys`, `front`, `windows`,
  and `activate` fail.
- **Posting CGEvents needs Accessibility.** `mtte2e keys` checks it first.
- **Modifier keys are `flagsChanged` events.** `mtte2e keys` posts Option and
  Shift as `flagsChanged` events with the new flag state. A key event posted
  while Option is held carries `.maskAlternate`. After `opt-up`, the flags are
  clear. An event tap must listen for `flagsChanged` to see the Option release,
  and read `event.flags` (not the key code alone). Events use one
  `.hidSystemState` source. Check for a stuck modifier with `mtte2e modifiers`.
- **`#if DEBUG` needs an explicit flag.** `project.yml` sets
  `SWIFT_ACTIVE_COMPILATION_CONDITIONS: DEBUG` for Debug. Without it,
  `--dump-windows` is not compiled in and the app starts its UI.
- **Short strings are not visible to `strings`.** Swift stores strings of 15
  bytes or less inline in code. To check that Release has no `--dump-windows`,
  run the Release binary with the flag: it must print nothing and keep running.

## Build and CI

- **`@testable import` needs `ENABLE_TESTABILITY=YES`.** xcodegen without the
  `configs:` mapping gave `NO` in Debug. `project.yml` sets it for Debug. The
  test target also needs `PRODUCT_NAME`, `TEST_HOST`, and `BUNDLE_LOADER`.
- **Use an explicit `-destination` (`platform=macOS,arch=<arch>`).** Without it,
  `build` and `test` pick different architectures and the test build fails with
  "incompatible module".
- **`Local.xcconfig` is optional.** `Config/Base.xcconfig` uses `#include?`, so
  a build without the file (CI) works.
- **The release-please version lives in `project.yml`.** The line
  `MARKETING_VERSION` has the marker `x-release-please-version`. Keep it.
- **Local Xcode prints CoreSimulator and DVT plug-in errors.** They are noise
  when the CoreSimulator framework is older than Xcode. Builds still work.
- **CI uses runner image `xcode-27` with `Xcode_27.3` (same as local).** Pin the Xcode path with
  `xcode-select`. Check the runner-images readme before you change it.
- **PRs that release-please opens with `GITHUB_TOKEN` do not start CI.** A
  required status check then blocks the merge. Use a PAT or a GitHub App token
  if this becomes a problem.
