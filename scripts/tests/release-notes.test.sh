#!/usr/bin/env bash
# Tests for scripts/release-notes.sh: only feat and fix subjects, no merges, empty range, tag range.
# Run: scripts/tests/release-notes.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../release-notes.sh"
# shellcheck source=scripts/tests/lib-test.sh
source "$HERE/lib-test.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/release-notes-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
# shellcheck source=scripts/release-notes.sh
source "$SCRIPT"

fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }
eq() { if [ "$1" != "$2" ]; then fail "$3 (got '$1', want '$2')"; fi; }
contains() { if ! grep -qF -- "$2" <<<"$1"; then fail "$3 (missing '$2')"; fi; }
lacks() { if grep -qF -- "$2" <<<"$1"; then fail "$3 (found '$2')"; fi; }

out="$(printf '%s\n' 'feat(app): add a menu item' 'fix: stop a crash' 'chore: bump' 'docs(x): words' 'refactor: tidy' 'feat(api)!: change format' | notes_from_subjects)"
contains "$out" "### New" "feat heading"
contains "$out" "- Add a menu item" "feat line"
contains "$out" "- Change format" "breaking feat line"
contains "$out" "### Fixed" "fix heading"
contains "$out" "- Stop a crash" "fix line"
lacks "$out" "bump" "chore left out"
lacks "$out" "words" "docs left out"
lacks "$out" "tidy" "refactor left out"
only_fix="$(printf '%s\n' 'fix: one' | notes_from_subjects)"
lacks "$only_fix" "### New" "no empty New heading"
eq "$(printf '' | notes_from_subjects)" "No user-facing changes in this release." "empty range"
eq "$(printf '%s\n' 'chore: x' | notes_from_subjects)" "No user-facing changes in this release." "no feat or fix"

# Range from the newest v* tag, merge commits left out (a temporary git repo).
REPO="$TMP/repo"
git init -q -b main "$REPO"
git -C "$REPO" config user.email t@example.com
git -C "$REPO" config user.name t
git -C "$REPO" commit -q --allow-empty -m "feat: before the tag"
git -C "$REPO" tag v0.1.0
git -C "$REPO" commit -q --allow-empty -m "fix: after the tag"
git -C "$REPO" switch -q -c side
git -C "$REPO" commit -q --allow-empty -m "feat: on a side branch"
git -C "$REPO" switch -q main
git -C "$REPO" merge -q --no-ff side -m "feat: merge side branch"
export RELEASE_NOTES_REPO="$REPO"
release_notes_main --version 1.2.3 --out "$TMP/out" >/dev/null
notes="$(cat "$TMP/out/MinimAltTab-1.2.3.md")"
contains "$notes" "- After the tag" "fix after the tag"
contains "$notes" "- On a side branch" "feat from the merged branch"
lacks "$notes" "before the tag" "commit before the tag left out"
lacks "$notes" "Merge side branch" "merge commit left out"
release_notes_main --version 1.2.3 --out "$TMP/out" --since HEAD >/dev/null
eq "$(cat "$TMP/out/MinimAltTab-1.2.3.md")" "No user-facing changes in this release." "empty range file"
RC=0
release_notes_main --version bad >/dev/null 2>&1 || RC=$?
eq "$RC" 2 "bad version exit"

# A committed docs/release-notes/X.Y.Z.md replaces the commit subjects (same text for feed and release page).
export RELEASE_NOTES_DIR="$TMP/notes"
mkdir -p "$RELEASE_NOTES_DIR"
printf 'Switching now ignores stray keys while the panel is open.\n' >"$RELEASE_NOTES_DIR/1.2.3.md"
release_notes_main --version 1.2.3 --out "$TMP/out" >/dev/null
eq "$(cat "$TMP/out/MinimAltTab-1.2.3.md")" "Switching now ignores stray keys while the panel is open." "hand-written notes used"
release_notes_main --version 1.2.4 --out "$TMP/out" >/dev/null
contains "$(cat "$TMP/out/MinimAltTab-1.2.4.md")" "- After the tag" "other version falls back to subjects"
printf ' \n\n' >"$RELEASE_NOTES_DIR/1.2.5.md"
release_notes_main --version 1.2.5 --out "$TMP/out" >/dev/null
contains "$(cat "$TMP/out/MinimAltTab-1.2.5.md")" "- After the tag" "blank notes file falls back to subjects"
printf 'Bad ]]> text\n' >"$RELEASE_NOTES_DIR/1.2.6.md"
RC=0
err="$(release_notes_main --version 1.2.6 --out "$TMP/out6" 2>&1 >/dev/null)" || RC=$?
eq "$RC" 1 "CDATA end in notes exit"
contains "$err" "CDATA" "CDATA end message"
unset RELEASE_NOTES_DIR

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "release-notes tests ok"
