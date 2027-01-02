#!/usr/bin/env bash
# Shared helpers. Source this file from the other scripts.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
export APP="$ROOT/build/Build/Products/Debug/MinimAltTab Dev.app"

# The guard plugin gives each agent shell its own TMPDIR,
# <shared>/opencode-agents/<session>/. Things that all agents must share (the
# run lock, the instance lease, the copy check) use <shared>, the system
# temp folder. Any other TMPDIR (owner shell, CI, tests) is its own shared folder.
SHARED_TMPDIR="${TMPDIR:?TMPDIR must be set}"
case "$SHARED_TMPDIR" in
  */opencode-agents/*) SHARED_TMPDIR="${SHARED_TMPDIR%%/opencode-agents/*}/" ;;
esac

# Prints why <root> is not a supported checkout; prints nothing when it is.
# Supported: a git checkout whose top folder is <root> and that is either the
# main checkout (.git is a folder) or a worktree of scripts/worktree.sh (.git is
# a file and <root> sits in <main>/.worktrees). A folder inside the scratch
# folder (the shared temp folder by default) is a copy and is refused, even with a .git folder.
# Usage: checkout_root_problem <root> [scratch]
checkout_root_problem() {
  local root top common main scratch
  root="$(cd "$1" && pwd -P)"
  scratch="${2:-$SHARED_TMPDIR}"
  if [ -n "$scratch" ]; then scratch="$(cd "$scratch" 2>/dev/null && pwd -P || true)"; fi
  if [ -n "$scratch" ] && [ "$scratch" != / ]; then
    case "$root/" in
      "$scratch"/*) echo "it is inside the scratch folder $scratch (a copy)"; return 0 ;;
    esac
  fi
  top="$(git -C "$root" rev-parse --show-toplevel 2>/dev/null || true)"
  [ -n "$top" ] && top="$(cd "$top" && pwd -P)"
  if [ "$top" != "$root" ]; then
    echo "it is not the top folder of a git checkout (a copy without .git?)"
    return 0
  fi
  if [ -f "$root/.git" ]; then
    common="$(git -C "$root" rev-parse --path-format=absolute --git-common-dir 2>/dev/null || true)"
    main="$(cd "$common/.." 2>/dev/null && pwd -P || true)"
    if [ -z "$main" ] || [ "$(dirname "$root")" != "$main/.worktrees" ]; then
      echo "it is a worktree outside the .worktrees folder of the main checkout"
    fi
  fi
  return 0
}

# Stops the script when ROOT is a copy. A copy has no owner folder, so no script
# could find and stop the processes that it starts.
require_checkout_root() {
  local why
  why="$(checkout_root_problem "$ROOT")"
  [ -z "$why" ] && return 0
  echo "refused: $ROOT: $why." >&2
  echo "Run from the main checkout or from a worktree made by scripts/worktree.sh." >&2
  return 1
}

export CURRENT_STEP="startup"
step() { CURRENT_STEP="$*"; echo "==> $*"; }

destination() {
  echo "platform=macOS,arch=$(uname -m)"
}

# Builds quietly. When MTT_XCB_RAW_LOG names a file, the raw xcodebuild output
# (stdout and stderr) is appended to it before xcbeautify rewrites the lines, so
# scripts/warning-gate.sh can read the original warning lines. check.sh sets it.
xcb() {
  local raw="${MTT_XCB_RAW_LOG:-/dev/null}"
  if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@" 2>&1 | tee -a "$raw" | xcbeautify
  else
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@" 2>&1 | tee -a "$raw"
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
export E2E_APP="$PRODUCTS/mtte2e.app"
export E2E_TOOL="$E2E_APP/Contents/MacOS/mtte2e"

# ---- Run lock and instance record -------------------------------------------
# One lock for everything that starts or stops MinimAltTab, drives the fixture
# or runs e2e. It is also the GUI lock: the screen, keyboard and event tap are
# shared, so only one GUI agent runs at a time. It lives
# outside the worktrees, so all worktrees share it. Nobody stops a process that
# it did not start: the instance PID is recorded per worktree and checked.

RUN_LOCK_DIR="$SHARED_TMPDIR/minimalttab-run.lock"
export INSTANCE_FILE="$ROOT/build/instance.pid"
export APP_BINARY="$APP/Contents/MacOS/MinimAltTab Dev"
export FIXTURE_PID_FILE="$ROOT/build/fixture.pid"
# Instance lease: "<pid> <worktree>" of the app that a script started. It sits
# next to the run lock, so all worktrees see it. start_instance writes it;
# stop_own_instance removes it; a lease of a dead PID is stale.
INSTANCE_LEASE="$SHARED_TMPDIR/minimalttab-instance.lease"

pid_alive() {
  [ -n "${1:-}" ] && kill -0 "$1" 2>/dev/null
}

lock_owner() {
  cat "$RUN_LOCK_DIR/owner" 2>/dev/null || true
}

# Usage: format_hhmm <epoch>. BSD date (macOS) takes -r; GNU date (CI) takes -d @.
format_hhmm() {
  date -r "$1" +%H:%M 2>/dev/null || date -d "@$1" +%H:%M
}

# Prints the end time (epoch seconds) of an owner test window when the lock
# owner "<pid> <script>" ($1) is owner-window.sh; prints nothing otherwise.
window_end_epoch() {
  [ "${1#* }" = "owner-window.sh" ] || return 0
  cat "$RUN_LOCK_DIR/window-end" 2>/dev/null || true
}

# Usage: acquire_run_lock [wait-seconds]. The caller must set `trap release_run_lock EXIT`.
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
      window_end="$(window_end_epoch "$owner")"
      if [ -n "$window_end" ]; then
        echo "run lock: owner test window active until $(format_hhmm "$window_end"); waiting for it to end" >&2
      else
        echo "run lock: held by '$owner'; waiting up to ${wait_s}s" >&2
      fi
      announced=1
    fi
    window_end="$(window_end_epoch "$owner")"
    if [ -n "$window_end" ]; then
      # An owner test window ends at a known time: wait for it, plus a margin.
      if [ "$(date +%s)" -ge $((window_end + ${MTT_LOCK_MARGIN:-30})) ]; then
        echo "run lock: owner test window ended at $(format_hhmm "$window_end") but '$owner' still holds the lock; giving up" >&2
        return 1
      fi
    elif [ "$waited" -ge "$wait_s" ]; then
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

# True when the executable path belongs to a Debug build (any worktree). The
# Debug build is named `MinimAltTab Dev`; the installed release is `MinimAltTab`.
is_debug_binary() {
  case "${1:-}" in
    *"/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev") return 0 ;;
    *) return 1 ;;
  esac
}

# PIDs of running MinimAltTab processes: Debug builds only (read only; never
# used to kill). The installed release is not listed; see release_instances.
running_instances() {
  local pid
  for pid in $(pgrep -x "MinimAltTab Dev" 2>/dev/null || true); do
    is_debug_binary "$(ps -p "$pid" -o comm= 2>/dev/null)" && echo "$pid"
  done
  return 0
}

# PIDs of running MinimAltTab processes that are not Debug builds (the owner's
# release). e2e leaves them alone. Their event tap sees Option+Tab too.
release_instances() {
  local pid
  for pid in $(pgrep -x MinimAltTab 2>/dev/null || true); do
    is_debug_binary "$(ps -p "$pid" -o comm= 2>/dev/null)" || echo "$pid"
  done
  return 0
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

# Stop the instances of this worktree: the recorded one, and any running
# instance of our exact binary path. An app that started after start_instance
# gave up has no record, but its binary path is ours.
stop_own_instance() {
  local pid late
  pid="$(recorded_instance)"
  rm -f "$INSTANCE_FILE"
  if [ -n "$pid" ]; then
    terminate_pid "$pid"
    release_instance_lease "$pid"
  fi
  for late in $(own_binary_instances); do
    echo "stopping a late-started instance of this worktree (pid $late)" >&2
    terminate_pid "$late"
    release_instance_lease "$late"
  done
}

release_instance_lease() {
  [ "$(cut -d' ' -f1 "$INSTANCE_LEASE" 2>/dev/null || true)" = "${1:-}" ] && rm -f "$INSTANCE_LEASE"
  return 0
}

# Prints the worktree that holds the lease for <pid>, or "unknown worktree".
# A lease of a dead PID is removed (liveness check only; nothing is stopped).
instance_lease_holder() {
  local lease_pid lease_wt
  read -r lease_pid lease_wt <"$INSTANCE_LEASE" 2>/dev/null || true
  if [ -n "$lease_pid" ] && ! pid_alive "$lease_pid"; then
    rm -f "$INSTANCE_LEASE"
    lease_pid=""
  fi
  if [ "$lease_pid" = "${1:-}" ] && [ -n "$lease_wt" ]; then
    echo "$lease_wt"
  else
    echo "unknown worktree"
  fi
}

# PIDs of running Debug instances that this worktree did not start.
foreign_instances() {
  local own pid
  own="$(recorded_instance)"
  for pid in $(running_instances); do
    [ "$pid" = "$own" ] || echo "$pid"
  done
  return 0
}

# Usage: acquire_run_lock_when_free [wait-seconds]. Takes the run lock once no
# foreign instance runs. While one runs, it holds no lock (the holder needs the
# lock to stop its app), names the holder, and polls. Fails after the wait.
acquire_run_lock_when_free() {
  local wait_s="${1:-${MTT_LOCK_WAIT:-60}}" waited=0 announced=0 pid
  [ "${MTT_RUN_LOCK_HELD:-}" = "1" ] && return 0
  while :; do
    acquire_run_lock || return 1
    pid="$(foreign_instances | head -n 1)"
    [ -n "$pid" ] || return 0
    release_run_lock
    unset MTT_RUN_LOCK_HELD
    if [ "$announced" = 0 ]; then
      echo "instance lease: MinimAltTab pid $pid runs from $(instance_lease_holder "$pid"); waiting up to ${wait_s}s for it to stop" >&2
      announced=1
    fi
    if [ "$waited" -ge "$wait_s" ]; then
      echo "instance lease: pid $pid from $(instance_lease_holder "$pid") still runs after ${wait_s}s; giving up" >&2
      return 1
    fi
    sleep 1
    waited=$((waited + 1))
  done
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

# PIDs of running MinimAltTab processes whose executable is exactly our built binary.
own_binary_instances() {
  local pid
  for pid in $(running_instances); do
    [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$APP_BINARY" ] && echo "$pid"
  done
  return 0
}

# PID of the first of them (or nothing).
own_binary_instance() {
  own_binary_instances | sed -n 1p
}

# Prints the facts that explain a start timeout. It prints no signing identity.
explain_start_timeout() {
  local binary=missing signed=unknown config=missing
  [ -x "$APP_BINARY" ] && binary=present
  [ -f "$ROOT/Local.xcconfig" ] && config=present
  if [ "$binary" = present ] && command -v codesign >/dev/null 2>&1; then
    if codesign --verify --deep "$APP" >/dev/null 2>&1; then signed=valid; else signed=invalid; fi
  fi
  echo "MinimAltTab (our binary) did not start within ${1}s (MTT_START_WAIT)" >&2
  echo "  binary: $binary; code signature: $signed; Local.xcconfig: $config" >&2
  echo "  The app may still start. scripts/stop.sh and the e2e cleanup stop it by the path of this binary." >&2
}

# Start the Debug app with `open` and record its PID. Needs the run lock.
# `open` keeps LaunchServices permission behaviour, so we cannot get the PID
# directly. We accept only a PID that runs our own binary path. It waits
# MTT_START_WAIT seconds (default 30). After a timeout the app can still start
# later; stop_own_instance finds it by the binary path.
# A caller sets START_INSTANCE_ARGS (an array) to pass launch arguments to the app.
START_INSTANCE_ARGS=()
start_instance() {
  local pid="" wait_s="${MTT_START_WAIT:-30}"
  stop_own_instance
  require_no_foreign_instance || return 1
  if [ "${#START_INSTANCE_ARGS[@]}" -gt 0 ]; then open "$APP" --args "${START_INSTANCE_ARGS[@]}"; else open "$APP"; fi
  for _ in $(seq 1 $((wait_s * 10))); do
    pid="$(own_binary_instance)"
    [ -n "$pid" ] && break
    sleep 0.1
  done
  [ -n "$pid" ] || { explain_start_timeout "$wait_s"; return 1; }
  echo "$pid" >"$INSTANCE_FILE"
  echo "$pid $ROOT" >"$INSTANCE_LEASE"
  echo "started MinimAltTab pid $pid"
}

# ---- Apps with their own permission ------------------------------------------
# macOS gives the System & App Protection Override permission to the "responsible"
# app. A process that a terminal starts counts as the terminal, so the terminal
# would need the permission. LaunchServices (`open`) starts an app as its own
# responsible app. So mtte2e.app and "MinimAltTab Dev.app" hold the permission, and
# the terminal holds none. `open` does not pass the exit code of the app, so the
# app writes it to the file of `--result-file`.
# Usage: run_as_app <app> <args...>
# Prints the app output on stdout and stderr and returns its exit code.
# The app records its PID (`--app-pid-file`). After MTT_APP_TIMEOUT seconds
# (default 60) run_as_app waits up to MTT_PID_GRACE seconds (default 10) for
# that file, stops the app by that PID and returns 124. The grace is the
# protection. An app that is still silent after the grace keeps its run
# directory only until the next stop_app_runs call in this process. The e2e
# cleanup calls it at exit and then deletes the directory, so an app that starts
# after that is not stopped (residual gap).
# stop_app_runs stops every app that has a PID file (call it from a trap) and
# deletes the run directories.
# MTT_E2E_DIRECT=1 runs the binary in the calling process (CI runner, where the
# shell holds the permission).
APP_RUNS_DIR="${TMPDIR:?TMPDIR must be set}/mtt-runs.$$"

# Stop the app of one run directory, by its recorded PID, only when the PID
# still runs the expected binary.
stop_app_in() {
  local dir="$1" binary="$2" pid
  pid="$(cat "$dir/pid" 2>/dev/null || true)"
  if pid_alive "$pid" && [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$binary" ]; then
    terminate_pid "$pid" || true
  fi
}

# Waits until the PID file has content. Usage: wait_for_pid_file <file> <seconds>
wait_for_pid_file() {
  local file="$1" ticks=$(($2 * 10))
  while [ ! -s "$file" ] && [ "$ticks" -gt 0 ]; do
    sleep 0.1
    ticks=$((ticks - 1))
  done
  [ -s "$file" ]
}

stop_app_runs() {
  local dir binary
  for dir in "$APP_RUNS_DIR"/*/; do
    [ -f "$dir/binary" ] || continue
    binary="$(cat "$dir/binary")"
    stop_app_in "${dir%/}" "$binary"
  done
  rm -rf "$APP_RUNS_DIR"
}

run_as_app() {
  local app="$1" dir code binary open_pid waited=0 limit
  shift
  binary="$app/Contents/MacOS/$(basename "$app" .app)"
  if [ "${MTT_E2E_DIRECT:-}" = "1" ]; then
    "$binary" "$@" </dev/null
    return
  fi
  limit=$((${MTT_APP_TIMEOUT:-60} * 10))
  mkdir -p "$APP_RUNS_DIR"
  dir="$(mktemp -d "$APP_RUNS_DIR/run.XXXXXX")"
  printf '%s' "$binary" >"$dir/binary"
  : >"$dir/out"
  : >"$dir/err"
  open -n -g -j -W -a "$app" --stdout "$dir/out" --stderr "$dir/err" --args "$@" \
    --result-file "$dir/code" --app-pid-file "$dir/pid" 2>"$dir/open-err" &
  open_pid=$!
  while pid_alive "$open_pid"; do
    if [ "$waited" -ge "$limit" ]; then
      echo "$(basename "$app") did not finish in ${MTT_APP_TIMEOUT:-60} s (MTT_APP_TIMEOUT); stopping it" >&2
      if wait_for_pid_file "$dir/pid" "${MTT_PID_GRACE:-10}"; then
        stop_app_in "$dir" "$binary"
        rm -rf "$dir"
      else
        echo "$(basename "$app") wrote no pid file in ${MTT_PID_GRACE:-10} s (MTT_PID_GRACE); it may still start, and only a later stop_app_runs call in this process stops it" >&2
      fi
      terminate_pid "$open_pid" || true
      return 124
    fi
    sleep 0.1
    waited=$((waited + 1))
  done
  wait "$open_pid" || true
  grep -v '^Unable to block on application' "$dir/open-err" >&2 || true
  cat "$dir/out"
  grep -v '^Unable to block on application' "$dir/err" >&2 || true
  code="$(tr -d '[:space:]' <"$dir/code" 2>/dev/null || true)"
  rm -rf "$dir"
  if ! [[ "$code" =~ ^[0-9]+$ ]]; then
    echo "$(basename "$app") left no valid result file (it did not run to the end)" >&2
    return 125
  fi
  return "$code"
}

run_e2e() {
  run_as_app "$E2E_APP" "$@"
}

# "MinimAltTab Dev.app" in dump mode (Debug build).
run_dump() {
  run_as_app "$APP" --dump-windows "$@"
}

# Window count of one pid in the last `evt=cache.snapshot` line on stdin (its `per_app=pid:n,...`).
# Prints nothing when no line has the pid.
# Usage: telemetry_log ... | snapshot_app_count <pid>
snapshot_app_count() {
  grep 'evt=cache.snapshot' | tail -n 1 | tr ' ' '\n' \
    | sed -n 's/^per_app=//p' | tr ',' '\n' | sed -n "s/^$1://p"
}

# ---- Review header ----------------------------------------------------------
# The exact first line of a review comment. scripts/review.jq parses it; scripts/merge.sh includes that file.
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
