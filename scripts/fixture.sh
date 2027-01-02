#!/usr/bin/env bash
# Control the mttFixture test app. Window titles must be unique. Usage:
#   fixture.sh start [Alpha,Beta,Gamma] | minimize <title> | unminimize <title> | orderout <title> | orderin <title> | open <title> | float | unfloat | busy on|off
#   fixture.sh hide | unhide | dialog | close <title> | text | clear-text | pid | quit
# The fixture writes its PID to build/fixture.pid. Every command targets that PID.
# `quit` stops only that PID, never by name. Every command except `pid` takes
# the run lock (the GUI lock), unless the caller holds it already.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_checkout_root || exit 6

fixture_pid() {
  local pid
  pid="$(cat "$FIXTURE_PID_FILE" 2>/dev/null || true)"
  if pid_alive "$pid" && [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$FIXTURE_APP/Contents/MacOS/mttFixture" ]; then
    echo "$pid"
  fi
}

send() {
  local pid
  pid="$(fixture_pid)"
  [ -n "$pid" ] || { echo "fixture is not running" >&2; exit 1; }
  [ -x "$E2E_TOOL" ] || "$ROOT/scripts/build-harness.sh"
  "$E2E_TOOL" fixture "$@" --pid "$pid" >/dev/null
}

# The fixture writes its text only to this path (set at launch, never by a command).
# It sits in the shared temp folder, so "start" and "text" agree even when TMPDIR differs between two commands.
text_file() {
  echo "${SHARED_TMPDIR%/}/mttFixture-text-$(printf %s "$ROOT" | cksum | cut -d' ' -f1).txt"
}

start() {
  local titles="${1:-Alpha,Beta,Gamma}"
  if [ -n "$(echo "$titles" | tr ',' '\n' | sort | uniq -d)" ]; then
    echo "window titles must be unique: $titles" >&2
    exit 2
  fi
  [ -d "$FIXTURE_APP" ] || "$ROOT/scripts/build-harness.sh"
  if [ -n "$(fixture_pid)" ]; then
    echo "fixture already running (pid $(fixture_pid))" >&2
    exit 1
  fi
  mkdir -p "$ROOT/build"
  rm -f "$FIXTURE_PID_FILE"
  open -n "$FIXTURE_APP" --args --windows "$titles" --pid-file "$FIXTURE_PID_FILE" \
    --text-file "$(text_file)"
  for _ in $(seq 1 80); do
    [ -n "$(fixture_pid)" ] && return 0
    sleep 0.1
  done
  echo "fixture did not start" >&2
  exit 1
}

text() {
  local out
  out="$(text_file)"
  rm -f "$out"
  send report-text
  for _ in $(seq 1 30); do
    if [ -f "$out" ]; then
      cat "$out"
      return 0
    fi
    sleep 0.1
  done
  echo "fixture did not report its text" >&2
  exit 1
}

cmd="${1:-}"
if [ "$cmd" != "pid" ]; then
  trap release_run_lock EXIT
  acquire_run_lock
fi
case "$cmd" in
  start) start "${2:-}" ;;
  minimize | unminimize | close | orderout | orderin | open | busy)
    [ -n "${2:-}" ] || { echo "usage: fixture.sh $cmd <title>" >&2; exit 2; }
    send "$cmd" "$2" ;;
  hide | unhide | clear-text | dialog | float | unfloat) send "$cmd" ;;
  text) text ;;
  pid) fixture_pid ;;
  quit)
    pid="$(fixture_pid)"
    [ -n "$pid" ] || exit 0
    send quit
    for _ in $(seq 1 30); do pid_alive "$pid" || break; sleep 0.1; done
    pid_alive "$pid" && terminate_pid "$pid" || true
    rm -f "$FIXTURE_PID_FILE" ;;
  *) echo "usage: fixture.sh start [titles] | minimize|unminimize|close|orderout|orderin|open <title> | busy on|off | hide | unhide | dialog | float | unfloat | text | clear-text | pid | quit" >&2; exit 2 ;;
esac
