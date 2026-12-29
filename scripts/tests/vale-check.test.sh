#!/usr/bin/env bash
# Tests for scripts/vale-check.sh.
# Run: scripts/tests/vale-check.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CHECK="$HERE/../vale-check.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/vale-check-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

if ! command -v vale-commit >/dev/null 2>&1; then
  echo "SKIP: vale-commit is not installed"
  exit 0
fi

expect() {
  local want="$1" name="$2"
  shift 2
  local rc=0
  "$@" >"$TMP/out" 2>&1 || rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "FAIL: $name (exit $rc, want $want)" >&2
    fails=$((fails + 1))
  fi
}

warn_msg='fix(x): stop crash on empty input\n\nChanged the parser.\n'
clean_msg='fix(x): stop crash on empty input\n\nThe parser crashed because it read past the end of an empty list.\n'

expect 1 "suggestion-level alert fails" bash -c "printf '%b' '$warn_msg' | '$CHECK' -"
expect 0 "clean message passes" bash -c "printf '%b' '$clean_msg' | '$CHECK' -"

mkdir "$TMP/bin"
printf '#!/bin/sh\necho "all fine"\n' >"$TMP/bin/vale-commit"
chmod +x "$TMP/bin/vale-commit"
expect 1 "missing summary line fails" env PATH="$TMP/bin:$PATH" "$CHECK" -
grep -q "output format changed" "$TMP/out" || {
  echo "FAIL: missing summary line gives no clear message" >&2
  fails=$((fails + 1))
}

[ "$fails" -eq 0 ] && echo "vale-check tests passed"
exit "$fails"
