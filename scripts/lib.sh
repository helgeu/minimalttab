#!/usr/bin/env bash
# Shared helpers. Source this file from the other scripts.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
export APP="$ROOT/build/Build/Products/Debug/MinimAltTab.app"

export CURRENT_STEP="startup"
step() { CURRENT_STEP="$*"; echo "==> $*"; }

destination() {
  echo "platform=macOS,arch=$(uname -m)"
}

xcb() {
  if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@" | xcbeautify
  else
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@"
  fi
}

extra_build_args() {
  if [ "${CODE_SIGNING_ALLOWED:-}" = "NO" ]; then
    echo "CODE_SIGNING_ALLOWED=NO"
  fi
  if [ "${MTT_ADHOC_SIGN:-}" = "1" ]; then
    echo "CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM="
  fi
}

PRODUCTS="$ROOT/build/Build/Products/Debug"
export FIXTURE_APP="$PRODUCTS/mttFixture.app"
export FIXTURE_BUNDLE_ID="io.github.helgeu.mttFixture"
export E2E_TOOL="$PRODUCTS/mtte2e"

# ---- Run lock and instance record -------------------------------------------
# One lock for everything that starts or stops MinimAltTab, drives the fixture
# or runs e2e. It is also the GUI lock: the screen, keyboard and event tap are
# shared, so only one GUI agent runs at a time. It lives
# outside the worktrees, so all worktrees share it. Nobody stops a process that
# it did not start: the instance PID is recorded per worktree and checked.

RUN_LOCK_DIR="${TMPDIR:?TMPDIR must be set}/minimalttab-run.lock"
export INSTANCE_FILE="$ROOT/build/instance.pid"
export APP_BINARY="$APP/Contents/MacOS/MinimAltTab"
export FIXTURE_PID_FILE="$ROOT/build/fixture.pid"

pid_alive() {
  [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null
}

lock_owner() {
  cat "$RUN_LOCK_DIR/owner" 2>/dev/null || true
}

# Usage: acquire_run_lock [wait-seconds]. Releases on EXIT through release_run_lock.
acquire_run_lock() {
  local wait_s="${1:-${MTT_LOCK_WAIT:-60}}" waited=0 announced=0 owner owner_pid age
  if [ "${MTT_RUN_LOCK_HELD:-}" = "1" ]; then
    return 0
  fi
  while ! mkdir "$RUN_LOCK_DIR" 2>/dev/null; do
    owner="$(lock_owner)"
    owner_pid="${owner%% *}"
    if [ -n "$owner_pid" ] && ! pid_alive "$owner_pid"; then
      echo "run lock: removing stale lock of dead pid $owner_pid" >&2
      rm -rf "$RUN_LOCK_DIR"
      continue
    fi
    if [ -z "$owner_pid" ]; then
      age=$(($(date +%s) - $(stat -f %m "$RUN_LOCK_DIR" 2>/dev/null || date +%s)))
      if [ "$age" -gt 10 ]; then
        rm -rf "$RUN_LOCK_DIR"
        continue
      fi
    fi
    if [ "$announced" = 0 ]; then
      echo "run lock: held by '$owner'; waiting up to ${wait_s}s" >&2
      announced=1
    fi
    if [ "$waited" -ge "$wait_s" ]; then
      echo "run lock: still held by '$owner' after ${wait_s}s; giving up" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
  echo "$$ $(basename "$0")" >"$RUN_LOCK_DIR/owner"
  export MTT_RUN_LOCK_HELD=1
  LOCK_OWNED=1
}

release_run_lock() {
  if [ "${LOCK_OWNED:-}" = "1" ] && [ "$(lock_owner | cut -d' ' -f1)" = "$$" ]; then
    rm -rf "$RUN_LOCK_DIR"
  fi
  LOCK_OWNED=
}

# PIDs of running MinimAltTab processes (read only; never used to kill).
running_instances() {
  pgrep -x MinimAltTab 2>/dev/null || true
}

recorded_instance() {
  local pid
  pid="$(cat "$INSTANCE_FILE" 2>/dev/null || true)"
  if pid_alive "$pid" && [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$APP_BINARY" ]; then
    echo "$pid"
  fi
}

# The only place that stops a process (scripts/check-guards.sh enforces this).
# Usage: terminate_pid <pid>. Sends SIGTERM to that PID only. Never forces.
terminate_pid() {
  local pid="${1:?pid required}"
  kill "$pid" 2>/dev/null || true
  for _ in $(seq 1 30); do
    pid_alive "$pid" || return 0
    sleep 0.1
  done
  echo "pid $pid did not stop after SIGTERM; not forcing" >&2
  return 1
}

# Stop only the instance that this worktree started and recorded.
stop_own_instance() {
  local pid
  pid="$(recorded_instance)"
  rm -f "$INSTANCE_FILE"
  [ -n "$pid" ] || return 0
  terminate_pid "$pid"
}

# Refuse to start when an instance that we did not start is running.
require_no_foreign_instance() {
  local own pid
  own="$(recorded_instance)"
  for pid in $(running_instances); do
    if [ "$pid" != "$own" ]; then
      echo "MinimAltTab pid $pid runs and was not started by this worktree." >&2
      echo "Not touching it. Ask its owner to quit it." >&2
      return 1
    fi
  done
}

# PID of a running MinimAltTab whose executable is exactly our built binary.
own_binary_instance() {
  local pid
  for pid in $(running_instances); do
    if [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$APP_BINARY" ]; then
      echo "$pid"
      return 0
    fi
  done
}

# Start the Debug app with `open` and record its PID. Needs the run lock.
# `open` keeps LaunchServices permission behaviour, so we cannot get the PID
# directly. We accept only a PID that runs our own binary path.
start_instance() {
  local pid=""
  require_no_foreign_instance
  stop_own_instance
  open "$APP"
  for _ in $(seq 1 50); do
    pid="$(own_binary_instance)"
    [ -n "$pid" ] && break
    sleep 0.1
  done
  [ -n "$pid" ] || { echo "MinimAltTab (our binary) did not start" >&2; return 1; }
  echo "$pid" >"$INSTANCE_FILE"
  echo "started MinimAltTab pid $pid"
}

# ---- Review header ----------------------------------------------------------
# The exact first line of a review comment. scripts/merge.sh parses it.
# Usage: review_header <name> <sha7> <APPROVE|CHANGES_REQUESTED>
review_header() {
  local name="${1:?name required}" sha7="${2:?sha7 required}" verdict="${3:?verdict required}"
  [[ "$name" =~ ^[^[:space:]]+$ ]] || { echo "review name must not contain spaces: '$name'" >&2; return 1; }
  [[ "$sha7" =~ ^[0-9a-f]{7}$ ]] || { echo "sha7 must be 7 lowercase hex characters: '$sha7'" >&2; return 1; }
  case "$verdict" in
    APPROVE) ;;
    CHANGES_REQUESTED) verdict="CHANGES REQUESTED" ;;
    *) echo "verdict must be APPROVE or CHANGES_REQUESTED: '$verdict'" >&2; return 1 ;;
  esac
  printf '## Review: %s @ %s — %s\n' "$name" "$sha7" "$verdict"
}
