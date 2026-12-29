#!/usr/bin/env bash
# Tests for scripts/verify-release.sh: argument handling and output parsing (fixture text).
# Run: scripts/tests/verify-release.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../verify-release.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/verify-release-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
# shellcheck source=scripts/verify-release.sh
source "$SCRIPT"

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

good='Executable=/x/MinimAltTab.app/Contents/MacOS/MinimAltTab
CodeDirectory v=20500 size=900 flags=0x10000(runtime) hashes=20+7 location=embedded
Authority=Apple Development: A (B)
Timestamp=Dec 29, 2026 at 10:00:00
TeamIdentifier=ABCDE12345'
bad='CodeDirectory v=20400 size=900 flags=0x2(adhoc) hashes=20+7 location=embedded
Signature=adhoc'
ents_dbg='<dict><key>com.apple.security.get-task-allow</key><true/></dict>'

expect 0 "runtime flag found" has_runtime_flag <<<"$good"
expect 1 "runtime flag missing" has_runtime_flag <<<"$bad"
expect 0 "timestamp found" has_timestamp <<<"$good"
expect 1 "timestamp missing" has_timestamp <<<"$bad"
expect 0 "get-task-allow found" has_get_task_allow <<<"$ents_dbg"
expect 1 "get-task-allow missing" has_get_task_allow <<<""

expect 2 "no argument" "$SCRIPT"
expect 2 "unknown flag" "$SCRIPT" --bogus
expect 2 "two apps" "$SCRIPT" a b
expect 2 "missing dir" "$SCRIPT" "$TMP/none.app"
expect 1 "unsigned app fails" "$SCRIPT" "$TMP"

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "verify-release tests ok"
