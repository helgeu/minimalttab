# MinimAltTab — plan

This file is the resume point. Read it first after a context reset.
Beads (`bd`) is the source of truth for task status. This file holds the spec
and the decisions.

## Goal

A small, reliable macOS menu bar app for daily window switching.
Option+Tab shows the standard windows of all Spaces and displays, most recent first, and
switches to the selected window. While a full-screen Space is active, apps hide the windows of
other Spaces; the Windows row and the README FAQ give the limits.

## Decisions

| Area | Decision |
|---|---|
| Hotkey | Option+Tab opens and moves forward. Shift+Tab moves back. Releasing Option switches. Esc (Option held, panel open) closes the panel without a switch; the tap swallows Esc, and releasing Option afterwards does nothing. Esc with no panel passes through. The tap swallows the Esc repeats and the key-up of the press that closed the panel. An Esc held before Option+Tab passes through (down, repeats, up) and does not close the panel. After Esc, Option+Tab starts a new switch at step 1. Command or Control also closes the panel without a switch. With the panel open, Option held, and no Command or Control, the tap swallows every other key too (down, repeats, up), so no key reaches the app behind the panel (Option+F would type "ƒ"; owner hand test mtt-bom.16, 2027-01-01). A key held before the panel opened passes through (repeats and key-up), so no key sticks in the other app. Reason: Esc is the key users expect for cancel on macOS; the owner chose it on 2026-12-31 (verbatim: "Esc cancels, recommended)"). Rejected: B, release Option on the current window (needs a two-step habit: go back to the start window first); C, keep only Command or Control (not discoverable, and the modifier reaches the front app). |
| Item | App icon + window title. If the title is empty, use the app name. |
| Windows | Standard windows of all Spaces that the app reports (the cache does not filter by Space; the worker keeps known and created windows, reads all apps again on Space change, and reads the activated app again on activation; see the README FAQ), minimized windows, windows of hidden apps, full-screen windows (no filter, same limit). A window that no app listed since start, while a full-screen Space stays on, comes from one private AX call (row "Hidden windows: private AX element"; mtt-bom.15). Owner hand test passed on build 166, commit 2560262 (2027-01-01, mtt-bom.16): start in a full-screen Space, choose a hidden window, leave full screen, no duplicates. The robot test `fullscreen-start` is open (mtt-bom.5). Limits: minimized windows, windows of hidden apps, and element ids above 5000 are not measured for the private call. |
| Off-Space windows | The cache keeps a known window that the app stops listing, while a role read on its element succeeds and no destroyed notification arrived (max 64 per app). Reason: the owner has 18 Brave windows, 2 in full screen, and the panel showed 2 (mtt-zp3.121); AX lists fewer windows once a window moves to another Space. Rejected: private Space API (owner rule "missing windows agree": no private API); only a documented limit (loses windows the app already told us about); polling CG (CG off-screen entries include ghosts). |
| All relevant windows, always | 2026-12-31. Owner, verbatim: "All windows always." Owner wording later on 2026-12-31, which replaces the first quote: "all relevant windows always". Relevant means: a real standard window; not a ghost (the PR #123 rule: `orderOut` windows, helper windows, slivers); minimized and hidden windows follow the rules in this table. Goal: the panel lists every relevant window of every app on every Space and display, full-screen Spaces included, plus minimized and hidden-app windows. Open gap: see the Windows row and the row "Hidden windows: private AX element". The cache keeps every AX window element it saw (`OffSpaceKeep`), adds the element from `kAXWindowCreatedNotification`, reads all apps again when the active Space changes, and reads that app again on activation. Reason: while a full-screen Space is active, apps omit other windows from `kAXWindowsAttribute`, so a start-up read there missed Slack, Teams, Outlook and 14 Brave windows (mtt-bom). Plan: `docs/plans/all-windows.md`. Rejected: CG-only rows (ghosts, no title without Screen Recording, no exact focus); ScreenCaptureKit (Screen Recording permission); private Space SPI (owner rule "no private API"). |
| Order | MRU (most recently used first). Start-up order comes from `CGWindowList` z-order. |
| Never-focused windows | A window that opens after start and never got focus goes behind all used windows, in the order it appeared. Example: the user works in A, then B; app C opens a background window; the list is B, A, C. Focus moves it to the front. A re-read of its app does not reorder it. Reason: Option+Tab keeps meaning "back to the previous window", and a background window (chat, update dialog) cannot take second place. Owner decision 2026-12-31. Rejected: second place (B, C, A: breaks Option+Tab back to A); back then screen order (needs a z-order read on every change, little gain). |
| Private API | Two private accessibility calls. (1) `_AXUIElementGetWindow` (window number of an element), documented here, with a `dlsym` lookup and a fallback. (2) `_AXUIElementCreateWithRemoteToken`, the one function of the row "Hidden windows: private AX element". Both live in one marked file, `minimalttab/Shell/Private/PrivateAX.swift` (decided and done in bead mtt-bom.15: (1) moved there, behaviour unchanged). The exception for (2) covers that function only; any other private symbol needs a new owner decision. |
| Hidden windows: private AX element | 2027-01-01. Owner, verbatim: "there is no other solution than allow private. do investigate. take a note that this code then has to be superclean and not throw this kind of undocumented code around. so it has to be ONE place only and clearly marked." Decision: one private accessibility function returns an accessibility element for a window that the public window list omits, found through the window list of the system (`CGWindowListCopyWindowInfo`). Candidate: `_AXUIElementCreateWithRemoteToken`. The spike mtt-bom.14 measures the name, signature, and input; the banner of the one file records them. Role, subrole, and title are read through public AX calls. Raise with public `AXRaise` plus app activate. Reason: while a full-screen Space is active, apps omit windows of other desktops from `kAXWindowsAttribute`, and a window that no app listed since start has no element (closes the open gap of mtt-bom.8). Rejected: option a alone (keep and re-read: cannot find a window that was never seen); option c (CG rows without elements: ghosts, no title, no choice of window); option d (ScreenCaptureKit: Screen Recording permission). The ban on private Space API (CGS, SLS) stays; no private Space API is used. Guard rule: one file names the private symbol (proposed path `minimalttab/Shell/Private/PrivateAX.swift`) with a banner at the top; `scripts/check-guards.sh` runs `scripts/check-private-symbols.sh`, which fails when a private symbol name, `dlsym` or `RTLD_` appears in any other file; the list of allowed files is `scripts/private-symbols.txt` (built in bead mtt-bom.15.1). The function is looked up with `dlsym`; when it is missing, the app behaves as before. Sources: Apple documentation, this repo, measurements on the owner's Mac, and the publicly known behaviour of the function, confirmed by measurement; no code and no comments from other projects (owner confirmed 2027-01-01, verbatim: "yes that method"). Plan: `docs/plans/all-windows.md`, option f. Beads: spike mtt-bom.14, implement mtt-bom.15. Built in mtt-bom.15 (spike results in the notes of mtt-bom.14): the app scans the element ids of an app (ids rise with creation order; most ids are child elements), keeps an element only when its role is `AXWindow`, its subrole is `AXStandardWindow`, and its window number is in the system window list but in no public list (dialogs and unknown subroles are never accepted for such a window). The scan runs on the worker queue of the app, in chunks of 128 ids, never on the main thread and never per Option+Tab. Triggers: app start or launch, active Space change, app activation; one pass per 400 ms. Focus of such a window is two-stage: the normal plan, then, as soon as the window is on screen, main, focused, raise, app frontmost, activate, checked and repeated up to 3 times, 300 ms apart (`HiddenFocusPlan`). Limits: minimized windows, windows of hidden apps, and element ids above 5000 are not measured. |
| Window data | Background cache that `AXObserver` events update. Short AX messaging timeout. |
| App shell | Menu bar app (`LSUIElement`), no Dock icon. Menu: About MinimAltTab, Check for Updates… (becomes "Update to X.Y.Z…" when a scheduled check finds an update), Check automatically, Copy Diagnostics (text report on the clipboard), version line, permission pane name (it differs by macOS version), Show panel on (submenu), Launch at login, Quit. |
| Menu bar icon | A one-colour dog face outline as a template image (macOS draws it light or dark), 22 × 18 pt with @1x and @2x (our size; the [HIG: The menu bar](https://developer.apple.com/design/human-interface-guidelines/the-menu-bar) gives only the 24 pt menu bar height). The system symbol `rectangle.on.rectangle` is the fallback, with the event `status.icon.fallback`. Reason: the owner wants the dog visible in the menu bar; verbatim "Dog outline", then "c: Face". Rejected: keep the two-window symbol; the filled silhouette (a) and the thin outline (b). |
| Language | Swift 6, strict concurrency, `@MainActor` for UI and AX. |
| UI toolkit | 2027-01-01 (spike mtt-ale.36). The switcher panel, the status menu and the About panel stay on AppKit (`NSPanel` with `.nonactivatingPanel`, `NSStatusItem`, `NSMenu`). Reasons: (1) The panel must not take focus. Apple says a `nonactivatingPanel` "does not activate the owning app", and `orderFrontRegardless()` moves the window to the front "without changing either the key window or the main window". The panel shows over full-screen Spaces through `.fullScreenAuxiliary` and `.canJoinAllSpaces`. (2) The menu needs `menuWillOpen` and the status button (update dot, Sparkle reminder). Community sources say `MenuBarExtra` gives neither: no open hook in the `.menu` style, and it hides the status button. (3) Apple page "MenuBarExtra": "An app that only shows in the menu bar will be automatically terminated if the user removes the extra from the menu bar." This holds for a `MenuBarExtra` that defines the primary scene. For the `isInserted:` initializers the page says: "If the user removes the item from the menu bar, the binding will be set to `false`." That form avoids the quit, but not the missing open hook. (4) Speed does not decide. A headless stand-in drew 15 rows offscreen. SwiftUI was faster: first draw 21 ms against 27 ms for AppKit; warm median 5 ms against 14.5 ms (all rows rebuilt); 2 MB more memory. It is not the real `panelspeed` path. So speed is no reason to stay on AppKit and none to move. The view code is a thin shell over the pure `PanelModel`, so a later move stays cheap. SwiftUI is allowed later only inside an AppKit-owned window (`NSHostingController`), for example a Settings form, after a check of idle memory and launch time. Rejected: `MenuBarExtra` (reasons 2 and 3; `NSHostingMenu` needs macOS 14.4, the target is 14.0); SwiftUI rows in the panel now (no gain shown; the real path is not measured; adds SwiftUI to launch); SwiftUI `App` lifecycle with a `Settings` scene (community sources say it needs an app menu, which an `LSUIElement` app lacks). Not verified: real `panelspeed` with SwiftUI; the panel over a full-screen Space; VoiceOver in the panel; idle memory with SwiftUI linked; `MenuBarExtra` on macOS 27 (community sources only). |
| Testing | Unit tests run automatically. Agents check behaviour with e2e scripts; the owner checks only feel. See `docs/TESTING.md`. |
| Style | Functional core, imperative shell. See `docs/ARCHITECTURE.md`. |
| Project | `project.yml` + xcodegen. The `.xcodeproj` is generated and not committed. |
| Signing (dev) | Apple Development certificate. Team ID lives in git-ignored `Local.xcconfig`. |
| Distribution | Developer ID + notarization. dmg on GitHub Releases. Own Homebrew tap after 0.1.0 (`mtt-zp3.152`). No Mac App Store (the sandbox blocks the AX window API). |
| Versions | GitVersion (`GitVersion.yml`) computes the version from Conventional Commits. It replaces release-please, which needed a token to open PRs. `feat` gives minor, `fix`/`perf` give patch, `!` or `BREAKING CHANGE` gives major. `main` gives `X.Y.Z`; other branches give `X.Y.Z-preview.N`. The release step `mtt-zp3.9` uses the computed version and builds the dmg (`release.yml`). Tagging and publishing are a separate step, `scripts/publish.sh --run <id>`, that tags the built commit `vX.Y.Z` and creates the GitHub release (2026-12-30; see below). |
| Tag and publish | 2026-12-30: `scripts/publish.sh` tags and publishes; `release.yml` does not. Reason: tagging and a public release cannot be undone cleanly. A separate command lets the owner check the notarized artifact first, keeps the workflow at `contents: read` (no write token next to the signing secrets), and works with the manual flow used for v0.1.0. The script takes a successful Release run on `main`, checks the checksum, refuses an existing tag or release, and passes `--target <built sha>` to `gh release create`. |
| Release secrets | 2026-12-31, changed 2027-01-01: `release.yml` sets `environment: release`, limited to `main`. All six secrets live there: the certificate file, its password, the team identifier, the Apple ID, the notarization password, and the Sparkle key (a new key, by rotation). The Apple ID and the notarization password moved on 2027-01-01. The repository holds no secret. Reason: the in-file `Require main` step is editable in a branch; an Environment branch rule is enforced by GitHub (PR #78 review NIT 4, bead `mtt-ale.17`). Setup: `docs/RELEASING.md`. |
| CI | GitHub Actions on macOS runners. Same `scripts/check.sh` as local. |
| License | MIT. Clean-room: all code, structure, and assets are original work; sources: Apple documentation and this repo. One declared exception: Sparkle 2 (MIT binary), see "Auto-update". |
| Auto-update | 2026-12-30: Sparkle 2.11.2 through SwiftPM (exact version), built in and OFF until a feed URL and a public key are set (`UpdatePolicy`). Reason: the owner allowed Sparkle ("allow sparkle"); an updater must verify signatures, replace a running app and relaunch it, which is security work that a maintained, widely used project already does. Rejected: write our own updater (more code, more risk, same job). Clean-room exception: Sparkle is a third-party MIT binary; we write our own code from its API reference and copy no sample code; its LICENSE ships in the app (`Acknowledgements.txt`) and the README. The app is not sandboxed, so the archive removes Sparkle's XPC services ([Sparkle sandboxing guide](https://sparkle-project.org/documentation/sandboxing/), "Removing XPC Services"); `-exportArchive` re-signs the helpers with Developer ID and the hardened runtime. The five owner decisions follow in the next rows. |
| Update feed | 2026-12-31. Owner answer 2026-12-31, verbatim: "Keep all 5 (Recommended)" (bead `mtt-ale.23.1`). The app downloads one file, `appcast.xml`, from the newest GitHub release: `https://github.com/helgeu/minimalttab/releases/latest/download/appcast.xml` (the URL is set in step 3 and stays injectable). `publish.sh` uploads it with the dmg. Reason: no new hosting, no write token in CI, and the file appears at the same moment as the release (GitHub docs, "Linking to releases": `/releases/latest/download/<asset>`). Rejected: GitHub Pages (a second branch and a token with write access); a file on `main` (each release needs a commit on `main`, which breaks the PR-only flow). |
| Update alert | 2026-12-31. Owner answer 2026-12-31, verbatim: "Keep all 5 (Recommended)" (bead `mtt-ale.23.1`). The alert shows a short list of the feat and fix commit subjects since the last release, built into the appcast, plus a link to the GitHub release page. Reason: Sparkle shows release notes in the alert. Notes built into the signed appcast are covered by its signature ([Sparkle publishing docs](https://sparkle-project.org/documentation/publishing/), "Embedded release notes"; markdown needs Sparkle 2.9 and macOS 12). Rejected: link only (the alert would have an empty notes area); a separate notes file (it must also be signed and hosted). |
| Update install | 2026-12-31. Owner answer 2026-12-31, verbatim: "Keep all 5 (Recommended)" (bead `mtt-ale.23.1`). Every update asks first. "Install Update" downloads, installs, and restarts the app at once. No silent background install: `SUAllowsAutomaticUpdates: false` (Info.plist key `.AutomaticUpdates` in `project.yml`) is **FINAL**. Reason: a silent install happens only when the app quits, and MinimAltTab rarely quits, so Sparkle would nag after a week (`SUScheduledImpatientCheckInterval`, [Sparkle customization docs](https://sparkle-project.org/documentation/customization/)). Rejected: offer silent automatic install. 2027-01-01 (bead `mtt-wvx.11`, security spike `mtt-wvx.1`): `SUAllowsPackageUpdates: false` (Info.plist, `project.yml`; `scripts/verify-release.sh` checks it). Reason: Sparkle 2.11 defaults the key to YES "for compatibility" ([Sparkle customization docs](https://sparkle-project.org/documentation/customization/), Security Settings), the app ships only a dmg, and a stolen update key could otherwise ship a `.pkg` through the package installer, which asks for an administrator password and then installs with admin rights ([package updates](https://sparkle-project.org/documentation/package-updates/)). |
| Update reminder | 2026-12-31. Owner answer 2026-12-31, verbatim: "Keep all 5 (Recommended)" (bead `mtt-ale.23.1`). If an automatic check finds an update, the menu gets an item "Update to X.Y.Z…" and the menu bar icon gets a small dot. Sparkle's alert opens only when you click that item, or right after the app starts. No notifications and no Dock icon. Reason: Sparkle puts a scheduled alert for a menu bar app behind other windows ([Gentle Update Reminders](https://sparkle-project.org/documentation/gentle-reminders/)), so you could miss it. Built with `SPUStandardUserDriverDelegate`. Rejected: Sparkle default (easy to miss); Dock badge plus notification (adds a Dock icon and a notification permission prompt). |
| Homebrew and updates | 2026-12-31. Owner answer 2026-12-31, verbatim: "Keep all 5 (Recommended)" (bead `mtt-ale.23.1`). The tap cask gets `auto_updates true` (step 6, `mtt-ale.23.8`). The app updates itself. Since Homebrew 6.0.0 (2026-06-11) a plain `brew upgrade` upgrades the cask when the installed app is older than the cask, and skips it when the app is the same version or newer. Before 6.0.0 it skips the cask unless you add `--greedy`. `HOMEBREW_NO_UPGRADE_AUTO_UPDATES_CASKS=1` turns the upgrade off (source: docs.brew.sh FAQ, "How does brew upgrade handle apps that update themselves?"). Reason: the Homebrew Cask Cookbook says to use `auto_updates` when "Check for Updates…" downloads and installs. Rejected: leave it false (brew and Sparkle would both replace the same app). |
| Update key rotation | 2027-01-01 (bead `mtt-wvx.11`, security spike `mtt-wvx.1`). The key-rotation fallback and the 20-day signed-feed failure expiry stay at the Sparkle defaults: `SUAllowsKeyRotationBeforeExtraction` YES and `SUSignedFeedFailureExpirationInterval` 20 days ([Sparkle customization docs](https://sparkle-project.org/documentation/customization/), Security Settings). Reason: `docs/RELEASING.md` "Rotate the update key" depends on the Developer ID (Team ID) fallback; strict mode would make a lost EdDSA key unrecoverable for installed users; today the certificate and the EdDSA key sit in the same `release` Environment, so an attacker who steals one gets both and the union of the two checks adds little. Rejected: strict mode (`SUAllowsKeyRotationBeforeExtraction` NO or an expiry of 0). Revisit if the two secrets ever live apart. |
| Naming | Display name is **MinimAltTab** (app bundle, menu, dialogs, README and docs prose). Technical names stay lowercase `minimalttab`: bundle ID (Debug adds `.dev`), repo, Homebrew cask, targets, folders, Swift module, Logger subsystem, beads prefix. |
| Bundle ID | Release `io.github.helgeu.minimalttab`; Debug `io.github.helgeu.minimalttab.dev` (display name `MinimAltTab Dev`) |
| Repo | `github.com/helgeu/minimalttab` (public) |
| Retrospectives | Binding. Incident retro and epic retro by a fresh agent; action items as `process` issues that the owner approves. See `docs/ai/RETRO.md`. |
| Merge modes | 2026-12-29: merging runs in fast mode now. 0.1.0 shipped, but the mode stays fast until the macOS runner is reliable (`mtt-ale.25`). See "Merge modes". |
| SwiftLint | 2027-01-01. Owner order, verbatim: "seems to me that we should indeed run swiftlint as a githook. make it so!" The `pre-commit` hook runs `scripts/swiftlint-staged.sh` on the staged Swift files; every finding blocks, with no baseline, because findings are to be fixed (owner: "the point of swiftlint is to actually fix whatever is found!"). It runs `swiftlint` from PATH, else `nix shell nixpkgs#swiftlint`: always the current SwiftLint from nix, no install and no version to maintain. Default rules, minus `trailing_comma` and `opening_brace`, which swift-format output breaks (measured; see `.swiftlint.yml`). Reason: new code stays clean, and the run is fast (timing: `scripts/README.md`). Rejected: a CI job (the CI images have no SwiftLint); `--fix` in the hook (it changes files behind the author); a baseline of old findings (hides them; the old findings are fixed first, `mtt-wvx.13`); a pinned SwiftLint version (no reason to lock it, owner). |
| Dependency updates and CI downloads | 2027-01-02 (bead `mtt-udo`, spike `mtt-wvx.6`). Owner order, verbatim: "we should not use dependabot but renovate. fix this error". Renovate, not Dependabot; `.github/dependabot.yml` is removed. The owner does not install the Renovate GitHub App: `scripts/renovate.sh` runs Renovate on demand through `nix shell nixpkgs#renovate` with `--platform=local` (dry run, no token, no CI job). `.github/renovate.json` sets `minimumReleaseAge` "7 days" (the release-age delay that an earlier note wrongly called a Dependabot cooldown) and pins Actions by digest. The XcodeGen download (`scripts/install-xcodegen.sh`) and the gitleaks download (`ci.yml`) check a SHA-256 before they unpack. Every `actions/checkout` step sets `persist-credentials: false`; no job pushes or calls git with the checkout token (`gh` gets `GH_TOKEN` explicitly). The repo setting `sha_pinning_required` is the owner's to set. Reason: the release job is the weakest link, and a tampered download or a fresh malicious release must not reach it. Rejected: actionlint and zizmor (owner, 2027-01-01). |
| Homebrew tap name | `helgeu/homebrew-tap`. Homebrew requires the repo name `homebrew-<name>` ([docs](https://docs.brew.sh/How-to-Create-and-Maintain-a-Tap)). The name `tap` gives `brew install helgeu/tap/minimalttab`, can hold future apps, and is common for personal taps. Rejected: `homebrew-minimalttab` (longer, repeats the app name, fits one app only). Owner confirmed 2026-12-30 ("keep"). |
| Display setting per setup | 2026-12-30: the "Show panel on" choice is stored per display setup. The setup key is the sorted UUIDs of the connected displays (`CGDisplayCreateUUIDFromDisplayID`, Core Graphics). An unknown setup uses Active display. A setup whose choice is Active has no stored entry. The memory keeps the last 20 setups (newest set first). The menu item "Forget other setups" removes all but the current one. Reason: the owner's MacBook Pro meets different displays in different places, and a display UUID from the office is useless at home. Rejected: one global choice (wrong at the next desk); key by display count (two different monitor pairs would share a choice); keep every setup forever (unbounded growth); migrate the old single choice (it was global, so it fits no particular setup; one reset to Active is cheaper than a wrong guess). |
| Focus from background apps | 2026-12-30: a focused-window change in an app that is not frontmost does not change the MRU order or the focus centre. Reason: the user did not focus that window. The change is only a side effect of the app (for example a dialog). The app is read again when it becomes frontmost. Rejected: update MRU for background changes (a background app would jump to the top of the list without a user action). |

### Option table

When a choice costs the owner time or a permission, write a table before you
ask, then ask:

| Option | Owner cost | Agent cost | Risk |
|---|---|---|---|

## Known limits (document in README)

- Option+Tab does not work while macOS secure input is on (password fields).
- No Mac App Store build.

## Steps (beads epic `mtt-zp3`)

Run `bd list --parent mtt-zp3` for live status. Order and dependencies:

0. `mtt-zp3.12` Git hygiene: portable hooks, gitleaks, `.gitignore`, push protection
1. `mtt-zp3.1` Scaffold: project, scripts, CI
1a. `mtt-zp3.17` Test harness v2: fixture app, `--dump-windows`, e2e robot with guards and run lock
2. `mtt-zp3.2` Accessibility permission (pane name varies by macOS version) + manual test routine
3. `mtt-zp3.3` Hotkey + pure state machine
4. `mtt-zp3.4` Window cache
5. `mtt-zp3.5` Start-up MRU order (private API)
6. `mtt-zp3.6` MRU tracking
7. `mtt-zp3.7` Switcher panel
8. `mtt-zp3.8` Focus the selected window
9. `mtt-zp3.9` Release pipeline (signed, notarized; Homebrew moved to `mtt-zp3.152`)
10. `mtt-zp3.10` Launch at login
11. `mtt-zp3.11` Daily-driver hardening
12. `mtt-zp3.14` CI: verify tool checksums, pin shellcheck, generate project once

Backlog: epic `mtt-ale` (Improvements). Start the backlog after v1 is closed.

## Workflow

Start parallel agents only after `mtt-zp3.15` (the process rules) is merged.

- Orchestrator: coordinates only. See `AGENTS.md` "Orchestrator role".
- Planner (Opus 5.5): plans and writes acceptance criteria.
- Implementer (Sonnet 5.5, `github-copilot/claude-sonnet-5.5`): one beads issue
  per session. Follows `docs/ai/IMPLEMENT.md`.
- Reviewer (Opus 5.5, `github-copilot/claude-opus-5.5`): always a new session.
  Follows `docs/ai/REVIEW.md`.
- Merger (Sonnet 5.5): merges on the orchestrator's instruction, under the
  `AGENTS.md` "Merge gate".
- Fix loop: findings go back to the implementer. A new reviewer session checks
  the fix.
- Merge: squash-merge under the `AGENTS.md` "Merge gate".
  The PR title is the Conventional Commits subject (GitVersion reads the commit subjects).
- Retrospectives: after each incident, at each closed issue, and at each
  closed epic. A fresh agent follows `docs/ai/RETRO.md`. The owner approves
  the resulting `process` issues.

## Merge modes

| Mode | Required checks | Branch state | Other |
|---|---|---|---|
| fast (now) | `lint`, `pr-title` | A branch may be behind `main`. The review stays valid; `merge.sh` does not update the branch. | The Mac `check` runs on PRs as optional, and on `main` after each merge. Run `scripts/check.sh` locally before every push. |
| strict (when the runner is reliable, `mtt-ale.25`) | `check`, `lint`, `pr-title` | A branch is up to date. `merge.sh` runs `gh pr update-branch` when it is behind. | A fresh review of the new head follows each branch update. |

The file `.github/merge-mode` holds `fast` or `strict`. `scripts/merge.sh` reads
it from `origin/main` and applies the matching gate.
`scripts/merge-mode.sh fast|strict` writes the file and sets the branch
protection of `main`. `scripts/merge-mode.sh status` reads both and reports a
mismatch. Commit the changed file through a PR. The script runs this command
(strict mode shown) with a JSON file as `--input`:

```bash
gh api -X PATCH repos/helgeu/minimalttab/branches/main/protection/required_status_checks \
  --input - <<< '{"strict":true,"contexts":["check","lint","pr-title"]}'
```

Fast mode: use `"strict":false` and `"contexts":["lint","pr-title"]`.

The Mac `check` job of `ci.yml` is skipped on a PR when no Swift or build file changed
(`scripts/ci-changes.sh`; docs, workflows other than `ci.yml`, and scripts that the Mac
job does not run). GitHub reports a skipped job as a passing check, and `merge.sh`
accepts `SKIPPED` in both modes (`scripts/required-checks.jq`). So strict mode stays
safe: the filter skips the job only when `ci-changes.sh` exits with exactly 1 and the list of
PR files is complete (the files API lists 3000 files at most, so the list is compared with
`changed_files`). Any other result of the filter, and a failed `changes` job, runs the `check` job. A push to `main` always runs it. A new push to a PR branch
cancels the older `ci.yml` run of that PR (and the older `pr-title` run); runs on
`main` and the `release` workflow are never cancelled.

## Bootstrap note

The first commits (beads init, these docs) went straight to `main` before the
GitHub repo existed. From `mtt-zp3.12` onward, all work uses branches and PRs.
