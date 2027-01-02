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
out="$("$R/scripts/review-authors.sh" 2>/dev/null)"
if [ "$out" = '["main-owner"]' ]; then ok "reads origin/main, not the working tree"; else bad "origin/main: $out"; fi

# A line with an inner space or other characters is ignored with a warning, never joined.
printf 'hel geu\nowner\n-bad\nbad-\na--b\nx_y\ngood-one\n' >"$T/strict"
out="$(MTT_REVIEW_AUTHORS_FILE="$T/strict" "$HERE/../review-authors.sh" 2>"$T/strict.err")"
if [ "$out" = '["owner","good-one"]' ]; then ok "strict parser keeps only valid logins"; else bad "strict: $out"; fi
if grep -qF "ignored line that is not one login: hel geu" "$T/strict.err" && [ "$(grep -c ignored "$T/strict.err")" = 5 ]; then ok "strict parser warns for each ignored line"; else bad "strict warnings: $(cat "$T/strict.err")"; fi
printf 'hel geu\n' >"$T/only-bad"
rc=0
MTT_REVIEW_AUTHORS_FILE="$T/only-bad" "$HERE/../review-authors.sh" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then ok "a list with only invalid lines fails"; else bad "only invalid (rc=$rc)"; fi

# A login over 39 characters is invalid; a "#" inside a word makes the line invalid; a "#" after a space is a comment.
long40="$(printf 'a%.0s' $(seq 1 40))"
long39="$(printf 'b%.0s' $(seq 1 39))"
printf '%s\n%s\nhel#geu\nowner # note\n#full\n' "$long40" "$long39" >"$T/lim"
out="$(MTT_REVIEW_AUTHORS_FILE="$T/lim" "$HERE/../review-authors.sh" 2>"$T/lim.err")"
if [ "$out" = "[\"$long39\",\"owner\"]" ]; then ok "39 characters pass, 40 and inner # are ignored"; else bad "limits: $out"; fi
if grep -qF "hel#geu" "$T/lim.err" && [ "$(grep -c ignored "$T/lim.err")" = 2 ]; then ok "over-long and inner-# lines warn"; else bad "limit warnings: $(cat "$T/lim.err")"; fi

# The script fetches origin/main first (a local bare repo as origin, no network).
B="$T/origin.git"
git init -q --bare -b main "$B"
git -C "$R" remote add origin "$B"
git -C "$R" push -q origin main
echo "owner-two" >"$R/.github/review-authors"
git -C "$R" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null commit -q -am "change list"
git -C "$R" push -q origin main
out="$("$R/scripts/review-authors.sh" 2>"$T/fetch.err")"
if [ "$out" = '["owner-two"]' ] && [ ! -s "$T/fetch.err" ]; then ok "fetches origin/main before it reads the list"; else bad "fetch: $out $(cat "$T/fetch.err")"; fi

# A failed fetch warns and uses the local ref.
git -C "$R" remote set-url origin "$T/does-not-exist.git"
out="$("$R/scripts/review-authors.sh" 2>"$T/nofetch.err")"
if [ "$out" = '["owner-two"]' ] && [ "$(cat "$T/nofetch.err")" = "review-authors: origin/main not refreshed (fetch failed); using the local ref" ]; then ok "a failed fetch warns and uses the local ref"; else bad "fetch failure: $out $(cat "$T/nofetch.err")"; fi

[ "$fails" -eq 0 ] || exit 1
echo "ok   review-authors.sh tests"
