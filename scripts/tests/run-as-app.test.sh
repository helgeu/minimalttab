#!/usr/bin/env bash
# run_as_app after a timeout: it waits for the app PID file, then stops the app by that PID.
# An app that is still silent after the grace is stopped later by stop_app_runs.
# Stub `open` and `ps`; stub processes only. No GUI.
# Run: scripts/tests/run-as-app.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMPDIR="$(mktemp -d)"
export TMPDIR
STUBS="$TMPDIR/stubs"
mkdir -p "$STUBS"
LAUNCHED="$TMPDIR/launched.pid"
export LAUNCHED
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"
trap 'pid_alive "$(cat "$LAUNCHED" 2>/dev/null || true)" && terminate_pid "$(cat "$LAUNCHED")" || true; rm -rf "$TMPDIR"' EXIT

FAKE_APP="$TMPDIR/Fake.app"
export FAKE_BINARY="$FAKE_APP/Contents/MacOS/Fake"

# `open -W`: the fake app starts after FAKE_OPEN_DELAY seconds and writes its PID file.
cat >"$STUBS/open" <<'S'
#!/usr/bin/env bash
while [ $# -gt 0 ]; do
  case "$1" in --app-pid-file) pidfile="$2"; shift ;; esac
  shift
done
# LaunchServices starts the app; it does not depend on the open process.
( sleep "${FAKE_OPEN_DELAY:-0}"; sleep 300 >/dev/null 2>&1 & echo $! >"$pidfile"; echo $! >"$LAUNCHED" ) >/dev/null 2>&1 &
wait
S
cat >"$STUBS/ps" <<'S'
#!/usr/bin/env bash
echo "$FAKE_BINARY"
S
chmod +x "$STUBS/open" "$STUBS/ps"
PATH="$STUBS:$PATH"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
count_entries() { find "$1" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' '; }
alive() { if pid_alive "$(cat "$LAUNCHED" 2>/dev/null || true)"; then echo yes; else echo no; fi; }

# 1. The app starts after the timeout but inside the grace: it is stopped.
rm -f "$LAUNCHED"
rc=0
FAKE_OPEN_DELAY=2 MTT_APP_TIMEOUT=1 MTT_PID_GRACE=8 run_as_app "$FAKE_APP" x 2>"$TMPDIR/err" || rc=$?
check "$rc" "124" "late start inside the grace: returns 124"
sleep 2
check "$(alive)" "no" "late start inside the grace: the app is stopped"
check "$(count_entries "$APP_RUNS_DIR")" "0" "late start inside the grace: run folder removed"

# 2. The app is still silent after the grace: the run folder stays until a later stop_app_runs call
# in the same process (the e2e cleanup then deletes it: a residual gap, see lib.sh).
rm -f "$LAUNCHED"
rc=0
FAKE_OPEN_DELAY=6 MTT_APP_TIMEOUT=1 MTT_PID_GRACE=1 run_as_app "$FAKE_APP" x 2>"$TMPDIR/err" || rc=$?
check "$rc" "124" "silent after the grace: returns 124"
check "$(grep -c "wrote no pid file" "$TMPDIR/err" || true)" "1" "silent after the grace: names the missing pid file"
check "$(count_entries "$APP_RUNS_DIR")" "1" "silent after the grace: run folder kept"
run_dir="$(find "$APP_RUNS_DIR" -mindepth 1 -maxdepth 1 -type d)/"
sleep 300 &
late=$!
echo "$late" >"$LAUNCHED"
echo "$late" >"${run_dir}pid"
stop_app_runs
check "$(alive)" "no" "stop_app_runs stops the app that started late"
check "$(count_entries "$APP_RUNS_DIR")" "0" "stop_app_runs removes the run folders"
[ "$fails" -eq 0 ]
