#!/usr/bin/env bash
# Tests for scripts/review-authors.sh. Run: scripts/tests/review-authors.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/review-authors-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

printf '# comment\nowner  # trailing\n\n  second \n' >"$T/list"
out="$(MTT_REVIEW_AUTHORS_FILE="$T/list" "$HERE/../review-authors.sh")"
if [ "$out" = '["owner","second"]' ]; then ok "parses logins, comments and blanks"; else bad "parse: $out"; fi

: >"$T/empty"
rc=0
out="$(MTT_REVIEW_AUTHORS_FILE="$T/empty" "$HERE/../review-authors.sh" 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "missing or empty" <<<"$out"; then ok "an empty list fails"; else bad "empty (rc=$rc): $out"; fi

rc=0
MTT_REVIEW_AUTHORS_FILE="$T/none" "$HERE/../review-authors.sh" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then ok "a missing file fails"; else bad "missing (rc=$rc)"; fi

# Without the env file the list comes from origin/main, not from the working tree.
R="$T/repo"
git init -q -b main "$R"
mkdir -p "$R/scripts" "$R/.github"
cp "$HERE/../review-authors.sh" "$R/scripts/"
echo main-owner >"$R/.github/review-authors"
git -C "$R" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null add -A
git -C "$R" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null commit -q -m init
git -C "$R" update-ref refs/remotes/origin/main HEAD
echo head-stranger >"$R/.github/review-authors"
out="$("$R/scripts/review-authors.sh")"
if [ "$out" = '["main-owner"]' ]; then ok "reads origin/main, not the working tree"; else bad "origin/main: $out"; fi

[ "$fails" -eq 0 ] || exit 1
echo "ok   review-authors.sh tests"
