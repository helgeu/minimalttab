#!/usr/bin/env bash
# Tests for scripts/load.sh. It uses 2 workers for 2 seconds.
# Run: scripts/tests/load.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOAD="$HERE/../load.sh"
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/load-test.XXXXXX")"
fails=0
parent=""
worker_pids=()

cleanup() {
  local pid
  for pid in ${worker_pids[@]+"${worker_pids[@]}"} ${parent:+"$parent"}; do
    if pid_alive "$pid"; then terminate_pid "$pid" || true; fi
  done
  rm -rf "$TMP"
}
trap cleanup EXIT

fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

read_workers() {
  worker_pids=()
  local line
  while read -r line; do
    case "$line" in "worker "*) worker_pids+=("${line#worker }") ;; esac
  done <"$1"
}

assert_none_alive() {
  local pid
  for pid in "${worker_pids[@]}"; do
    if pid_alive "$pid"; then fail "$1: worker $pid survived"; fi
  done
}

# 1. Normal end.
"$LOAD" 2 2 >"$TMP/normal.out"
read_workers "$TMP/normal.out"
[ "${#worker_pids[@]}" -eq 2 ] || fail "normal: expected 2 workers"
assert_none_alive "normal end"

# 2. Parent killed with TERM.
"$LOAD" 2 2 >"$TMP/term.out" &
parent=$!
for _ in $(seq 1 30); do
  [ "$(grep -c '^worker ' "$TMP/term.out")" -ge 2 ] && break
  sleep 0.1
done
read_workers "$TMP/term.out"
[ "${#worker_pids[@]}" -eq 2 ] || fail "term: expected 2 workers"
terminate_pid "$parent" &
stopper=$!
wait "$parent" 2>/dev/null || true
wait "$stopper" || fail "term: parent did not stop"
parent=""
sleep 0.3
assert_none_alive "parent TERM"

# 3. Out-of-range input is refused.
if "$LOAD" 2 61 >/dev/null 2>&1; then fail "61 seconds accepted"; fi
if "$LOAD" 9 2 >/dev/null 2>&1; then fail "9 workers accepted"; fi

[ "$fails" -eq 0 ] || exit 1
echo "load tests: ok"
