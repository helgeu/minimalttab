# Step checks: mtt-zp3

One entry per issue closed through scripts/close.sh. Written by scripts/close.sh. Format: docs/ai/RETRO.md.

## 2026-12-28 mtt-zp3.4: Window cache: AX enumeration, AXObserver updates, filtering
- Went wrong: PR #6 merged with an unchecked acceptance item; real macOS reports AXDialog for minimized/hidden windows (owner check failed, fix PR #8).
- Slowed us: No e2e until the harness; macOS runner queue.
- Change: Merge gate (mtt-zp3.28); recorded OS fixtures (mtt-zp3.29).

## 2026-12-28 mtt-zp3.16: Hotkey: recover from a missed Option release, reset on Command/Control, pair Tab key-up with key-down
- Went wrong: Owner's manual test broke because a parallel agent stopped the app.
- Slowed us: macOS runner queue; strict up-to-date merges.
- Change: Run lock (done); one screen agent (mtt-zp3.24); CI split (mtt-zp3.14).

## 2026-12-28 mtt-zp3.15: Docs: agent process rules (own PIDs only, run lock, scratch files location)
- Went wrong: PR #14 needed 3 review rounds: 2 MAJOR role conflicts (RETRO.md said the orchestrator merges; safety block lists inconsistent). TESTING.md moved to PR #16.
- Slowed us: Rules spread over 5 docs; notes grew with each owner rule (positive form, paths); CI failed once on each fix round.
- Change: Keep one home per rule; fold new rules into the acceptance list at once.

## 2026-12-28 mtt-zp3.22: Land process rules (mtt-zp3.15) before new parallel work
- Went wrong: nothing
- Slowed us: Waited for PR #14 and PR #16 (3 + 2 review rounds); both stayed open until the TESTING.md rewrite.
- Change: nothing

## 2026-12-28 mtt-zp3.34: Meta-retro: assess the 2026-12-28 retro and its review loop
- Went wrong: Review 1 of PR #17 found 2 MAJOR errors: A10 claimed reviews held the merge gate (PR #14 merged without APPROVE), and Q3 missed the 2 step checks held as bd notes.
- Slowed us: One fix round.
- Change: Check each claim against the PR history before writing it (see mtt-zp3.45).

## 2026-12-29 mtt-zp3.40: Your action: run switch.sh to install the vale-commit fix
- Went wrong: vale-commit exited 0 on alerts, so the PR #15 pre-push hook let them through (cause of mtt-zp3.35).
- Slowed us: Waited for the owner to run switch.sh.
- Change: nothing; fix is in the nix setup. LOW follow-ups: fixture commits run the global hook; summary counts suggestion-only messages.

## 2026-12-29 mtt-zp3.41: Write step checks and incident retros through one close script
- Went wrong: PR #19 review 1 found two gaps: close.sh wrote into the main checkout, and --retro accepted any string.
- Slowed us: One fix round.
- Change: nothing; this PR is the fix for the missing step checks. Gap: close.sh cannot write a step check for an already-closed issue (filed).

## 2026-12-29 mtt-zp3.42: Prove the orchestrator only coordinates with a commit trailer check
- Went wrong: Trailer check covers commits only; investigations stay unmeasured (acceptance part 2).
- Slowed us: nothing
- Change: Count orchestrator tool calls in the epic retro; sample 5 merged PRs for the trailer.

## 2026-12-29 mtt-zp3.43: Hand off agent results through PR comments or the worktree
- Went wrong: nothing
- Slowed us: nothing
- Change: nothing; check the next 3 hand-offs for a missing file.

## 2026-12-29 mtt-zp3.6: MRU tracking from focus changes
- Went wrong: PR #23 review 1 said CHANGES REQUESTED for an open acceptance item (quick-toggle); the reviewer asked to move it to mtt-zp3.7, and APPROVE followed after the move; no code finding.
- Slowed us: One review round for a bookkeeping gap.
- Change: Move acceptance items and update the PR body before requesting review.

## 2026-12-29 mtt-zp3.5: Start-up MRU order via _AXUIElementGetWindow + CGWindowList
- Went wrong: Review header format did not match merge.sh, so the first merge attempt was refused
- Slowed us: Waited for merge.sh to land on main (PR #18) before any merge
- Change: Post review verdicts through scripts/review-post.sh (mtt-zp3.82)

## 2026-12-29 mtt-zp3.49: Test step: fail when 0 tests run and show test output
- Went wrong: PR went DIRTY after other merges and needed a conflict fix and a new review
- Slowed us: Merge blocked until merge.sh landed; then a conflict round
- Change: Pre-push conflict check against origin/main (mtt-zp3.88)

## 2026-12-29 mtt-zp3.44: Merge through a script that fetches fresh state and syncs the main checkout
- Went wrong: Guards required merge.sh before it existed on main, and a merge from main left a conflict marker in GOTCHAS.md
- Slowed us: Owner had to merge PR #18 by hand; one extra review round for the marker
- Change: Conflict-marker check in pre-commit and check.sh (mtt-zp3.87)

## 2026-12-29 mtt-zp3.61: Speed retro 2026-12-29
- Went wrong: nothing
- Slowed us: Merge waited for merge.sh to land (PR #18)
- Change: nothing

## 2026-12-29 mtt-zp3.85: Announce and wait for owner OK before any load or stress test
- Went wrong: Implementer ran the load test locally twice; orchestrator misread the owner's 'vice versa' and put the load test in CI
- Slowed us: One review round because check.sh ran the load test locally
- Change: Guard blocks ad hoc load commands (PR #39); flip to local-only load test (mtt-zp3.86)

## 2026-12-29 mtt-zp3.92: Resume: scripts/resume.sh plus a resume skill that loads owner rules and live state
- Went wrong: First version failed in the main checkout (relative git-common-dir)
- Slowed us: One review round
- Change: nothing

## 2026-12-29 mtt-zp3.79: BRIEF.md safety block says plain git worktree add; the guard requires scripts/worktree.sh
- Went wrong: Merged with a feat title, which bumps the app minor version
- Slowed us: nothing
- Change: PR-title check refuses feat on tooling-only PRs (mtt-zp3.99)

## 2026-12-29 mtt-zp3.82: Reviewers post review headers merge.sh rejects
- Went wrong: README conflict after PR #34 sorted the rows
- Slowed us: One conflict round
- Change: nothing

## 2026-12-29 mtt-zp3.83: merge.sh: refuse draft PRs in dry run; take merge sha from gh
- Went wrong: merge.sh did not fast-forward the main checkout after merging its own change
- Slowed us: Waited for PR #33 to move the parser first
- Change: Retry and always fast-forward in merge.sh (mtt-zp3.100)

## 2026-12-29 mtt-zp3.87: Block leftover conflict markers in pre-commit and CI
- Went wrong: First version tested the script but not the hook
- Slowed us: One review round for the hook-level test
- Change: nothing

## 2026-12-29 mtt-zp3.93: worktree.sh create turns slashes into dashes in branch names
- Went wrong: Implementer first edited the main checkout by mistake
- Slowed us: nothing
- Change: Guard refuses edits in the main checkout (mtt-zp3.101)

## 2026-12-29 mtt-zp3.95: Guard: close deliberate bypasses for load commands; heredoc false positives
- Went wrong: The old guard blocked the implementer's own heredoc PR body
- Slowed us: nothing
- Change: nothing

## 2026-12-29 mtt-zp3.96: Hooks: one vale-commit runner shared by commit-msg and pre-push; clear error when the summary line is missing
- Went wrong: PR went DIRTY on scripts/README.md after other merges
- Slowed us: One merge-from-main and re-review round
- Change: Union merge for README and GOTCHAS (mtt-zp3.104)

## 2026-12-29 mtt-zp3.86: Run the load test in the local gate, not in CI
- Went wrong: Orchestrator first built the opposite (CI only) after misreading the owner
- Slowed us: One extra PR to flip the behaviour
- Change: Restate an owner decision in one line and get a yes before briefing

## 2026-12-29 mtt-zp3.99: PR titles: dev tooling uses build/chore/ci, not feat
- Went wrong: First version did not re-run on title edits
- Slowed us: One review round
- Change: nothing

## 2026-12-29 mtt-zp3.104: Stop README row conflicts: union merge driver or generated table
- Went wrong: nothing
- Slowed us: nothing
- Change: Duplicate-row and one-line checks for union files (mtt-zp3.107)

## 2026-12-29 mtt-zp3.100: merge.sh: retry transient UNKNOWN merge state and the merge-commit read
- Went wrong: nothing
- Slowed us: nothing
- Change: Fast-forward only a clean main checkout (mtt-zp3.108)

## 2026-12-29 mtt-zp3.101: Guard: refuse file edits in the main checkout for implementer and reviewer agents
- Went wrong: First attempt with .105 in one agent failed with a provider error
- Slowed us: Relaunch
- Change: One issue per agent brief

## 2026-12-29 mtt-zp3.108: merge.sh: fast-forward only a clean main checkout on main; print the real behind-count
- Went wrong: nothing
- Slowed us: nothing
- Change: Print behind-count on skip (mtt-zp3.111)

## 2026-12-29 mtt-zp3.105: Guard: arithmetic shift read as heredoc; & inside arithmetic
- Went wrong: First version let commands hide inside arithmetic
- Slowed us: One review round for the blocker
- Change: nothing

## 2026-12-29 mtt-zp3.94: check.sh: move scripts/test-*.sh into scripts/tests so the glob finds them
- Went wrong: merge.sh did not fast-forward the main checkout after this merge
- Slowed us: Merger fast-forwarded by hand
- Change: Investigate in mtt-zp3.111

## 2026-12-29 mtt-zp3.103: BRIEF.md and worktree.sh usage: create <type>/<name>; read the type list from one place
- Went wrong: CI lint failed on a test that copied worktree.sh without the new types file; two agents misread a piped tail as a pass
- Slowed us: Two extra rounds (CI fix, merge of main)
- Change: check.sh result line (mtt-zp3.115) and test isolation (mtt-zp3.114)

## 2026-12-29 mtt-zp3.113: Merge gate: accept a clean merge-from-main on top of an approved head without a full re-review
- Went wrong: nothing
- Slowed us: nothing
- Change: Attributes from origin/main and full sha in headers (mtt-zp3.116)

## 2026-12-29 mtt-zp3.115: check.sh: unmistakable final result line so a piped tail cannot hide a failure
- Went wrong: First version named a commit that was not what was tested (dirty tree)
- Slowed us: One review round
- Change: Require green CI before APPROVE (mtt-zp3.118)

## 2026-12-29 mtt-zp3.18: Cache: remember each window's subrole while visible, so real dialogs stay out when minimized or hidden
- Went wrong: PR went DIRTY three times while it waited for CI; the macOS runner queue cancelled two runs
- Slowed us: About four hours of merge-main, review and CI queue rounds
- Change: Merge-gate rule for clean merges of main (PR #68); faster Mac runner (mtt-zp3.64)

## 2026-12-29 mtt-zp3.73: Your action: turn on Launch at login, log out and in, check MinimAltTab starts
- Went wrong: The owner ran the check before the mtt-zp3.77 fix merged; the issue note asked for the check after that fix.
- Slowed us: The log out needed a quiet period with no agents running, so the check waited for running agents to finish.
- Change: nothing

## 2026-12-29 mtt-zp3.10: Launch at login toggle (SMAppService)
- Went wrong: Two review rounds requested changes: register errors were not shown, and a DEBUG menu delegate replaced the AppDelegate, so the status refresh on menu open did not run.
- Slowed us: The close waited for the owner log out and in check (mtt-zp3.73), which needed a quiet period with no agents running.
- Change: nothing

## 2026-12-29 mtt-zp3.114: Script tests: isolate temp repos from global git hooks; print the failing step
- Went wrong: Two review rounds requested changes: the meta-test passed with the source line removed and missed 'git -C x init'; then CI lint failed on the merge ref because merge-main.test.sh from main ran git init without lib-test.sh.
- Slowed us: The re-review waited for the owner log out check; after the merge, merge.sh could not fast-forward the main checkout (cannot lock ref refs/remotes/origin/main), and the merger fixed it by hand.
- Change: Reviewers run the gate on the PR merged with current main before APPROVE; mtt-zp3.118 tracks this.

## 2026-12-29 mtt-zp3.117: Guard: false positive for inline commands that write to temp repos under TMPDIR
- Went wrong: The first review found four bypasses (cd $HOME/..., cd ~/..., cd $(...), cd -, bare cd, then a relative write to the main checkout). The approving review found a subshell cd leak that was already on main; mtt-zp3.122 tracks it.
- Slowed us: The re-review waited for the owner log out check; the PR title also needed a rename before the merge.
- Change: nothing

## 2026-12-29 mtt-zp3.119: Guard: main has a bypass via cd $HOME/... or cd ~/... to the main checkout
- Went wrong: The main-checkout guard did not expand ~ and $HOME, so a cd to the main checkout through them passed; the PR #69 review found it, not a test.
- Slowed us: nothing
- Change: nothing

## 2026-12-29 mtt-zp3.76: Your action: try the display setting with your displays
- Went wrong: nothing
- Slowed us: nothing
- Change: Ask the owner for a result per numbered step: the reply 'the display works as expected' does not say whether step (2), unplug and plug in the chosen display, ran.

## 2026-12-29 mtt-zp3.118: Review: run the gate on the PR merged with current main before APPROVE
- Went wrong: Three review rounds: the required-check list was copied from merge.sh and could drift; then review-post.sh read gh stderr with 2>&1, and the gh 2.108 'hint:' block on stderr broke jq, so every verdict would exit 5.
- Slowed us: The re-review waited for the owner log out check.
- Change: Script tests that stub gh add stderr noise, so a script that mixes gh stderr into its parsed output fails a test.

## 2026-12-29 mtt-zp3.130: Release build settings: hardened runtime, no get-task-allow, timestamp, version from GitVersion
- Went wrong: The review found that verify-release.sh prints 'ok: no get-task-allow' when codesign --entitlements fails, and that the 'unsigned app fails' test passes on Linux CI only because codesign is missing.
- Slowed us: nothing
- Change: A script test that expects a failure checks the failure message, not only a non-zero exit.

## 2026-12-29 mtt-zp3.131: scripts/release.sh: archive, Developer ID export, signed dmg, notarize, staple
- Went wrong: The first review found 4 MAJOR issues: stapler validate on the nested app always fails, notarytool has no --password @env: form, the trap missed the /private/var mount, and the PR title type failed the pr-title check.
- Slowed us: The issue mixed script work with a real run that needs owner assets, so it was split into mtt-zp3.141 during review, and the acceptance and description fields needed a later edit.
- Change: At planning time, put a real run that needs owner assets in its own issue, apart from the script work.

## 2026-12-29 mtt-zp3.136: scripts/setup-signing.sh: Developer ID certificate, .p12 and GitHub secrets with two browser clicks
- Went wrong: Four review rounds requested changes: security import -f openssl rejected the OpenSSL 3+ PKCS#8 key after the cert was issued; a --cer timeout dead end could burn a cert; the app-specific password was in notarytool argv; a test needed /usr/bin/expect, which the Linux lint job did not have.
- Slowed us: The PR was CONFLICTING with main, so CI did not run and the APPROVE at 292fc8f could not be posted (mtt-zp3.145).
- Change: Before an implementer writes a flow around Apple or OpenSSL tools, measure the tool behaviour in a throwaway keychain, as the reviewer did.

## 2026-12-30 mtt-zp3.125: Your action: create the Developer ID Application certificate and export a .p12
- Went wrong: The signing verification agent's redaction failed and printed the owner's name and team ID in its local session output; mtt-zp3.143 tracks it.
- Slowed us: nothing
- Change: nothing

## 2026-12-30 mtt-zp3.141: First real release run (owner machine): signed, notarized, stapled dmg
- Went wrong: The dry-run output printed the team ID because the redaction missed the plain 10-character form (third exposure, local only); bd update --claim needed --force.
- Slowed us: nothing
- Change: release.sh --dry-run itself prints the team ID; the mtt-zp3.143 retro decides the fix.

## 2026-12-30 mtt-zp3.72: Panel display setting: active display or a chosen display, with fallbacks
- Went wrong: nothing
- Slowed us: The owner check waited about a day for an answer.
- Change: nothing

## 2026-12-30 mtt-zp3.139: Permission text and settings link for macOS 14 to 27.3 (System & App Protection Override)
- Went wrong: First review found the wrong button name
- Slowed us: Owner checklist waited for the GUI slot
- Change: none

## 2026-12-30 mtt-zp3.77: Switcher lists only windows that were active, not all open windows
- Went wrong: first design dropped windows whose role read failed after retries (review MAJOR); e2e waited for the permission move off the terminal
- Slowed us: e2e focus steals from owner activity and a foreign MinimAltTab instance
- Change: none

## 2026-12-30 mtt-zp3.138: e2e: run the driver and MinimAltTab as their own apps so the terminal needs no System & App Protection Override
- Went wrong: the implementer pasted codesign output with the owner's identity and team ID into the PR body (incident mtt-zp3.143)
- Slowed us: e2e waited for the owner's grant
- Change: none

## 2026-12-30 mtt-zp3.155: Panel hides windows past row 12; older apps look missing
- Went wrong: Indicator layout was not seen on screen by the implementer; the reviewer rendered it offscreen.
- Slowed us: First e2e run hit a focus/setup failure.
- Change: none

## 2026-12-30 mtt-zp3.148: First CI release run on main: signed, notarized, stapled dmg artifact, clean log
- Went wrong: First run's log showed the identity name; fixed by PR #82
- Slowed us: nothing
- Change: none

## 2026-12-30 mtt-zp3.133: Publish the GitHub release with the GitVersion tag
- Went wrong: Tag v0.1.0 has a v prefix but GitVersion.yml tag-prefix is empty, so GitVersion may ignore it; first CDN request for the dmg cached a 404 for about 3 minutes
- Slowed us: CI runner queue
- Change: Decide: add tag 0.1.0 or set tag-prefix to [vV]?

## 2026-12-30 mtt-zp3.134: README: install from GitHub Releases and first-run permission
- Went wrong: nothing
- Slowed us: CI runner queue
- Change: none

## 2026-12-30 mtt-zp3.153: Window coverage: compare-windows.sh diagnostic + e2e coverage scenario
- Went wrong: First version could leave window titles in $TMPDIR on Ctrl-C (review MAJOR).
- Slowed us: One unexplained coverage failure with 0 windows.
- Change: none

## 2026-12-30 mtt-zp3.9: Release pipeline: first signed, notarized GitHub release (0.1.0)
- Went wrong: The release ran into a CI log that showed the signing identity name (fixed by PR #82), and a v-prefix tag mismatch with GitVersion (fixed by PR #85).
- Slowed us: The macOS CI runner queue, and many review rounds before the owner's functionality-first rule.
- Change: Functionality-first priority rule (memory owner-rule-2026-12-30-functionality-first).

## 2026-12-30 mtt-zp3.147: gitleaks flags private-key fixtures in setup-signing.test.sh
- Went wrong: A squash merge created gitleaks findings that no PR commit showed (follow-up mtt-zp3.149).
- Slowed us: The gate of every PR failed until the fix.
- Change: nothing

## 2026-12-30 mtt-zp3.158: Debug builds share the release bundle ID, so installing the release breaks e2e permission
- Went wrong: Installing the Developer ID release replaced the permission entry for the shared bundle ID and blocked all e2e.
- Slowed us: Two agents blocked before the cause was found.
- Change: Debug builds use a separate bundle ID.

## 2026-12-30 mtt-zp3.110: Observability: Apple built-in signals behind boundary wrappers
- Went wrong: none beyond the child issues
- Slowed us: Child .110.2 waited until after 0.1.0.
- Change: none

## 2026-12-30 mtt-zp3.152: Homebrew: own tap helgeu/homebrew-tap with a minimalttab cask
- Went wrong: Nix brew could not run audit locally, so the audit moved to tap CI.
- Slowed us: macOS runner queue and a GitHub API rate limit in the tap CI.
- Change: none

## 2026-12-30 mtt-zp3.154: Windows on another Space can be missing from the panel (Ghostty second window)
- Went wrong: The "real other-Space window" claim could not be confirmed: CG off-screen counts include ghost windows.
- Slowed us: E2E permission block and two review rounds.
- Change: none

## 2026-12-30 mtt-zp3.121: Brave in fullscreen video: no Brave windows listed at all
- Went wrong: First closed as "documented limit" without trying a public-API fix.
- Slowed us: E2E permission loss in the owner test window.
- Change: none

## 2026-12-30 mtt-zp3.60: App icon (brown dog face) + About window with GitHub link
- Went wrong: A round icon is impossible on macOS 26+ (system squircle). About needed two clicks; the owner caught it, and e2e `about` now covers it.
- Slowed us: Several manual main merges and the e2e permission loss.
- Change: none

## 2026-12-30 mtt-zp3.159: Release 0.2.0
- Went wrong: First 0.2.0 run leaked the identity name in an xcodebuild env dump; fixed by PR #103; run deleted
- Slowed us: one extra build and PR
- Change: none

## 2026-12-31 mtt-zp3.160: Dump: fail only for required pids (--require-pid), so a hung foreign app does not fail e2e
- Went wrong: A failed read of an unrelated app failed whole e2e runs
- Slowed us: nothing
- Change: nothing

## 2026-12-29 mtt-zp3.110.1: Telemetry sink, privacy types, window-read, cache and panel decorators (diagnose missing windows)
- Went wrong: First e2e attempt refused because another app held focus
- Slowed us: Waited for the GUI slot held by PR #25
- Change: CI e2e for PRs (mtt-ale.14)

## 2026-12-30 mtt-zp3.110.2: Hotkey, focus and system decorators with switch signposts
- Went wrong: Two manual conflict merges and the e2e permission block delayed it.
- Slowed us: On hold until after 0.1.0.
- Change: none
