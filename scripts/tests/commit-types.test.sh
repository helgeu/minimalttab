#!/usr/bin/env bash
# Tests that commit-msg and worktree.sh both read scripts/commit-types.txt.
# Run: scripts/tests/commit-types.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/../.."
TMP="$(mktemp -d "${TMPDIR:-/tmp}/commit-types-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

mkdir -p "$TMP/.githooks" "$TMP/scripts"
cp "$ROOT/.githooks/commit-msg" "$ROOT/.githooks/lib.sh" "$TMP/.githooks/"
cp "$ROOT/scripts/worktree.sh" "$TMP/scripts/"
printf '%s\n' zzz yyy >"$TMP/scripts/commit-types.txt"
git -C "$TMP" init -q

printf 'zzz: ok\n' >"$TMP/msg"
out="$("$TMP/.githooks/commit-msg" "$TMP/msg" 2>&1 || true)"
if grep -q "Types: zzz yyy" <<<"$out"; then :; else
  # zzz is valid; use an invalid type to see the list
  printf 'feat: x\n' >"$TMP/msg"
  out="$("$TMP/.githooks/commit-msg" "$TMP/msg" 2>&1 || true)"
  grep -q "Types: zzz yyy" <<<"$out" || { echo "FAIL: commit-msg ignores the shared types file: $out" >&2; fails=$((fails + 1)); }
fi

out="$("$TMP/scripts/worktree.sh" create feat/x 2>&1 || true)"
grep -q "zzz yyy" <<<"$out" || { echo "FAIL: worktree.sh ignores the shared types file: $out" >&2; fails=$((fails + 1)); }

rm "$TMP/scripts/commit-types.txt"
out="$("$TMP/.githooks/commit-msg" "$TMP/msg" 2>&1 || true)"
grep -q "commit type list .* is missing" <<<"$out" || { echo "FAIL: commit-msg: no clear error for a missing file: $out" >&2; fails=$((fails + 1)); }
out="$("$TMP/scripts/worktree.sh" create feat/x 2>&1 || true)"
grep -q "commit type list .* is missing" <<<"$out" || { echo "FAIL: worktree.sh: no clear error for a missing file: $out" >&2; fails=$((fails + 1)); }

[ "$fails" -eq 0 ] && echo "ok"
exit "$fails"
