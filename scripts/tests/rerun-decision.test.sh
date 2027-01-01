#!/usr/bin/env bash
# Tests for rerun-decision.sh. Run: scripts/tests/rerun-decision.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

failed=0
NA='[{"message":"The job was not acquired by Runner of type hosted even after multiple attempts"}]'
OTHER='[{"message":"Process completed with exit code 1."}]'
# expect <name> <want-prefix> <json>
expect() {
  local got
  got="$(printf '%s' "$3" | scripts/rerun-decision.sh)"
  case "$got" in
    "$2"*) echo "ok   $1" ;;
    *) echo "FAIL $1 (got: $got)"; failed=1 ;;
  esac
}
job() { printf '{"name":"%s","conclusion":"%s","steps":%s,"annotations":%s}' "$1" "$2" "$3" "$4"; }
run() { printf '{"run_attempt":%s,"jobs":[%s]}' "$1" "$2"; }

expect "lost job (cancelled), attempt 1" rerun "$(run 1 "$(job check cancelled '[]' "$NA")")"
expect "lost job (failure), attempt 2" rerun "$(run 2 "$(job check failure '[]' "$NA")")"
expect "lost job, attempt 3" "skip: attempt 3" "$(run 3 "$(job check cancelled '[]' "$NA")")"
expect "real failure with steps" "skip: a failed job" "$(run 1 "$(job check failure '[{"name":"Check"}]' "$OTHER")")"
expect "no steps, other annotation" "skip: a failed job" "$(run 1 "$(job check cancelled '[]' "$OTHER")")"
expect "steps and not-acquired text" "skip: a failed job" "$(run 1 "$(job check failure '[{"name":"x"}]' "$NA")")"
expect "all jobs passed" "skip: no failed" "$(run 1 "$(job lint success '[{"name":"x"}]' '[]')")"
expect "lost + passed jobs" rerun "$(run 1 "$(job lint success '[{"name":"x"}]' '[]'),$(job check cancelled '[]' "$NA")")"
expect "lost + real failure" "skip: a failed job ran steps or has no not-acquired annotation: lint" "$(run 1 "$(job lint failure '[{"name":"x"}]' "$OTHER"),$(job check cancelled '[]' "$NA")")"
expect "two lost jobs" rerun "$(run 1 "$(job check cancelled '[]' "$NA"),$(job release failure '[]' "$NA")")"
expect "missing steps field" rerun "$(run 1 "{\"name\":\"c\",\"conclusion\":\"cancelled\",\"annotations\":$NA}")"
expect "skipped job ignored" rerun "$(run 1 "$(job x skipped '[]' '[]'),$(job check cancelled '[]' "$NA")")"
# A timed-out job is a real failure (mtt-ac2.9 MINOR 3).
expect "timed out job alone" "skip: a failed job ran steps or has no not-acquired annotation: check" "$(run 1 "$(job check timed_out '[{"name":"x"}]' '[]')")"
expect "lost job + timed out job" "skip: a failed job ran steps or has no not-acquired annotation: lint" "$(run 1 "$(job lint timed_out '[{"name":"x"}]' '[]'),$(job check cancelled '[]' "$NA")")"
expect "timed out job without steps and no annotation" "skip: a failed job" "$(run 1 "$(job check timed_out '[]' '[]')")"

if printf 'not json' | scripts/rerun-decision.sh >/dev/null 2>&1; then echo "FAIL bad input"; failed=1; else echo "ok   bad input fails"; fi
exit "$failed"
