#!/usr/bin/env bash
# Tests for scripts/check-conflicts.sh. Run: scripts/tests/check-conflicts.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../check-conflicts.sh"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/check-conflicts.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

# Update the local bare "origin" from the work repo. No push, so no real remote is touched.
publish() { git -C "$tmp/origin.git" fetch -q "$tmp/work" '+refs/heads/main:refs/heads/main'; }

git init -q --bare "$tmp/origin.git"
git init -q -b main "$tmp/work"
cd "$tmp/work"
git remote add origin "$tmp/origin.git"
echo base >a.txt && echo base >b.txt
git add . && git commit -q -m base
publish

git switch -q -c clean
echo new >c.txt && git add . && git commit -q -m clean

git switch -q main && git switch -q -c conflict
echo branch >a.txt && git commit -q -am branch

git switch -q main
echo main >a.txt && git commit -q -am main
publish

rc=0
out="$("$SCRIPT" conflict 2>&1)" || rc=$?
[ "$rc" = 1 ] || fail "conflict branch: expected exit 1, got $rc"
case "$out" in *a.txt*) ;; *) fail "conflict branch: output lacks a.txt: $out" ;; esac
case "$out" in *b.txt*) fail "conflict branch: output lists b.txt" ;; esac

rc=0
out="$("$SCRIPT" clean 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "clean branch: expected exit 0, got $rc"
[ -z "$out" ] || fail "clean branch: expected no output, got: $out"

rc=0
out="$("$SCRIPT" no-such-ref 2>&1)" || rc=$?
[ "$rc" = 2 ] || fail "missing ref: expected exit 2, got $rc"
case "$out" in *"not found"*) ;; *) fail "missing ref: output lacks 'not found': $out" ;; esac
case "$out" in *"conflicts with"*) fail "missing ref: reported as conflict: $out" ;; esac

rc=0
out="$(GIT_DIR="$tmp/nonexistent" "$SCRIPT" clean 2>&1)" || rc=$?
[ "$rc" = 128 ] || fail "broken repo: expected exit 128, got $rc"
case "$out" in *"2.38"*) fail "broken repo: printed the git 2.38 message: $out" ;; esac

rc=0
out="$(BASE_REF=origin/no-such NO_FETCH=1 "$SCRIPT" clean 2>&1)" || rc=$?
[ "$rc" = 0 ] || fail "missing base: expected exit 0, got $rc"
case "$out" in *"origin/no-such not found"*) ;; *) fail "missing base: output lacks the note: $out" ;; esac

[ "$fails" = 0 ] || exit 1
echo "check-conflicts tests passed"
