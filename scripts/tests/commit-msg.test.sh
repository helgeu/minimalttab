#!/usr/bin/env bash
# Tests for .githooks/commit-msg: the hook fails on vale-commit alerts.
# Run: scripts/tests/commit-msg.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HOOK="$HERE/../../.githooks/commit-msg"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/commit-msg-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

if ! command -v vale-commit >/dev/null 2>&1; then
  echo "SKIP: vale-commit is not installed (the hook skips the check too)"
  exit 0
fi

run_hook() {
  printf '%b' "$1" >"$TMP/msg"
  "$HOOK" "$TMP/msg" >/dev/null 2>&1
}

warn_msg='fix(x): stop crash on empty input\n\nChanged the parser.\n\nAgent-Role: implementer\n'
clean_msg='fix(x): stop crash on empty input\n\nThe parser crashed because it read past the end of an empty list.\n\nAgent-Role: implementer\n'

if run_hook "$warn_msg"; then
  echo "FAIL: warning-only message passed the hook" >&2
  fails=$((fails + 1))
fi
if ! run_hook "$clean_msg"; then
  echo "FAIL: clean message was rejected" >&2
  fails=$((fails + 1))
fi
[ "$fails" -eq 0 ] && echo "commit-msg tests passed"
exit "$fails"
