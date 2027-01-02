#!/usr/bin/env bash
# Tests for scripts/ci-scenario-summary.sh and its use in e2e-spike.yml (mtt-zp3.56).
# Run: scripts/tests/ci-scenario-summary.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../ci-scenario-summary.sh"
WORKFLOW="$HERE/../../.github/workflows/e2e-spike.yml"
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

out="$("$SCRIPT" smoke=success hotkey=success 2>&1)" || fail "all success must exit 0"
grep -qF "smoke: PASS" <<<"$out" || fail "missing PASS line for smoke"

rc=0
out="$("$SCRIPT" smoke=success hotkey=failure mru=skipped 2>&1)" || rc=$?
[ "$rc" = 1 ] || fail "a failed scenario must exit 1 (got $rc)"
grep -qF "hotkey: FAIL (failure)" <<<"$out" || fail "missing FAIL line for hotkey"
grep -qF "smoke: PASS" <<<"$out" || fail "a later failure must not hide a pass"
rc=0
"$SCRIPT" mru=skipped >/dev/null 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "a skipped scenario must exit 1 (got $rc)"
rc=0
"$SCRIPT" >/dev/null 2>&1 || rc=$?
[ "$rc" = 2 ] || fail "no arguments must exit 2 (got $rc)"

grep -qF "scripts/ci-scenario-summary.sh" "$WORKFLOW" || fail "e2e-spike.yml must run ci-scenario-summary.sh"
for s in smoke hotkey windows mru record switch startup; do
  grep -qF "$s=\${{ steps.$s.outcome }}" "$WORKFLOW" || fail "e2e-spike.yml: the gate misses the outcome of $s"
done

[ "$fails" = 0 ] || exit 1
echo "ci-scenario-summary tests: PASS"
