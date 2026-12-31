#!/usr/bin/env bash
# Sourced by e2e.sh. Decides whether a failed check is a product FAIL or INCONCLUSIVE.
# INCONCLUSIVE (exit 5) needs proof of input that the harness did not post (keys, clicks, scrolls).
# A foreign front app alone stays a FAIL and only adds a hint.
# Needs: run_e2e, SCENARIO_RUNNING, INPUT_BASELINE, E2E_LEDGER, own_pids.
# shellcheck disable=SC2034  # VERDICT_* are read by e2e.sh

# Sets VERDICT_REASON (INCONCLUSIVE text) and VERDICT_HINT (extra FAIL text).
judge_failure() {
  VERDICT_REASON="" VERDICT_HINT=""
  [ "$SCENARIO_RUNNING" = 1 ] || return 0
  local out
  out="$(run_e2e interference --allowed "$(own_pids)" --baseline "$INPUT_BASELINE" --ledger "$E2E_LEDGER" 2>/dev/null)" || return 0
  VERDICT_REASON="$(echo "$out" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')"
  VERDICT_HINT="$(echo "$out" | sed -n 's/.*"hint":"\([^"]*\)".*/\1/p')"
}

# Exit 5: the run could not judge the product (environment), so it is not a product FAIL.
inconclusive() {
  echo "e2e INCONCLUSIVE (environment, not a product failure): $*" >&2
  echo "Run again and do not touch the keyboard, mouse or focus." >&2
  exit 5
}
