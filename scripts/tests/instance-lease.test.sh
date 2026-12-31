#!/usr/bin/env bash
# The instance lease: e2e waits while another worktree's app runs, names the
# holder, and gives up after a bounded wait. Stub processes only.
# Run: scripts/tests/instance-lease.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMPDIR="$(mktemp -d)"
export TMPDIR
STUBS="$TMPDIR/stubs"
mkdir -p "$STUBS"
sleep 300 &
FOREIGN=$!
trap 'terminate_pid "$FOREIGN" || true; rm -rf "$TMPDIR"' EXIT
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"

cat >"$STUBS/pgrep" <<S
#!/usr/bin/env bash
[ -f "$TMPDIR/running" ] && echo $FOREIGN || true
S
cat >"$STUBS/ps" <<'S'
#!/usr/bin/env bash
echo "/x/build/Build/Products/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev"
S
chmod +x "$STUBS/pgrep" "$STUBS/ps"
PATH="$STUBS:$PATH"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
exists() { if [ -e "$1" ]; then echo yes; else echo no; fi; }
has() {
  case "$1" in *"$2"*) echo "ok: $3" ;; *) echo "FAIL: $3: '$2' not in '$1'" >&2; fails=$((fails + 1)) ;; esac
}

# 1. No foreign instance: the lock is taken at once.
unset MTT_RUN_LOCK_HELD
acquire_run_lock_when_free 2
check "$(lock_owner | cut -d' ' -f1)" "$$" "free: lock taken"
release_run_lock
unset MTT_RUN_LOCK_HELD

# 2. A foreign instance with a lease: bounded wait, names the worktree, lock free meanwhile.
touch "$TMPDIR/running"
echo "$FOREIGN /other/worktree" >"$INSTANCE_LEASE"
rc=0
out="$(acquire_run_lock_when_free 2 2>&1)" || rc=$?
check "$rc" "1" "foreign: gives up after the wait"
has "$out" "/other/worktree" "foreign: names the holder worktree"
check "$(exists "$RUN_LOCK_DIR")" "no" "foreign: lock not held while waiting"

# 3. The instance stops while we wait: we get the lock.
( sleep 1; rm -f "$TMPDIR/running" ) &
rc=0
unset MTT_RUN_LOCK_HELD
acquire_run_lock_when_free 10 2>/dev/null || rc=$?
check "$rc" "0" "wait ends when the instance stops"
release_run_lock
unset MTT_RUN_LOCK_HELD

# 4. A lease of a dead PID is stale: removed, holder unknown.
sleep 0 & dead=$!
wait "$dead"
echo "$dead /gone" >"$INSTANCE_LEASE"
check "$(instance_lease_holder 999999)" "unknown worktree" "stale lease: unknown holder"
check "$(exists "$INSTANCE_LEASE")" "no" "stale lease removed"

# 5. release_instance_lease removes only the lease of that PID.
echo "$FOREIGN /w" >"$INSTANCE_LEASE"
release_instance_lease 1
check "$(exists "$INSTANCE_LEASE")" "yes" "other pid keeps lease"
release_instance_lease "$FOREIGN"
check "$(exists "$INSTANCE_LEASE")" "no" "own pid releases lease"
[ "$fails" -eq 0 ]
