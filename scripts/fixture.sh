#!/usr/bin/env bash
# Control the mttFixture test app. Window titles must be unique. Usage:
#   fixture.sh start [Alpha,Beta,Gamma] | minimize <title> | unminimize <title>
#   fixture.sh hide | unhide | close <title> | quit
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

send() {
  [ -x "$E2E_TOOL" ] || "$ROOT/scripts/build-harness.sh"
  "$E2E_TOOL" fixture "$@" >/dev/null
}

is_running() {
  pgrep -x mttFixture >/dev/null 2>&1
}

start() {
  local titles="${1:-Alpha,Beta,Gamma}"
  if [ -n "$(echo "$titles" | tr ',' '\n' | sort | uniq -d)" ]; then
    echo "window titles must be unique: $titles" >&2
    exit 2
  fi
  [ -d "$FIXTURE_APP" ] || "$ROOT/scripts/build-harness.sh"
  if is_running; then
    echo "fixture already running" >&2
    exit 1
  fi
  open -n "$FIXTURE_APP" --args --windows "$titles"
  for _ in $(seq 1 50); do
    is_running && return 0
    sleep 0.1
  done
  echo "fixture did not start" >&2
  exit 1
}

cmd="${1:-}"
case "$cmd" in
  start) start "${2:-}" ;;
  minimize | unminimize | close)
    [ -n "${2:-}" ] || { echo "usage: fixture.sh $cmd <title>" >&2; exit 2; }
    send "$cmd" "$2" ;;
  hide | unhide) send "$cmd" ;;
  quit)
    send quit
    for _ in $(seq 1 30); do is_running || exit 0; sleep 0.1; done
    pkill -x mttFixture || true ;;
  *) echo "usage: fixture.sh start [titles] | minimize|unminimize|close <title> | hide | unhide | quit" >&2; exit 2 ;;
esac
