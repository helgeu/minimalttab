# Scripts

| Script | Use |
|---|---|
| `brief.sh` | `<role> <issue-id> [--pr <n>]` prints an agent brief: the task from `bd show`, the workflow file for the role (implementer, reviewer, retro, merger), the safety block copied byte for byte from `docs/ai/BRIEF.md`, and the report section. For a reviewer with `--pr` it adds the PR URL, the head sha7, and the exact review header. Tests: `scripts/tests/brief.test.sh`. |
| `build-harness.sh` | Build the test fixture app `mttFixture` and the helper `mtte2e` (Debug). `check.sh` runs it. |
| `build.sh` | Generate and build (Debug) into `build/`. |
| `check-conflicts.sh` | `[ref]` (default `HEAD`) fetches `origin/main` and runs `git merge-tree --write-tree`. Exit 1 with the list of conflicting files. The `pre-push` hook runs it for branch pushes (not `main`, not tags). It skips when git is older than 2.38. Tests: `scripts/tests/check-conflicts.test.sh`. |
| `check-guards.sh` | Fail when a script stops a process outside `terminate_pid` in `lib.sh`, or uses `pkill`/`killall`. `check.sh` runs it. |
| `check-markers.sh` | Fail when a tracked text file has a line that starts with `<<<<<<<`, `\|\|\|\|\|\|\|`, `=======` (exactly 7) or `>>>>>>>`. `--staged` checks the staged content; the `pre-commit` hook uses it. Tests: `scripts/tests/conflict-markers.test.sh` (`check.sh` runs it). |
| `check-roles.sh` | Fail when a commit in a range (default `origin/main..HEAD`, merge commits and `[bot]` authors ignored) has no valid `Agent-Role:` trailer. CI runs it in the `lint` job. |
| `check.sh` | The gate: gen, format check, build, test, gitleaks, shellcheck. The last line is `CHECK: PASS <sha7>` or `CHECK: FAIL <step> <sha7>`; the same line goes to `<git-dir>/check-result`. `review-post.sh` needs PASS for the PR head before APPROVE. Tests: `scripts/tests/check-result.test.sh`. |
| `close.sh` | Close a beads issue and record the step check. `close.sh <id> --reason <r> --went-wrong <t> --slowed <t> --change <t> [--retro <path>] [--dry-run]`. Write "nothing" for an empty answer; when all three are "nothing" it writes no entry. It appends three lines to `docs/retros/<epic-id>.md` (the parent id) in the fixed worktree `.worktrees/retros` (created through `worktree.sh` when missing) on branch `docs/retros-<epic-id>`, commits with `Agent-Role: orchestrator`, pushes, and opens a draft PR `docs: step checks for <epic-id>` when none is open. The epic retro reviews and merges that PR. The calling checkout stays clean. An issue with label `process` and a title that starts "Incident:" closes only with `--retro docs/retros/<file>.md`: the file must exist in `.worktrees/retros` or the main checkout and contain the issue id. `--dry-run` prints the git and gh commands and changes nothing. Then it runs `bd close`. |
| `e2e.sh` | Run end-to-end scenarios (`smoke`, `hotkey`, `windows`, `switch`). Needs a GUI session and Device Control and Data Access for the terminal. Takes the run lock. Not in `check.sh`. See `docs/TESTING.md`. |
| `fixture.sh` | Takes the run lock (the GUI lock). Control the fixture: `start [titles]`, `minimize`/`unminimize`/`close <title>`, `hide`, `unhide`, `quit`. |
| `format.sh` | Format Swift files in place. `--check` only lints (strict). |
| `gen.sh` | Generate `minimalttab.xcodeproj` from `project.yml`. |
| `install-hooks.sh` | Set `core.hooksPath=.githooks` and check that gitleaks is installed. Run once after you clone. |
| `lib.sh` | Shared helpers. Other scripts source it. |
| `load.sh` | `<workers 1-8> <seconds 1-60>` runs CPU workers with a hard time limit. It records the PIDs and stops them with a trap on EXIT, INT and TERM. Up to 2 workers and 2 seconds need no OK; anything larger needs the owner's OK. Tests: `scripts/tests/load.test.sh` (`check.sh` runs it locally and skips it when `CI=true`). |
| `logs.sh` | Stream the app logs (subsystem `io.github.helgeu.minimalttab`). |
| `merge-main.sh` | `<pr>` merges `origin/main` into the PR branch in a temporary detached worktree and pushes it (no force). It refuses when the merge needs manual resolution. `merge.sh` accepts the result on top of an approved head. Tests: `scripts/tests/merge-main.test.sh`. |
| `merge-mode.sh` | `fast\|strict\|status`. Write `.github/merge-mode` and set the branch protection of `main` (`docs/PLAN.md` "Merge modes"). `status` reports a mismatch. Tests: `scripts/tests/merge-mode.test.sh`. |
| `merge.sh` | `<pr> --subject <s> --body-file <f> [--dry-run] [--bd <id>]` merges a PR through the merge gate. It reads fresh PR state, refuses a draft PR (also in a dry run), refuses without an APPROVE review comment for the head commit, with a `[ ]` item in the PR body or review, or without green checks or CLEAN. It reads the mode from `.github/merge-mode` (fast: `lint` + `pr-title`, BEHIND is fine; strict: `check` + `lint` + `pr-title`, updates a BEHIND branch and needs a fresh review), arms squash auto-merge, then fast-forwards the main checkout (skips it with a warning when the checkout is dirty or not on main) and removes the PR worktree. It re-reads an UNKNOWN merge state up to 3 times and the merge commit oid up to 3 times. It prints the merge commit oid from gh; `--bd <id>` adds it to a bd note (a failed note only warns). It always tries the fast-forward, even when the oid read fails, and prints how far the checkout is behind origin/main before and after. It also accepts a head on top of the approved head when every commit between is a clean merge of `origin/main` (no manual edits) and prints "approved head A + clean merge of main". Tests: `scripts/tests/merge.test.sh`, `scripts/tests/merge-main.test.sh`. |
| `pr-title-scope.sh` | `<title>` with changed paths on stdin. Exit 1 when the type is `feat`, `fix`, or has `!` and every file is under `scripts/`, `.githooks/`, `.github/`, `.opencode/`, `.agents/`, `docs/`, or is a top-level `*.md`. The `pr-title` workflow (`.github/workflows/pr-title.yml`, also on title edits) runs it with the old and new path of each file. `merge.sh` requires `--subject` to equal the PR title, so the squash subject gets the same check. Tests: `scripts/tests/pr-title-scope.test.sh`. |
| `release.sh` | `[--version X.Y.Z] [--build N] [--keychain PATH] [--skip-notarize] [--dry-run]` builds `build/release/MinimAltTab-<v>.dmg` and `.dmg.sha256`: xcodegen, archive (Release, manual Developer ID signing, derived data in `build/`), `-exportArchive` with a generated `ExportOptions.plist` (method `developer-id`), `verify-release.sh` on the app, UDZO dmg (app + `Applications` link), `codesign --timestamp` on the dmg, `notarytool submit --wait` on the dmg, the log to `notary-log.json` (also on failure; fails unless `Accepted`), `stapler staple` and `stapler validate` on the dmg, then `verify-release.sh` (no stapler) and `spctl` on the app in the mounted dmg. Files reach `build/release/` only after every check passes. Version from GitVersion unless `--version`; build number = commit count. Sign-in: keychain profile `NOTARY_PROFILE` (default `minimalttab-notary`, made by `setup-signing.sh` or `notarytool store-credentials`); `--keychain` names a non-default keychain file (CI). Identity: the `Developer ID Application` of `APPLE_TEAM_ID`, else the first one. `--skip-notarize` writes `MinimAltTab-<v>-unnotarized.dmg` and no `.sha256`; `--dry-run` prints the commands and writes nothing. Tests (stubs): `scripts/tests/release.test.sh`. |
| `reset-permissions.sh` | Reset the Device Control and Data Access permission for the app. |
| `resume.sh` | Read only. Print owner-rule, agent-rule (`hard-rule*`, `orchestrator-*`) and RESUME memories in full, open PRs (head sha7, review verdict, stale or matching, draft, mergeable), in-progress and owner-labelled items, worktrees with dirty state, and the process/feature balance (label `deterministic` tasks are listed apart and not counted) with a warning when more than 1 process task runs per 2 feature tasks. Tests inject JSON through `MTT_RESUME_MEMORIES`, `MTT_RESUME_PRS`, `MTT_RESUME_ISSUES`: `scripts/tests/resume.test.sh`. Review header parsing lives in `scripts/review.jq`, shared with `merge.sh`. |
| `retro-lib.sh` | Pure helpers for `close.sh`. Tests: `scripts/tests/retro-lib.test.sh` (`check.sh` runs it). |
| `review-post.sh` | `<pr> <APPROVE\|CHANGES_REQUESTED> --name <reviewer> --body-file <f>` posts a review verdict. It reads the PR head sha from GitHub, writes the first line `## Review: <name> @ <sha7> — <VERDICT>` (the header comes from `review_header` in `lib.sh`), refuses a body with `[ ]`, posts with `gh pr comment`, and prints the comment URL. Reviewers post verdicts only through it. Tests: `scripts/tests/review-post.test.sh`. |
| `run.sh` | Take the run lock, build, and open the app. Stops only the instance this worktree started. Refuses next to a foreign instance. |
| `stop.sh` | Stop the MinimAltTab that this worktree started (by recorded PID). There is no stop-by-name. |
| `test.sh` | Generate and run the unit tests. |
| `vale-check.sh` | `-` (message on stdin) or `<git range>`. Runs `vale-commit` and fails on any alert, suggestions too, using the exit code and the summary line. When the summary line is missing it prints the raw output and "vale-commit output format changed", and fails. The `commit-msg` and `pre-push` hooks use it. Tests: `scripts/tests/vale-check.test.sh`. |
| `verify-release.sh` | `<app> [--notarized]` checks a built app: `codesign -vvv --deep --strict`, the `runtime` flag and `Timestamp=` in `codesign -dvv`, and no `get-task-allow` entitlement. `--notarized` adds `spctl -vvv --assess --type exec` and `xcrun stapler validate`. Exit 0 pass, 1 check failed, 2 bad arguments. Tests (fixture text): `scripts/tests/verify-release.test.sh`. |
| `worktree.sh` | `create <type>/<name> [branch]` makes `.worktrees/<type>-<name>` (branch keeps the `/`; a branch without a type prefix is refused, except with `--detach <sha>`) from `origin/main` and copies `Local.xcconfig`. `remove <name>` removes it. Refuses a branch that is checked out. Never uses `-f`. Agents create worktrees only with this script. Tests: `scripts/tests/worktree.test.sh`. |

The `commit-msg` hook rejects a commit on a branch other than `main` (and not on a detached HEAD) without a trailer line `Agent-Role: implementer|reviewer|merger|retro|planner|orchestrator|owner`. `git commit --trailer "Agent-Role: implementer"` adds it. Generated Merge, fixup and revert messages are exempt.

The `pre-push` hook runs `vale-check.sh origin/main..HEAD` and blocks on alerts. It skips with a message when `vale-commit` is not installed.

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
