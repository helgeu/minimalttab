#!/usr/bin/env bash
# Tests for owner-window.sh and the waiter message. Uses a private TMPDIR and a
# stub worktree; starts no app.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
SRC="$PWD"

pass=0
failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }

tmp="$(mktemp -d)"
export TMPDIR="$tmp/"
# shellcheck source=scripts/lib.sh
source "$SRC/scripts/lib.sh"
LOCK="$tmp/minimalttab-run.lock"
pids=()
cleanup() {
  for p in ${pids[@]+"${pids[@]}"}; do terminate_pid "$p" 2>/dev/null || true; done
  rm -rf "$tmp"
}
trap cleanup EXIT
export MTT_WINDOW_UNIT=1 MTT_LOCK_MARGIN=0

# Stub worktree: run.sh and stop.sh only write markers.
wt="$tmp/wt"
mkdir -p "$wt/scripts"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho "$MTT_RUN_LOCK_HELD" >"%s/started"\n' "$tmp" >"$wt/scripts/run.sh"
printf '#!/bin/sh\necho stopped >"%s/stopped"\n' "$tmp" >"$wt/scripts/stop.sh"
chmod +x "$wt/scripts/run.sh" "$wt/scripts/stop.sh"

wait_for() { for _ in $(seq 1 50); do [ -e "$1" ] && return 0; sleep 0.1; done; return 1; }
wait_line() { for _ in $(seq 1 50); do grep -q "$2" "$1" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
gone() { for _ in $(seq 1 80); do [ ! -e "$1" ] && return 0; sleep 0.1; done; return 1; }

# 1. Take the lock, release on timeout (1 minute = 1 s).
"$SRC/scripts/owner-window.sh" --minutes 2 >"$tmp/out1" 2>&1 &
p1=$!
pids+=("$p1")
if wait_for "$LOCK/window-end"; then ok "lock held with window-end"; else bad "lock held with window-end"; fi
wait_line "$tmp/out1" "no other script takes the GUI" || true
if [ "$(cut -d' ' -f1 "$LOCK/owner")" = "$p1" ]; then ok "owner pid recorded"; else bad "owner pid recorded"; fi
if [ "$(cut -d' ' -f2 "$LOCK/owner")" = "owner-window.sh" ]; then ok "owner script recorded"; else bad "owner script recorded"; fi
if grep -q "until [0-9][0-9]:[0-9][0-9]" "$tmp/out1"; then ok "status prints end time"; else bad "status prints end time"; fi

# 2. Waiter message and wait for the end.
end="$(cat "$LOCK/window-end")"
expect="$(format_hhmm "$end")"
set +e
MTT_LOCK_WAIT=1 bash -c 'source scripts/lib.sh; acquire_run_lock 1; echo got; release_run_lock' >"$tmp/out2" 2>&1
set -e
if grep -q "owner test window active until $expect" "$tmp/out2"; then ok "waiter prints window message"; else bad "waiter prints window message"; fi
if grep -q got "$tmp/out2"; then ok "waiter waits past 1 s and gets the lock after the window"; else bad "waiter waits past 1 s and gets the lock after the window"; fi
if gone "$LOCK"; then ok "lock released after timeout"; else bad "lock released after timeout"; fi
wait "$p1" || true

# 3. Release on SIGTERM (the INT trap uses the same cleanup); --start runs run.sh under the held lock and stop.sh at the end.
"$SRC/scripts/owner-window.sh" --minutes 30 --start "$wt" >"$tmp/out3" 2>&1 &
p3=$!
pids+=("$p3")
if wait_for "$tmp/started"; then ok "--start runs run.sh"; else bad "--start runs run.sh"; fi
if [ "$(cat "$tmp/started")" = 1 ]; then ok "run.sh sees the held lock"; else bad "run.sh sees the held lock"; fi
terminate_pid "$p3" || true
wait "$p3" || true
if gone "$LOCK"; then ok "lock released on SIGTERM"; else bad "lock released on SIGTERM"; fi
if [ -e "$tmp/stopped" ]; then ok "stop.sh runs at the end"; else bad "stop.sh runs at the end"; fi

# 4. --end stops the holder.
"$SRC/scripts/owner-window.sh" --minutes 30 >"$tmp/out4" 2>&1 &
p4=$!
pids+=("$p4")
wait_line "$tmp/out4" "no other script takes the GUI" || true
"$SRC/scripts/owner-window.sh" --end >"$tmp/out5" 2>&1
wait "$p4" || true
if gone "$LOCK"; then ok "--end releases the lock"; else bad "--end releases the lock"; fi
if "$SRC/scripts/owner-window.sh" --end 2>&1 | grep -q "no owner test window"; then ok "--end with no window"; else bad "--end with no window"; fi

# 4b. format_hhmm falls back to GNU date -d when date -r fails (stub date).
mkdir "$tmp/bin"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$1" = "-r" ] && exit 1\n[ "$1" = "-d" ] && [ "$2" = "@3600" ] && { echo 01:00; exit 0; }\nexit 1\n' >"$tmp/bin/date"
chmod +x "$tmp/bin/date"
if [ "$(PATH="$tmp/bin:$PATH" format_hhmm 3600)" = "01:00" ]; then ok "format_hhmm GNU fallback"; else bad "format_hhmm GNU fallback"; fi

# 5. Cap and bad arguments.
if "$SRC/scripts/owner-window.sh" --minutes 0 >/dev/null 2>&1; then bad "0 minutes rejected"; else ok "0 minutes rejected"; fi

# 6. A waiter gives up after the window end plus margin when the holder lingers.
mkdir "$LOCK"
sleep 30 &
sp=$!
pids+=("$sp")
echo "$sp owner-window.sh" >"$LOCK/owner"
echo "$(($(date +%s) + 1))" >"$LOCK/window-end"
if bash -c 'source scripts/lib.sh; acquire_run_lock 1' >"$tmp/out6" 2>&1; then bad "waiter gives up after window end"; else ok "waiter gives up after window end"; fi
if grep -q "giving up" "$tmp/out6"; then ok "give-up message"; else bad "give-up message"; fi

echo "owner-window: $pass passed, $failed failed"
[ "$failed" -eq 0 ]
