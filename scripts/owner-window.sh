#!/usr/bin/env bash
# Owner test window: hold the run lock while the owner tests by hand, so no
# e2e, fixture or run script takes the GUI. Waiters print the end time.
# Usage: owner-window.sh --minutes N [--start <worktree>]   (N is 1..60)
#        owner-window.sh --end    (stop the holder by its recorded PID)
# Detached start (from an agent):
#   nohup scripts/owner-window.sh --minutes 10 >"$TMPDIR/owner-window.log" 2>&1 &
# MTT_WINDOW_UNIT sets the seconds in one minute (tests use 1).
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

MAX_MINUTES=60
usage() { echo "usage: owner-window.sh --minutes N [--start <worktree>] | --end" >&2; exit 2; }

end_window() {
  local owner pid
  owner="$(lock_owner)"
  pid="${owner%% *}"
  if [ "${owner#* }" != "owner-window.sh" ] || ! pid_alive "$pid" \
    || [[ "$(ps -p "$pid" -o command= 2>/dev/null)" != *owner-window.sh* ]]; then
    echo "no owner test window is active"
    return 0
  fi
  terminate_pid "$pid"
  echo "owner test window ended (pid $pid)"
}

minutes=""
start_wt=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --end) end_window; exit $? ;;
    --minutes) minutes="${2:-}"; shift 2 || usage ;;
    --start) start_wt="${2:-}"; shift 2 || usage ;;
    *) usage ;;
  esac
done
[[ "$minutes" =~ ^[0-9]+$ ]] && [ "$minutes" -ge 1 ] || usage
if [ "$minutes" -gt "$MAX_MINUTES" ]; then
  echo "owner-window: capping $minutes minutes at $MAX_MINUTES" >&2
  minutes="$MAX_MINUTES"
fi
if [ -n "$start_wt" ] && [ ! -x "$start_wt/scripts/run.sh" ]; then
  echo "owner-window: $start_wt has no scripts/run.sh" >&2
  exit 2
fi

started=0
cleanup() {
  trap - EXIT INT TERM
  if [ "$started" = 1 ]; then
    MTT_RUN_LOCK_HELD=1 "$start_wt/scripts/stop.sh" || echo "owner-window: stop failed" >&2
  fi
  release_run_lock
  echo "owner test window ended"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

acquire_run_lock "${MTT_LOCK_WAIT:-1800}"
begin="$(date +%s)"
end=$((begin + minutes * ${MTT_WINDOW_UNIT:-60}))
echo "$end" >"$RUN_LOCK_DIR/window-end"
echo "owner test window: pid $$, from $(format_hhmm "$begin") until $(format_hhmm "$end") ($minutes min)"
echo "end early: scripts/owner-window.sh --end"
if [ -n "$start_wt" ]; then
  started=1
  MTT_RUN_LOCK_HELD=1 "$start_wt/scripts/run.sh"
fi
echo "no other script takes the GUI until the window ends"
while [ "$(date +%s)" -lt "$end" ]; do
  sleep 1
done
