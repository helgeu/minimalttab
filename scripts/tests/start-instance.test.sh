#!/usr/bin/env bash
# start_instance waits MTT_START_WAIT seconds and explains a timeout. stop_own_instance
# stops an instance of this worktree's binary that has no record (a late start).
# Stub `open`, `pgrep` and `ps`; stub processes only. No GUI.
# Run: scripts/tests/start-instance.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMPDIR="$(mktemp -d)"
export TMPDIR
STUBS="$TMPDIR/stubs"
mkdir -p "$STUBS"
APPS="$TMPDIR/apps.pid"
OTHERS="$TMPDIR/others.pid"
OTHER_BINARY="/x/.worktrees/other/build/Build/Products/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev"
export APPS OTHERS OTHER_BINARY
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"
INSTANCE_FILE="$TMPDIR/instance.pid"
trap 'for p in $(cat "$APPS" "$OTHERS" 2>/dev/null || true); do pid_alive "$p" && terminate_pid "$p" || true; done; rm -rf "$TMPDIR"' EXIT

# `open`: the app starts FAKE_DELAY seconds later (one stub process per launch, listed in $APPS).
cat >"$STUBS/open" <<'S'
#!/usr/bin/env bash
( sleep "${FAKE_DELAY:-0}"; sleep 300 >/dev/null 2>&1 & echo $! >>"$APPS" ) >/dev/null 2>&1 &
S
cat >"$STUBS/pgrep" <<'S'
#!/usr/bin/env bash
for p in $(cat "$APPS" "$OTHERS" 2>/dev/null || true); do
  /bin/ps -p "$p" >/dev/null 2>&1 && echo "$p"
done
exit 0
S
# ps: a PID in $OTHERS runs the Debug binary of another worktree; every other PID runs ours.
cat >"$STUBS/ps" <<'S'
#!/usr/bin/env bash
if grep -qx "$2" "$OTHERS" 2>/dev/null; then echo "$OTHER_BINARY"; else echo "$APP_BINARY"; fi
S
chmod +x "$STUBS/open" "$STUBS/pgrep" "$STUBS/ps"
PATH="$STUBS:$PATH"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
has() {
  case "$1" in *"$2"*) echo "ok: $3" ;; *) echo "FAIL: $3: '$2' not in '$1'" >&2; fails=$((fails + 1)) ;; esac
}
alive_count() {
  local n=0 p
  for p in $(cat "$APPS" 2>/dev/null || true); do pid_alive "$p" && n=$((n + 1)); done
  echo "$n"
}

# 1. A slow start inside the wait: recorded, with the lease.
FAKE_DELAY=1 MTT_START_WAIT=10 start_instance >"$TMPDIR/out"
check "$(cat "$INSTANCE_FILE")" "$(sed -n 1p "$APPS")" "slow start: pid recorded"
check "$(cut -d' ' -f1 "$INSTANCE_LEASE")" "$(sed -n 1p "$APPS")" "slow start: lease written"
stop_own_instance
check "$(alive_count)" "0" "stop_own_instance stops the recorded instance"
: >"$APPS"

# 2. A start after the wait: a clear message, no record; stop_own_instance still stops the app.
rc=0
FAKE_DELAY=3 MTT_START_WAIT=1 start_instance >"$TMPDIR/out" 2>"$TMPDIR/err" || rc=$?
check "$rc" "1" "timeout: start_instance fails"
has "$(cat "$TMPDIR/err")" "did not start within 1s (MTT_START_WAIT)" "timeout: names the wait"
has "$(cat "$TMPDIR/err")" "binary:" "timeout: prints the facts"
has "$(cat "$TMPDIR/err")" "Local.xcconfig:" "timeout: prints the config fact"
check "$([ -e "$INSTANCE_FILE" ] && echo yes || echo no)" "no" "timeout: no record"
for _ in $(seq 1 50); do
  [ -s "$APPS" ] && break
  sleep 0.1
done
check "$(alive_count)" "1" "the late app runs without a record"
stop_own_instance 2>"$TMPDIR/err"
check "$(alive_count)" "0" "stop_own_instance stops the late app by its binary path"
has "$(cat "$TMPDIR/err")" "late-started instance" "stop_own_instance names the late app"
: >"$APPS"

# 3. Two late apps: both are stopped.
sleep 300 &
echo $! >>"$APPS"
sleep 300 &
echo $! >>"$APPS"
check "$(alive_count)" "2" "two unrecorded apps run"
stop_own_instance 2>/dev/null
check "$(alive_count)" "0" "both late apps stopped"

# 4. A Debug instance of another worktree is left alone; only our binary path is stopped.
sleep 300 &
other=$!
echo "$other" >"$OTHERS"
sleep 300 &
ours=$!
echo "$ours" >"$APPS"
stop_own_instance 2>/dev/null
check "$(pid_alive "$ours" && echo alive || echo stopped)" "stopped" "stop_own_instance stops our binary"
check "$(pid_alive "$other" && echo alive || echo stopped)" "alive" "stop_own_instance leaves another worktree's instance alone"
rc=0
out="$(start_instance 2>&1)" || rc=$?
check "$rc" "1" "start_instance refuses next to another worktree's instance"
has "$out" "not started by this worktree" "start_instance names the foreign instance"
check "$(pid_alive "$other" && echo alive || echo stopped)" "alive" "start_instance leaves another worktree's instance alone"
terminate_pid "$other"
: >"$OTHERS"
: >"$APPS"

# 5. Nothing runs: stop_own_instance is a quiet success.
check "$(stop_own_instance 2>&1; echo "rc=$?")" "rc=0" "nothing to stop: quiet success"
[ "$fails" -eq 0 ]
