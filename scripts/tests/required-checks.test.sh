#!/usr/bin/env bash
# Tests for required-checks.jq. Run: scripts/tests/required-checks.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

failed=0
# expect <name> <expected problem count> <rollup json>
expect() {
  local name="$1" want="$2" rollup="$3" got
  got="$(jq -n -r -L scripts --argjson r "$rollup" 'include "required-checks"; {statusCheckRollup: $r} | normalize_checks | check_problems("normal")' | grep -c REFUSE || true)"
  if [ "$got" = "$want" ]; then echo "ok   $name"; else echo "FAIL $name (got $got, want $want)"; failed=1; fi
}

run() { printf '{"name":"%s","status":"COMPLETED","conclusion":"%s","startedAt":"%s"}' "$1" "$2" "$3"; }
lint="$(run lint SUCCESS 2026-01-01T00:00:00Z)"

expect "old failure, new success is green" 0 \
  "[$(run pr-title FAILURE 2026-01-01T00:00:00Z),$(run pr-title SUCCESS 2026-01-02T00:00:00Z),$lint]"
expect "old success, new failure is red" 1 \
  "[$(run pr-title SUCCESS 2026-01-01T00:00:00Z),$(run pr-title FAILURE 2026-01-02T00:00:00Z),$lint]"
expect "order in list does not matter" 0 \
  "[$(run pr-title SUCCESS 2026-01-02T00:00:00Z),$(run pr-title FAILURE 2026-01-01T00:00:00Z),$lint]"
expect "missing check is red" 1 "[$lint]"
expect "runs without times all count" 1 \
  '[{"name":"pr-title","conclusion":"FAILURE"},{"name":"pr-title","conclusion":"SUCCESS"},{"name":"lint","conclusion":"SUCCESS"}]'
expect "old success, newer untimed queued run is red" 1 \
  "[$(run pr-title SUCCESS 2026-01-01T00:00:00Z),{\"name\":\"pr-title\",\"status\":\"QUEUED\",\"conclusion\":\"\"},$lint]"
expect "old success, newer zero-time in-progress run is red" 1 \
  "[$(run pr-title SUCCESS 2026-01-01T00:00:00Z),{\"name\":\"pr-title\",\"status\":\"IN_PROGRESS\",\"conclusion\":\"\",\"startedAt\":\"0001-01-01T00:00:00Z\"},$lint]"
expect "old failure, newer queued timed run is red" 1 \
  "[$(run pr-title FAILURE 2026-01-01T00:00:00Z),{\"name\":\"pr-title\",\"status\":\"QUEUED\",\"conclusion\":\"\",\"startedAt\":\"2026-01-02T00:00:00Z\"},$lint]"
expect "matrix: old failure of one name stays red" 1 \
  "[$(run 'pr-title (macos-14)' FAILURE 2026-01-01T00:00:00Z),$(run 'pr-title (macos-15)' SUCCESS 2026-01-01T00:05:00Z),$lint]"
expect "matrix: two names both green" 0 \
  "[$(run 'pr-title (a)' SUCCESS 2026-01-01T00:00:00Z),$(run 'pr-title (b)' SUCCESS 2026-01-01T00:05:00Z),$lint]"

# A check run and a status context with the same name are separate groups (mtt-ac2.11 a).
status() { printf '{"__typename":"StatusContext","context":"%s","state":"%s"}' "$1" "$2"; }
crun() { printf '{"__typename":"CheckRun","name":"%s","status":"COMPLETED","conclusion":"%s","startedAt":"%s"}' "$1" "$2" "$3"; }
expect "newer red check run is not hidden by a green status context of the same name" 1 \
  "[$(crun pr-title FAILURE 2026-01-02T00:00:00Z),$(status pr-title SUCCESS),$lint]"
expect "red status context is not hidden by a green check run of the same name" 1 \
  "[$(crun pr-title SUCCESS 2026-01-02T00:00:00Z),$(status pr-title FAILURE),$lint]"
expect "green check run and green status context of one name" 0 \
  "[$(crun pr-title SUCCESS 2026-01-02T00:00:00Z),$(status pr-title SUCCESS),$lint]"
expect "old red check run, newer green run, with a green status context" 0 \
  "[$(crun pr-title FAILURE 2026-01-01T00:00:00Z),$(crun pr-title SUCCESS 2026-01-02T00:00:00Z),$(status pr-title SUCCESS),$lint]"

# A zero startedAt falls back to completedAt (mtt-ac2.11 b).
zero() { printf '{"name":"%s","status":"COMPLETED","conclusion":"%s","startedAt":"0001-01-01T00:00:00Z","completedAt":"%s"}' "$1" "$2" "$3"; }
expect "zero startedAt with an old completedAt: an old failure is not the newest" 0 \
  "[$(zero pr-title FAILURE 2026-01-01T00:00:00Z),$(run pr-title SUCCESS 2026-01-02T00:00:00Z),$lint]"
expect "zero startedAt with a new completedAt: a new failure is the newest" 1 \
  "[$(run pr-title SUCCESS 2026-01-01T00:00:00Z),$(zero pr-title FAILURE 2026-01-02T00:00:00Z),$lint]"
expect "zero startedAt and zero completedAt still counts as the newest" 1 \
  "[$(run pr-title SUCCESS 2026-01-01T00:00:00Z),$(zero pr-title FAILURE 0001-01-01T00:00:00Z),$lint]"

exit "$failed"
