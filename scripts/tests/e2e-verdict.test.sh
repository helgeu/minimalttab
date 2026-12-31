#!/usr/bin/env bash
# Tests for scripts/e2e-verdict.sh with a stubbed helper (no GUI). Run: scripts/tests/e2e-verdict.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
# shellcheck source=scripts/e2e-verdict.sh
source scripts/e2e-verdict.sh

failed=0
check() { # <name> <want> <got>
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (want '$2', got '$3')"; failed=1; fi
}

own_pids() { echo "10,11"; }
INPUT_BASELINE="1,2,3"
E2E_LEDGER="/dev/null"
SCENARIO_RUNNING=1

run_e2e() { echo '{"hint":"","inconclusive":true,"reason":"input that the test did not post: 2 key press(es)"}'; }
judge_failure
check "foreign input: reason set" "input that the test did not post: 2 key press(es)" "$VERDICT_REASON"

run_e2e() { echo '{"hint":"another app is in front (pid 99)","inconclusive":false,"reason":""}'; }
judge_failure
check "foreign front, no input: no reason" "" "$VERDICT_REASON"
check "foreign front, no input: hint set" "another app is in front (pid 99)" "$VERDICT_HINT"

run_e2e() { return 1; }
judge_failure
check "helper error: no verdict" "" "$VERDICT_REASON"

SCENARIO_RUNNING=0
run_e2e() { echo '{"inconclusive":true,"reason":"x"}'; }
judge_failure
check "scenario not running: no verdict" "" "$VERDICT_REASON"

code=0
out="$(inconclusive "why" 2>&1)" || code=$?
check "inconclusive exits 5" "5" "$code"
case "$out" in
  *"e2e INCONCLUSIVE (environment, not a product failure): why"*) echo "ok   inconclusive message" ;;
  *) echo "FAIL inconclusive message: $out"; failed=1 ;;
esac
exit "$failed"
