#!/usr/bin/env bash
# Tests for scripts/swiftlint-staged.sh with a fake swiftlint and a fake nix on PATH.
# Run: scripts/tests/swiftlint-staged.test.sh
# SWIFTLINT_STAGED_SCRIPT names another copy of the script (used for mutation checks).
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="${SWIFTLINT_STAGED_SCRIPT:-$HERE/../swiftlint-staged.sh}"
CONFIG="$HERE/../../.swiftlint.yml"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/swiftlint-staged-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export TMPDIR="$tmp"

fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

# Only the tools the script needs, so the host swiftlint and nix never leak in.
mkdir "$tmp/shims" "$tmp/fake-swiftlint" "$tmp/fake-nix"
for tool in git awk sed mktemp rm mkdir dirname cat basename; do
  ln -s "$(command -v "$tool")" "$tmp/shims/$tool"
done

# A fake tool logs its name, its folder and its arguments. It copies every .swift argument
# to the content log. It prints $FAKE_OUT and exits with $FAKE_EXIT (default 0).
# shellcheck disable=SC2016
fake_body='
echo "$(basename "$0") cwd=$(pwd -P) $*" >>"$LOG"
for a in "$@"; do
  case "$a" in *.swift) { echo "== $a"; cat "$a"; } >>"$LOG.content" ;; esac
done
[ ! -f .swiftlint.yml ] || cat .swiftlint.yml >>"$LOG.config"
[ -z "${FAKE_OUT:-}" ] || echo "$FAKE_OUT"
exit "${FAKE_EXIT:-0}"
'
printf '#!/bin/sh\n%s' "$fake_body" >"$tmp/fake-swiftlint/swiftlint"
printf '#!/bin/sh\n%s' "$fake_body" >"$tmp/fake-nix/nix"
chmod +x "$tmp/fake-swiftlint/swiftlint" "$tmp/fake-nix/nix"

LOG="$tmp/log"
export LOG
PATH_NONE="$tmp/shims"
PATH_SWL="$tmp/shims:$tmp/fake-swiftlint"
PATH_NIX="$tmp/shims:$tmp/fake-nix"
PATH_BOTH="$tmp/shims:$tmp/fake-swiftlint:$tmp/fake-nix"

repo="$tmp/repo"
git init -q -b main "$repo"
cd "$repo"
git config commit.gpgsign false
cp "$CONFIG" .swiftlint.yml
mkdir -p minimalttab "minimalttabTests" other
echo 'let keepme = 1' >minimalttab/Old.swift
echo 'let keepme = 2' >"minimalttab/Old Name.swift"
git add . && git commit -q -m base

reset_repo() {
  git reset -q --hard
  git clean -qfd
  mkdir -p other minimalttabTests
  rm -f "$LOG" "$LOG.content" "$LOG.config"
}

# Usage: run_script <path> ; sets rc and out.
rc=0
out=""
run_script() {
  rc=0
  out="$(PATH="$1" "$BASH" "$SCRIPT" 2>&1)" || rc=$?
}

# 1. No staged Swift file: exit 0, no call, even when no tool exists.
reset_repo
echo 'text' >notes.txt && git add notes.txt
run_script "$PATH_NONE"
[ "$rc" = 0 ] || fail "no swift file: expected exit 0, got $rc: $out"
[ ! -e "$LOG" ] || fail "no swift file: a tool was called"

# 2. Staged Swift file outside the included folders: exit 0, no call.
reset_repo
echo 'let x = 1' >other/Out.swift && git add other/Out.swift
run_script "$PATH_BOTH"
[ "$rc" = 0 ] || fail "outside folder: expected exit 0, got $rc: $out"
[ ! -e "$LOG" ] || fail "outside folder: a tool was called"

# 3. Staged file in an included folder: swiftlint runs with strict and quiet, in a temp tree.
reset_repo
echo 'let staged = 1' >minimalttab/New.swift && git add minimalttab/New.swift
run_script "$PATH_BOTH"
[ "$rc" = 0 ] || fail "clean file: expected exit 0, got $rc: $out"
[ "$(wc -l <"$LOG" | tr -d ' ')" = 1 ] || fail "clean file: expected one tool call: $(cat "$LOG")"
grep -q '^swiftlint ' "$LOG" || fail "clean file: swiftlint on PATH was not used first: $(cat "$LOG")"
for want in 'lint' '--strict' '--quiet' '--no-cache' '--force-exclude' 'minimalttab/New.swift'; do
  grep -q -- "$want" "$LOG" || fail "clean file: argument '$want' missing: $(cat "$LOG")"
done
# SwiftLint must never change files in a hook.
for unwanted in '--fix' '--autocorrect' '--format'; do
  ! grep -q -e "$unwanted" "$LOG" || fail "clean file: argument '$unwanted' must not be passed: $(cat "$LOG")"
done
case "$(cat "$LOG")" in *"cwd=$(pwd -P) "*) fail "clean file: ran in the working tree, not a temp tree" ;; esac

# 4. The staged content is linted, not the working tree file.
reset_repo
echo 'let stagedVersion = 1' >minimalttab/New.swift && git add minimalttab/New.swift
echo 'let worktreeVersion = 2' >minimalttab/New.swift
run_script "$PATH_SWL"
grep -q 'stagedVersion' "$LOG.content" || fail "staged content: the staged text was not linted"
! grep -q 'worktreeVersion' "$LOG.content" || fail "staged content: the working tree text was linted"

# 5. A finding: exit 1 with a summary line.
reset_repo
echo 'let bad = 1' >minimalttab/New.swift && git add minimalttab/New.swift
rc=0
out="$(PATH="$PATH_SWL" FAKE_EXIT=2 FAKE_OUT="a finding" "$BASH" "$SCRIPT" 2>&1)" || rc=$?
[ "$rc" = 1 ] || fail "finding: expected exit 1, got $rc"
case "$out" in *"a finding"*"SwiftLint findings"*) ;; *) fail "finding: output wrong: $out" ;; esac

# 5b. The output names the relative path, not the temp folder. The fake prints the
# absolute path of the temp tree, as SwiftLint does.
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "$(pwd -P)/minimalttab/New.swift:1:5: error: Force Cast Violation (force_cast)"\nexit 2\n' \
  >"$tmp/fake-swiftlint/swiftlint"
run_script "$PATH_SWL"
[ "$rc" = 1 ] || fail "finding path: expected exit 1, got $rc"
case "$out" in *"minimalttab/New.swift:1:5: error"*) ;; *) fail "finding path: output lacks the finding: $out" ;; esac
case "$out" in */tree/*) fail "finding path: output shows the temp folder: $out" ;; esac
printf '#!/bin/sh\n%s' "$fake_body" >"$tmp/fake-swiftlint/swiftlint"

# 6. Neither swiftlint nor nix: exit 1 with the message.
reset_repo
echo 'let x = 1' >minimalttab/New.swift && git add minimalttab/New.swift
run_script "$PATH_NONE"
[ "$rc" = 1 ] || fail "no tool: expected exit 1, got $rc"
case "$out" in *"neither 'swiftlint' nor 'nix' is installed"*"setup/nix"*) ;; *) fail "no tool: message wrong: $out" ;; esac

# 7. No swiftlint on PATH: go through nix shell.
reset_repo
echo 'let x = 1' >minimalttab/New.swift && git add minimalttab/New.swift
run_script "$PATH_NIX"
[ "$rc" = 0 ] || fail "nix: expected exit 0, got $rc: $out"
grep -q '^nix ' "$LOG" || fail "nix: nix was not called: $(cat "$LOG")"
grep -q -- "--extra-experimental-features nix-command flakes shell nixpkgs#swiftlint -c swiftlint lint" "$LOG" ||
  fail "nix: wrong command: $(cat "$LOG")"
grep -q -- '--strict' "$LOG" || fail "nix: --strict missing"
reset_repo
echo 'let x = 1' >minimalttab/New.swift && git add minimalttab/New.swift
rc=0
out="$(PATH="$PATH_NIX" FAKE_EXIT=1 "$BASH" "$SCRIPT" 2>&1)" || rc=$?
[ "$rc" = 1 ] || fail "nix finding: expected exit 1, got $rc"

# 8. A name with spaces is one argument.
reset_repo
echo 'let spaced = 1' >"minimalttab/My File.swift" && git add "minimalttab/My File.swift"
run_script "$PATH_SWL"
[ "$rc" = 0 ] || fail "spaces: expected exit 0, got $rc: $out"
grep -q -- 'minimalttab/My File.swift' "$LOG.content" || fail "spaces: file not linted as one path"
grep -q -- '== minimalttab/My File.swift' "$LOG.content" || fail "spaces: file not passed as one argument"

# 9. A deleted file is not linted; with nothing else staged there is no call.
reset_repo
git rm -q minimalttab/Old.swift
run_script "$PATH_NONE"
[ "$rc" = 0 ] || fail "deleted: expected exit 0, got $rc: $out"
[ ! -e "$LOG" ] || fail "deleted: a tool was called"
echo 'let other = 1' >minimalttab/Other.swift && git add minimalttab/Other.swift
run_script "$PATH_SWL"
grep -q 'minimalttab/Other.swift' "$LOG" || fail "deleted plus new: new file not linted"
! grep -q 'Old.swift' "$LOG" || fail "deleted plus new: deleted file passed: $(cat "$LOG")"

# 10. A renamed file is linted under the new name.
reset_repo
git mv minimalttab/Old.swift minimalttabTests/Renamed.swift
run_script "$PATH_SWL"
[ "$rc" = 0 ] || fail "rename: expected exit 0, got $rc: $out"
grep -q 'minimalttabTests/Renamed.swift' "$LOG" || fail "rename: new name not linted: $(cat "$LOG" 2>/dev/null)"
! grep -q 'minimalttab/Old.swift' "$LOG" || fail "rename: old name passed"

# 10b. The staged config is used, not the working tree config: for the file list and for swiftlint.
reset_repo
printf '# staged-config-marker\n' >>.swiftlint.yml && git add .swiftlint.yml
printf '# worktree-config-marker\n' >>.swiftlint.yml
echo 'let x = 1' >minimalttab/New.swift && git add minimalttab/New.swift
run_script "$PATH_SWL"
[ "$rc" = 0 ] || fail "staged config: expected exit 0, got $rc: $out"
grep -q 'staged-config-marker' "$LOG.config" || fail "staged config: swiftlint did not get the staged config"
! grep -q 'worktree-config-marker' "$LOG.config" || fail "staged config: swiftlint got the working tree config"
reset_repo
printf 'included:\n  - other\n' >.swiftlint.yml && git add .swiftlint.yml
cp "$CONFIG" .swiftlint.yml
echo 'let x = 1' >other/In.swift && echo 'let y = 1' >minimalttab/Out.swift && git add other/In.swift minimalttab/Out.swift
run_script "$PATH_SWL"
grep -q 'other/In.swift' "$LOG" || fail "staged folder list: a file of the staged folder was not linted: $(cat "$LOG" 2>/dev/null)"
! grep -q 'minimalttab/Out.swift' "$LOG" || fail "staged folder list: the working tree folder list was used"

# 11. The config is missing from the index: exit 1.
reset_repo
git rm -q --cached .swiftlint.yml
echo 'let x = 1' >minimalttab/New.swift && git add minimalttab/New.swift
run_script "$PATH_SWL"
[ "$rc" = 1 ] || fail "no config: expected exit 1, got $rc"
case "$out" in *".swiftlint.yml is not in the index"*) ;; *) fail "no config: message wrong: $out" ;; esac
[ ! -e "$LOG" ] || fail "no config: swiftlint was called"

[ "$fails" = 0 ] || exit 1
echo "swiftlint-staged tests passed"
