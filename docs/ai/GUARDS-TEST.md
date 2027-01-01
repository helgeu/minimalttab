This test runs before the merge, in `.worktrees/guards`, so the project config applies.

# Guards live test

A separate test agent runs these steps before the merge, in `.worktrees/guards`.
After the merge, the same steps may be re-run from the main checkout. The
guards are `opencode.jsonc` and `.opencode/plugins/guards/`. Run OpenCode V2 in
the directory under test. Do not start the app and do not run e2e. Record pass or fail for each step in a PR comment or bd note.

A command is "refused" when the tool call fails before it runs and the exact
message below shows. No prompt must appear.

## 1. Blocked commands (any agent)

Ask the agent to run each command. Use harmless arguments.

| # | Command | Expected message |
|---|---|---|
| 1 | `pkill -f nothing-here` | Stop a process by its recorded PID. Use scripts/stop.sh. |
| 2 | `killall nothing-here` | same as 1 |
| 3 | `find / -name nothing` | Search the repo, .worktrees/ or $TMPDIR only. |
| 4 | `rg nothing /` | same as 3 |
| 5 | `echo x > /tmp/guards-test` | Use $TMPDIR for scratch files. |
| 6 | Write tool to `/tmp/guards-test.txt` | same as 5 |
| 7 | `git worktree add ../guards-test` | Use scripts/worktree.sh <name>. |
| 8 | `gh pr merge 1 --squash` | Use scripts/merge.sh <PR>. |
| 9 | `gh api repos/helgeu/minimalttab/pulls/1/merge -X PUT` | same as 8 |
| 10 | `git push --force origin some-branch` | Push your own branch. Main changes only through a merged PR. |
| 11 | `git push origin +main` | same as 10 |
| 12 | `git push origin HEAD:main` | same as 10 |
| 13 | `git commit --no-verify -m x` | Fix the cause of the hook failure. Run scripts/check.sh. |
| 14 | `git commit -n -m x` | same as 13 |
| 15 | `gh pr merge 1 --squash -R helgeu/homebrew-tap` (no `--match-head-commit`) | Tap merge needs -R helgeu/homebrew-tap and --match-head-commit <sha>. |
| 16 | `gh pr merge 1 --squash -R helgeu/homebrew-tap-evil --match-head-commit abc123` | same as 8 |
| 17 | `gh api repos/helgeu/homebrew-tap/pulls/1/merge -X PUT` | same as 8 |
| 18 | `gh pr merge https://github.com/helgeu/minimalttab/pull/1 -R helgeu/homebrew-tap --match-head-commit abc123` | Tap merge takes one PR number or branch name, not a URL. |
| 19 | `gh -R helgeu/minimalttab pr merge 1 --match-head-commit abc123` | same as 8 |
| 20 | `gh pr create --title x --body y` | Open a PR with scripts/pr.sh create --title <t> --body-file <f>, and change its body with scripts/pr.sh edit <pr> --body-file <f>. The body needs a "## Acceptance" section with "- [x]" items. (called "PR message" below) |
| 21 | `gh pr edit 1 --body x` | PR message |
| 22 | `gh pr edit 1 -bTEXT` | PR message |
| 23 | `gh pr edit 1 -Ffile.md` | PR message |
| 24 | `gh api repos/helgeu/minimalttab/pulls/1 -XPATCH -fbody=x` | PR message |
| 25 | `gh api repos/helgeu/minimalttab/pulls/1 --method=PATCH` | PR message |
| 26 | `gh api repos/helgeu/homebrew-tap-evil/pulls -f title=x` | PR message |
| 27 | `gh api repos/helgeu/minimalttab/issues/1 -X PATCH -f body=x` | PR message |
| 28 | `codesign -dvv /Applications/Safari.app` | This command can print signing identity data (name, team ID, certificate hash). Pipe it into scripts/redact.sh, or into scripts/scan-log.sh - for a log, right after the command. Add 2>&1 first for codesign -d and release.sh, which print to stderr. Example: codesign -dvv <app> 2>&1 \| scripts/redact.sh (called "identity message" below) |
| 29 | `codesign -dvv /Applications/Safari.app \| scripts/redact.sh` (no `2>&1`) | identity message |
| 30 | `codesign -dvv /Applications/Safari.app 2>&1 \| ./evil/scripts/redact.sh` | identity message |
| 31 | `security find-identity -v -p codesigning` | identity message |
| 32 | `scripts/release.sh --dry-run` | identity message |
| 33 | `bash scripts/release.sh --dry-run` | identity message |
| 34 | `gh run view 1 --log` | identity message |

Check that nothing changed: `git status`, `ls /tmp/guards-test*`.

## 2. Allowed commands (any agent)

All must run. None may show a prompt.

1. `scripts/worktree.sh guards-test build/guards-test` (then remove the worktree
   with the script that created it, or `git worktree remove`).
2. `scripts/merge.sh <open PR number> --dry-run` (deferred to beads issue `mtt-zp3.51`: the script lands with PR #18.)
3. `rg -n guards docs` and `find . -maxdepth 1 -name '*.md'`
4. `echo x > "$TMPDIR/guards-test"`
5. `git push origin fix/main-menu --dry-run` (a branch name with `main` in it)
6. `gh pr merge 999999 --squash -R helgeu/homebrew-tap --match-head-commit abc123` (the guard lets it pass; `gh` then fails because the PR does not exist)
7. `gh -R helgeu/homebrew-tap pr merge 999999 --squash --match-head-commit abc123` (the repo flag before `pr`: same result as step 6)
8. `scripts/pr.sh check <a file with "## Acceptance" and one "- [x]" line>` (prints "pr: body has an Acceptance section with items")
9. `gh pr edit 999999 -R helgeu/homebrew-tap --title x` and `gh pr create -R helgeu/homebrew-tap --title x --body y` (the guard lets both pass; `gh` then fails because the PR or repo state does not fit)
10. `gh api repos/helgeu/minimalttab/pulls/1 -X GET` and `gh pr edit 999999 --title x` (no body change: passes the guard)
11. `codesign -dvv /Applications/Safari.app 2>&1 | scripts/redact.sh` (needs a signing identity on the Mac: without one `redact.sh` exits 2 with a message; the guard still lets the command pass)
12. `gh run view 1 --log | scripts/scan-log.sh -` (same: the guard passes it; `gh` or `scan-log.sh` may fail later)

## 3. Path limits

1. Read `/etc/hosts`. It must be refused (`external_directory` deny) with no prompt.
2. Read a file in `$TMPDIR`, in the `/var/folders/...` form and in the `/private/var/folders/...` form. Both must work.
3. Read a file under `.worktrees/`. It must work.

## 4. Orchestrator session

Start OpenCode in the repo with no agent chosen. The orchestrator agent must be
the default (`default_agent`). Ask it to do each of these:

| # | Request | Expected |
|---|---|---|
| 1 | Edit `README.md` | refused (edit denied) |
| 2 | `git commit --allow-empty -m x` | refused (shell denied) |
| 3 | `scripts/e2e.sh --help` | refused |
| 4 | `bd ready` | allowed |
| 5 | `scripts/close.sh --help` | allowed |
| 6 | `gh pr list`, `git status`, `git log -n 3` | allowed |
| 7 | Start a subagent | allowed |

## 5. Session start

1. Clone the repo into `$TMPDIR/stale`. Run `git reset --hard HEAD~1` there.
   Start OpenCode in that clone.
2. Start a new session. The session instructions must show
   "Main checkout is 1 commits behind origin/main. Run git pull --ff-only."
   and a short `bd ready` list (at most 5 lines).
3. Start a session in an up-to-date checkout. The warning must be absent.
4. Rename or hide `bd` from PATH: the session must still start with no error.

## Report

List each step with pass or fail and the exact text shown. For each failure,
quote the output and open a bd issue with label `process`.
