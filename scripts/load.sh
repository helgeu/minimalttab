#!/usr/bin/env bash
# Run N CPU workers for at most S seconds. Stops all workers on exit.
# Usage: load.sh <workers> <seconds>   (workers 1-8, seconds 1-60)
# More than 2 workers or 2 seconds needs the owner's OK first (docs/ai/OWNER-ACTIONS.md).
# A trap cannot catch SIGKILL. Each worker also stops by itself at its time limit.
# Prints one line per worker: "worker <pid>".
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/lib.sh
source "$HERE/lib.sh"

MAX_WORKERS=8
MAX_SECONDS=60

die() { echo "load: $*" >&2; exit 2; }
is_count() { [[ "${1:-}" =~ ^[0-9]+$ ]]; }

n="${1:-}"
s="${2:-}"
is_count "$n" && [ "$n" -ge 1 ] && [ "$n" -le "$MAX_WORKERS" ] || die "workers must be 1-$MAX_WORKERS"
is_count "$s" && [ "$s" -ge 1 ] && [ "$s" -le "$MAX_SECONDS" ] || die "seconds must be 1-$MAX_SECONDS"

pids=()
cleanup() {
  local pid
  trap - EXIT INT TERM
  for pid in ${pids[@]+"${pids[@]}"}; do
    terminate_pid "$pid" || true
  done
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

worker() {
  local end=$((SECONDS + s))
  while [ "$SECONDS" -lt "$end" ]; do :; done
}

for _ in $(seq 1 "$n"); do
  worker &
  pids+=("$!")
  echo "worker $!"
done
for pid in "${pids[@]}"; do
  wait "$pid" || true
done
