#!/usr/bin/env bash
# Run end-to-end scenarios against the real macOS UI. Not part of check.sh or CI.
# Needs a GUI session and the System & App Protection Override permission for
# mtte2e.app and "MinimAltTab Dev.app" (not for the terminal). Takes the run lock. Acts only on processes that it started.
# Usage: e2e.sh [smoke|hotkey|windows|mru|switch|startup|record|telemetry|diagnostics|panel|coverage|offspace|fullscreen-start|orderout|nowindow|about|updates|update|toggle3|multiapp|hiddenapp|panelspeed|screenshot]   (default: smoke)
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_checkout_root || exit 6

cd "$ROOT"

FAILURES=0
SCENARIO_START=""
SCENARIO_RUNNING=0
INTERFERENCE=""
INTERFERENCE_HINT=""
INPUT_BASELINE=""
E2E_LEDGER="$ROOT/build/e2e-posted-keys"

# The run's own processes: fixtures and the MinimAltTab instance, as "pid,pid".
own_pids() {
  local list="" p
  for p in "$(cat "$FIXTURE_PID_FILE" 2>/dev/null || true)" \
    "$(cat "$SECOND_PID_FILE" 2>/dev/null || true)" "$(recorded_instance 2>/dev/null || true)"; do
    [ -n "$p" ] && list="${list:+$list,}$p"
  done
  echo "$list"
}

# shellcheck source=scripts/e2e-verdict.sh
source "$ROOT/scripts/e2e-verdict.sh"

die() {
  if [ -z "$INTERFERENCE" ]; then
    judge_failure
    INTERFERENCE="$VERDICT_REASON"
    INTERFERENCE_HINT="$VERDICT_HINT"
  fi
  [ -z "$INTERFERENCE" ] || inconclusive "$INTERFERENCE; failure was: $*"
  echo "e2e FAIL: $*${INTERFERENCE_HINT:+ ($INTERFERENCE_HINT)}" >&2
  if [ -n "$(release_instances)" ]; then
    echo "note: a non-Debug MinimAltTab runs (pid $(release_instances | tr '\n' ' ')). Its event tap also sees Option+Tab. If this failure is about hotkeys, run again after the owner quits it." >&2
  fi
  exit 1
}

SHOT_KEYS_PID=""
SCENARIO_TMP=""
FEED_SERVER_PID=""

# Stops the background key poster of the screenshot scenario by PID. The helper releases held keys.
stop_shot_keys() {
  local pid="$SHOT_KEYS_PID"
  [ -n "$pid" ] || return 0
  SHOT_KEYS_PID=""
  pid_alive "$pid" && terminate_pid "$pid" || true
}

cleanup() {
  stop_shot_keys
  stop_app_runs >/dev/null 2>&1 || true
  "$ROOT/scripts/fixture.sh" quit >/dev/null 2>&1 || true
  stop_second_fixture
  stop_feed_server
  stop_own_instance >/dev/null 2>&1 || true
  [ -z "$SCENARIO_TMP" ] || rm -rf "$SCENARIO_TMP"
  release_run_lock
}

assert_eq() {
  [ "$1" = "$2" ] || die "$3: expected '$2', got '$1'"
}

# Like assert_eq, but it records the failure and goes on.
soft_eq() {
  if [ "$1" = "$2" ]; then
    echo "  ok: $3"
  else
    echo "  FAIL: $3: expected '$2', got '$1'" >&2
    if [ -z "$INTERFERENCE" ]; then
      judge_failure
      INTERFERENCE="$VERDICT_REASON"
      INTERFERENCE_HINT="$VERDICT_HINT"
    fi
    FAILURES=$((FAILURES + 1))
  fi
}

permission_help() {
  echo "Open System Settings → Privacy & Security → System & App Protection Override." >&2
  echo "Click +, pick the app, choose Override System Protections, confirm, enter your password." >&2
  echo "Do not choose Choose Apps: it blocks key events and window reads." >&2
  echo "Do not give the permission to the terminal." >&2
}

require_permission() {
  if ! run_e2e trusted >/dev/null 2>&1; then
    echo "e2e BLOCKED: mtte2e.app has no System & App Protection Override permission." >&2
    echo "App: $E2E_APP" >&2
    permission_help
    exit 3
  fi
  case "$scenario" in
    smoke | record) return 0 ;;
  esac
  # --allow-ax-failures: with --settle 0 no app has finished a read; only the permission counts.
  if ! run_dump --settle 0 --allow-ax-failures >/dev/null 2>&1; then
    echo "e2e BLOCKED: MinimAltTab Dev.app has no System & App Protection Override permission." >&2
    echo "App: $APP" >&2
    permission_help
    exit 3
  fi
}

fixture_pid() {
  "$ROOT/scripts/fixture.sh" pid
}

fx() {
  "$ROOT/scripts/fixture.sh" "$@"
}

# The dump fails only when the pids that the scenario needs cannot be read: the fixture and
# each `--also-pid`. A hung foreign app is a note. The running MinimAltTab is never required:
# it is a menu bar app (not `.regular`), so the dump never lists it (see GOTCHAS).
# Usage: run_dump_required [--also-pid N]... [dump args]
run_dump_required() {
  local pids=()
  pids+=("$(fixture_pid)")
  while [ "${1:-}" = "--also-pid" ]; do
    pids+=("$2")
    shift 2
  done
  local args=() pid
  for pid in "${pids[@]}"; do args+=(--require-pid "$pid"); done
  run_dump "${args[@]}" "$@"
}

e2e() {
  run_e2e "$@" --ledger "$E2E_LEDGER"
}

# Bring the fixture window to the front. Retries the activation (another app,
# for example the terminal, can take focus back). Fails after 5 tries.
# Usage: ensure_fixture_front <title> <pid>
ensure_fixture_front() {
  local title="$1" pid="$2" attempt
  for attempt in 1 2 3 4 5; do
    e2e activate "$FIXTURE_BUNDLE_ID" "$title" --pid "$pid" >/dev/null || true
    for _ in $(seq 1 20); do
      [ "$(e2e front --field pid 2>/dev/null || true)" = "$pid" ] && return 0
      sleep 0.1
    done
  done
  die "fixture (pid $pid) did not become frontmost after 5 activations (front pid: $(e2e front --field pid 2>/dev/null || echo unknown))"
}

# Start the fixture, bring it to the front, and wait until it is frontmost.
start_fixture_front() {
  local titles="$1" first="${1%%,*}" pid
  fx start "$titles"
  pid="$(fixture_pid)"
  sleep 1
  ensure_fixture_front "$first" "$pid"
}

# The fixture must be the front app, with any window (a full-screen Space has no known title).
ensure_fixture_front_any() {
  for _ in $(seq 1 5); do
    e2e activate "$FIXTURE_BUNDLE_ID" --pid "$1" >/dev/null || true
    for _ in $(seq 1 10); do
      [ "$(e2e front --field pid 2>/dev/null || true)" = "$1" ] && return 0
      sleep 0.4
    done
  done
  die "fixture is not the front app (pid $1)"
}

# Post keys. The helper refuses unless the fixture is frontmost.
send_keys() {
  e2e keys "$@" --expect-front-pid "$(fixture_pid)" >/dev/null
}

# Like send_keys, but it first brings the fixture window back to the front. A
# commit of Option+Tab can focus another window, and the keys check the front app.
send_keys_refocus() {
  local pid title="$1"
  pid="$(fixture_pid)"
  shift
  ensure_fixture_front "$title" "$pid"
  send_keys "$@"
}

dump_field() {
  local title="$1" field="$2"
  local dump="$ROOT/build/dump-field.json"
  run_dump_required >"$dump" || { echo "dump-failed"; echo "  FAIL: dump failed for $title $field (see stderr above)" >&2; return 0; }
  "$E2E_TOOL" dump-window "$title" --pid "$(fixture_pid)" --field "$field" <"$dump" \
    2>/dev/null || echo "missing"
}

# Hotkey effects (evt=hotkey.effect: show/select/commit/hide) of one instance since scenario start.
hotkey_log() {
  /usr/bin/log show --style compact --start "$SCENARIO_START" \
    --predicate "processID == $1 AND category == \"hotkey\"" 2>/dev/null \
    | grep 'evt=hotkey.effect ' \
    | sed -E 's/.*evt=hotkey.effect kind=([a-z]+)( step=(-?[0-9]+))?.*/\1\2/' || true
}

# Wait until the hotkey log has at least <count> lines, then until it stops
# changing (two equal reads 0.5 s apart). `log show` lags behind the events, so
# a single read right at <count> can miss late lines or see a stale mix.
wait_for_log_count() {
  local pid="$1" count="$2" now prev=""
  for _ in $(seq 1 40); do
    now="$(hotkey_log "$pid")"
    if [ "$(printf '%s\n' "$now" | grep -c .)" -ge "$count" ]; then
      [ "$now" = "$prev" ] && return 0
      prev="$now"
      sleep 0.5
      continue
    fi
    sleep 0.25
  done
  echo "  note: hotkey log has fewer than $count lines after 10 s" >&2
}

# The status item of our own instance must have a non-zero size and an on-screen position.
# macOS can hide an item (Menu Bar settings, a crowded bar); then this check reports it.
check_status_item() {
  require_no_foreign_instance || exit 4
  start_instance >/dev/null
  local app_pid item="" width="" height="" onscreen=""
  app_pid="$(recorded_instance)"
  for _ in $(seq 1 50); do
    item="$(e2e status-item --pid "$app_pid" 2>/dev/null || true)"
    [ -n "$item" ] && break
    sleep 0.1
  done
  [ -n "$item" ] || die "status item: not found in AXExtrasMenuBar (hidden by macOS?)"
  width="$(jq -r '.width' <<<"$item")"
  height="$(jq -r '.height' <<<"$item")"
  onscreen="$(jq -r '.onScreen' <<<"$item")"
  [ "${width%.*}" -gt 0 ] 2>/dev/null || die "status item: width '$width' is not above 0 (hidden by macOS?)"
  [ "${height%.*}" -gt 0 ] 2>/dev/null || die "status item: height '$height' is not above 0 (hidden by macOS?)"
  assert_eq "$onscreen" "true" "status item on screen (hidden by macOS?)"
}

scenario_smoke() {
  start_fixture_front "Alpha,Beta,Gamma"
  local pid
  pid="$(fixture_pid)"
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  e2e front
  assert_eq "$(e2e front --field bundleID)" "$FIXTURE_BUNDLE_ID" "front app"
  assert_eq "$(e2e front --field title)" "Beta" "front window title"

  send_keys opt-down tab opt-up || die "keys command failed"
  e2e front >/dev/null || die "front failed after keys"
  e2e modifiers
  assert_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  assert_eq "$(e2e modifiers --field shift)" "false" "shift key stuck"

  fx minimize Gamma
  sleep 1
  e2e windows "$FIXTURE_BUNDLE_ID" --pid "$pid"
  assert_eq "$(e2e windows "$FIXTURE_BUNDLE_ID" --pid "$pid" --field minimizedTitles)" "Gamma" \
    "minimized windows"

  local dump
  dump="$(run_dump_required)"
  assert_eq "$(echo "$dump" | plutil -extract schemaVersion raw -o - -)" "1" "dump schemaVersion"

  check_status_item
  echo "e2e smoke: PASS"
}

scenario_hotkey() {
  require_no_foreign_instance || exit 4
  start_instance
  local app_pid
  app_pid="$(recorded_instance)"
  for _ in $(seq 1 100); do
    hotkey_tap_ready "$app_pid" && break
    sleep 0.1
  done
  hotkey_tap_ready "$app_pid" || die "no 'evt=tap.created' log: MinimAltTab Dev.app has no System & App Protection Override permission? ($APP)"

  start_fixture_front "Alpha"
  fx clear-text

  echo "step 1: Option+Tab"
  send_keys_refocus Alpha opt-down tab opt-up
  assert_eq "$(fx text | od -An -c | tr -d ' ')" "" "no tab inserted by Option+Tab"
  wait_for_log_count "$app_pid" 3
  local want1 got
  want1=$'show step=1\ncommit step=1\nhide'
  got="$(hotkey_log "$app_pid")"
  assert_eq "$got" "$want1" "log of Option+Tab"

  echo "step 2: Option+Tab x3, Shift+Tab, release"
  send_keys_refocus Alpha opt-down tab tab tab shift-tab opt-up
  wait_for_log_count "$app_pid" 9
  got="$(hotkey_log "$app_pid")"
  assert_eq "$got" "$want1"$'\n'$'show step=1\nselect step=2\nselect step=3\nselect step=2\ncommit step=2\nhide' \
    "log of Option+Tab x3 + Shift+Tab"
  assert_eq "$(fx text | od -An -c | tr -d ' ')" "" "no tab inserted by the sequence"

  echo "step 3: plain Tab"
  send_keys_refocus Alpha tab
  sleep 0.3
  assert_eq "$(fx text | od -An -c | tr -d ' ')" '\t' "plain Tab inserts a tab"
  assert_eq "$(hotkey_log "$app_pid" | wc -l | tr -d ' ')" "9" "plain Tab adds no hotkey log"

  echo "step 4: Option+E, E"
  fx clear-text
  send_keys_refocus Alpha opt-e e
  sleep 0.3
  # On a dead-key layout the text is "é". On a layout where Option+E gives "é"
  # at once (for example Norwegian), the second E adds "e". Both start with "é".
  local accent
  accent="$(fx text | od -An -tx1 | tr -d ' \n')"
  assert_eq "${accent:0:4}" "c3a9" "Option+E inserts é (not swallowed)"
  e2e modifiers
  assert_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  local want_reset want_all
  want_reset=$'show step=1\nhide\nshow step=1\ncommit step=1\nhide'
  want_all="$(hotkey_log "$app_pid")"
  local mod count=9
  for mod in cmd ctrl; do
    echo "step 5: Option+Tab, then $mod while Option is held, then Option+Tab"
    send_keys_refocus Alpha opt-down tab "$mod-down" "$mod-up" opt-up
    send_keys_refocus Alpha opt-down tab opt-up
    count=$((count + 5))
    wait_for_log_count "$app_pid" "$count"
    want_all="$want_all"$'\n'"$want_reset"
    assert_eq "$(hotkey_log "$app_pid")" "$want_all" "log of Option+Tab, $mod reset, Option+Tab"
    e2e modifiers
    assert_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  done

  echo "step 6: Option+Tab, then Esc cancels, then release Option"
  ensure_fixture_front Alpha "$(fixture_pid)"
  fx clear-text
  sleep 0.3
  local text_before
  text_before="$(fx text)"
  assert_eq "$text_before" "" "text cleared before the Esc step"
  send_keys_refocus Alpha opt-down tab esc opt-up
  count=$((count + 2))
  wait_for_log_count "$app_pid" "$count"
  want_all="$want_all"$'\n'$'show step=1\nhide'
  sleep 0.3
  assert_eq "$(hotkey_log "$app_pid")" "$want_all" "log of Option+Tab, Esc (no commit)"
  assert_eq "$(fx text)" "$text_before" "Esc swallowed: the fixture got no Esc (its text view types <esc>)"
  e2e modifiers
  assert_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  echo "e2e hotkey: PASS"
}

hotkey_tap_ready() {
  local out
  out="$(/usr/bin/log show --style compact --start "$SCENARIO_START" \
    --predicate "processID == $1 AND category == \"tap\"" 2>/dev/null || true)"
  case "$out" in
    *"evt=tap.created"*) return 0 ;;
    *) return 1 ;;
  esac
}

wait_front_title() {
  for _ in $(seq 1 50); do
    [ "$(e2e front --field title 2>/dev/null || true)" = "$1" ] && return 0
    sleep 0.1
  done
  return 1
}

start_instance_ready() {
  require_no_foreign_instance || exit 4
  start_instance
  local app_pid
  app_pid="$(recorded_instance)"
  for _ in $(seq 1 100); do
    hotkey_tap_ready "$app_pid" && break
    sleep 0.1
  done
  hotkey_tap_ready "$app_pid" || die "no 'evt=tap.created' log: MinimAltTab Dev.app has no System & App Protection Override permission? ($APP)"
}

scenario_switch() {
  start_instance_ready
  local pid
  start_fixture_front "Alpha,Beta"
  pid="$(fixture_pid)"

  echo "case 1: Alpha, then Beta; Option+Tab brings Alpha back"
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  wait_front_title Beta || die "Beta did not become the front window"
  sleep 1
  send_keys opt-down tab opt-up
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after Option+Tab"
  soft_eq "$(e2e front --field pid)" "$pid" "front app after Option+Tab"

  echo "case 2: quick toggle (MRU): focus Alpha, focus Beta, Option+Tab once and release"
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 1
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  wait_front_title Beta || die "Beta did not become the front window"
  sleep 1
  send_keys opt-down tab opt-up
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after the quick toggle"

  echo "case 3: Alpha is minimized; Option+Tab restores it"
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  wait_front_title Beta || die "Beta did not become the front window"
  fx minimize Alpha
  sleep 1.5
  soft_eq "$(e2e windows "$FIXTURE_BUNDLE_ID" --pid "$pid" --field minimizedTitles)" "Alpha" \
    "Alpha is minimized before the switch"
  send_keys opt-down tab opt-up
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after Option+Tab"
  soft_eq "$(e2e windows "$FIXTURE_BUNDLE_ID" --pid "$pid" --field minimizedTitles)" "" \
    "no window is minimized after the switch"

  echo "case 4: Option+Tab, Tab, Shift+Tab, release keeps the second window"
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  wait_front_title Beta || die "Beta did not become the front window"
  sleep 1
  send_keys opt-down tab tab shift-tab opt-up
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after Option+Tab, Tab, Shift+Tab"
  e2e modifiers
  soft_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  [ "$FAILURES" = 0 ] || die "switch: $FAILURES assertion(s) failed"
  echo "e2e switch: PASS"
}

scenario_windows() {
  fx start "Alpha,Beta,Gamma"
  sleep 1
  fx minimize Beta
  sleep 1.5
  echo "minimized Beta:"
  soft_eq "$(dump_field Beta isMinimized)" "true" "Beta isMinimized"
  soft_eq "$(dump_field Alpha isMinimized)" "false" "Alpha isMinimized"

  fx hide
  sleep 1.5
  echo "app hidden:"
  soft_eq "$(dump_field Alpha isHidden)" "true" "Alpha isHidden"
  soft_eq "$(dump_field Beta isHidden)" "true" "Beta isHidden"

  fx unhide
  fx unminimize Beta
  sleep 2
  echo "unhidden and unminimized:"
  soft_eq "$(dump_field Beta isMinimized)" "false" "Beta isMinimized"
  soft_eq "$(dump_field Alpha isHidden)" "false" "Alpha isHidden"
  soft_eq "$(dump_field Beta isHidden)" "false" "Beta isHidden"
  [ "$FAILURES" = 0 ] || die "windows: $FAILURES assertion(s) failed"
  echo "e2e windows: PASS"
}

# The dump runs in the background, so it sees focus changes after its start.
scenario_mru() {
  fx start "Alpha,Beta"
  local pid out="$ROOT/build/mru-dump.json"
  pid="$(fixture_pid)"
  sleep 1
  run_dump_required --settle 8 >"$out" &
  local dump_pid=$!
  sleep 3
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 1
  e2e activate "$FIXTURE_BUNDLE_ID" Beta --pid "$pid" >/dev/null
  sleep 1
  wait "$dump_pid" || die "mru: dump failed"
  echo "Beta, then Alpha:"
  soft_eq "$(plutil -extract mru.0.title raw -o - "$out")" "Beta" "mru[0]"
  soft_eq "$(plutil -extract mru.1.title raw -o - "$out")" "Alpha" "mru[1]"

  run_dump_required --settle 8 >"$out" &
  dump_pid=$!
  sleep 3
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 1
  wait "$dump_pid" || die "mru: dump failed"
  echo "Alpha moves to the front:"
  soft_eq "$(plutil -extract mru.0.title raw -o - "$out")" "Alpha" "mru[0]"
  soft_eq "$(plutil -extract mru.1.title raw -o - "$out")" "Beta" "mru[1]"
  [ "$FAILURES" = 0 ] || die "mru: $FAILURES assertion(s) failed"
  echo "e2e mru: PASS"
}

# Record the AX attributes of the fixture as JSON fixtures (mtt-zp3.29). CI uploads
# them. Files: $MTT_RECORD_DIR/macos-<version>-<state>.json.
record_state() {
  local name="$1" version
  version="$(sw_vers -productVersion)"
  mkdir -p "$RECORD_DIR"
  e2e ax-record --pid "$(fixture_pid)" >"$RECORD_DIR/macos-$version-$name.json"
  echo "recorded $name"
}

scenario_record() {
  RECORD_DIR="${MTT_RECORD_DIR:-$ROOT/build/records}"
  start_fixture_front "Alpha,Beta,Gamma"
  sleep 1
  record_state normal
  fx minimize Beta
  sleep 1.5
  record_state minimized
  fx dialog
  sleep 1.5
  record_state dialog-visible
  fx hide
  sleep 1.5
  record_state app-hidden
  echo "e2e record: PASS"
}

# The dump starts after the windows are stacked, so the start-up seeding decides the order.
scenario_startup() {
  fx start "Alpha,Beta,Gamma"
  local pid out="$ROOT/build/startup-dump.json" titles="" i title
  pid="$(fixture_pid)"
  sleep 1
  for title in Alpha Gamma Beta; do
    e2e activate "$FIXTURE_BUNDLE_ID" "$title" --pid "$pid" >/dev/null
    sleep 1
  done
  run_dump_required --settle 5 >"$out" || die "startup: dump failed"
  for i in $(seq 0 40); do
    [ "$(plutil -extract "mru.$i.pid" raw -o - "$out" 2>/dev/null || echo end)" = "end" ] && break
    if [ "$(plutil -extract "mru.$i.pid" raw -o - "$out")" = "$pid" ]; then
      titles="$titles$(plutil -extract "mru.$i.title" raw -o - "$out") "
    fi
  done
  echo "stacking Beta, Gamma, Alpha:"
  soft_eq "${titles% }" "Beta Gamma Alpha" "fixture windows in mru order"
  [ "$FAILURES" = 0 ] || die "startup: $FAILURES assertion(s) failed"
  echo "e2e startup: PASS"
}

# Telemetry lines (evt=...) of one instance since scenario start, public text only.
telemetry_log() {
  /usr/bin/log show --style compact --info --debug --start "$SCENARIO_START" \
    --predicate "processID == $1 AND subsystem == \"io.github.helgeu.minimalttab\"" 2>/dev/null \
    | grep 'evt=' || true
}

# Number of `evt=space.changed` lines of one instance with an event time at or after <start>
# ("YYYY-MM-DD HH:MM:SS"). The filter is on event time, so a late log line cannot pass as old.
# Usage: space_changed_since <pid> <start>
space_changed_since() {
  /usr/bin/log show --style compact --info --debug --start "$2" \
    --predicate "processID == $1 AND subsystem == \"io.github.helgeu.minimalttab\"" 2>/dev/null \
    | grep -c 'evt=space.changed' || true
}

# Signpost lines (intervals switch, list, render) of one instance since scenario start.
# The begin signpost message is the interval name. The end message is the outcome.
signpost_log() {
  /usr/bin/log show --signpost --style compact --info --debug --start "$SCENARIO_START" \
    --predicate "processID == $1 AND subsystem == \"io.github.helgeu.minimalttab\"" 2>/dev/null \
    | grep -E 'begin\]|end\]' || true
}

now_ms() {
  perl -MTime::HiRes=time -e 'printf "%d", time * 1000'
}

# One click on "About MinimAltTab" must show the panel in front of the active app,
# every time. Six rounds: the fixture is frontmost, one click (two quick clicks in round 6),
# then the top window is ours within 1 s (polled from 0.3 s; our panel may be at layers 0 to 8: it is lifted to layer 3
# for a moment) and at 2 s (layer 0 only), and our panel is at layer 0 (the level is back to normal).
# A floating window of another app (layer > 0, such as Outlook) never counts. A panel of ours that
# stays raised is not at layer 0, so the 2 s check fails. The fixture shows a floating window in
# the whole scenario, to prove this.
scenario_about() {
  start_instance_ready
  local app_pid pid round top0 top2 layer2 t0 top0_ms closed
  app_pid="$(recorded_instance)"
  start_fixture_front "Alpha"
  pid="$(fixture_pid)"
  fx float >/dev/null
  sleep 0.5
  assert_eq "$(e2e top-window --pid "$pid" --field layer)" "3" "fixture shows a floating window (setup)"
  for round in 1 2 3 4 5 6; do
    ensure_fixture_front Alpha "$pid"
    if [ "$round" = 6 ]; then
      # Two clicks with a fixed short gap, as a user can do. Both run in one helper call.
      e2e menu-item "About MinimAltTab" --pid "$app_pid" --again-after-ms 100 >/dev/null || die "round $round: menu click failed"
    else
      e2e menu-item "About MinimAltTab" --pid "$app_pid" >/dev/null || die "round $round: menu click failed"
    fi
    t0="$(now_ms)"
    # Poll up to 1 s for our panel on top. One sample at 0.3 s was flaky (mtt-2gw.6).
    sleep 0.3
    for _ in 1 2 3 4 5 6 7 8; do
      top0="$(e2e top-window --own "$app_pid" --field pid)"
      [ "$top0" = "$app_pid" ] && break
      sleep 0.1
    done
    top0_ms=$(($(now_ms) - t0))
    sleep "$(awk -v e="$top0_ms" 'BEGIN { r = (2000 - e) / 1000; print (r < 0 ? 0 : r) }')"
    top2="$(e2e top-window --field pid)"
    if [ "$top2" != "$app_pid" ]; then
      echo "round $round: diagnosis: front pid=$(e2e front --field pid), top again=$(e2e top-window --field pid)"
    fi
    layer2="$(e2e top-window --pid "$app_pid" --field layer)"
    echo "round $round: top pid after ${top0_ms} ms=$top0, at 2 s=$top2, layer at 2 s=$layer2 (app $app_pid, fixture $pid)"
    assert_eq "$top0" "$app_pid" "round $round: About panel on top within 1 s"
    assert_eq "$top2" "$app_pid" "round $round: About panel on top at 2 s"
    assert_eq "$layer2" "0" "round $round: panel level back to normal at 2 s"
    # The AX window list can be empty for a moment. Retry the close.
    closed=0
    for _ in 1 2 3 4 5; do
      e2e close-windows --pid "$app_pid" >/dev/null 2>&1 && { closed=1; break; }
      sleep 0.3
    done
    [ "$closed" = 1 ] || die "round $round: close-windows failed"
    sleep 0.5
  done
  [ "$FAILURES" -eq 0 ] || die "about: $FAILURES failed checks"
  echo "e2e about: PASS"
}

# The Debug build has the updater off: the menu shows the off line and both update items
# disabled, the Copy Diagnostics item is enabled (the scenario never clicks it: a click
# writes the owner's pasteboard), and the app makes no network request and logs no Sparkle line.
scenario_updates() {
  start_instance_ready
  local app_pid items net
  app_pid="$(recorded_instance)"
  items="$(e2e menu-state --pid "$app_pid" --field items)" || die "menu-state failed"
  echo "menu items: $items"
  case "|$items|" in
    *"|Updates are off in MinimAltTab Dev=false|"*) ;;
    *) FAILURES=$((FAILURES + 1)); echo "e2e FAIL: off line missing or enabled" >&2 ;;
  esac
  case "|$items|" in
    *"|Check for Updates…=false|"*) ;;
    *) FAILURES=$((FAILURES + 1)); echo "e2e FAIL: Check for Updates… missing or enabled" >&2 ;;
  esac
  case "|$items|" in
    *"|Check automatically=false|"*) ;;
    *) FAILURES=$((FAILURES + 1)); echo "e2e FAIL: Check automatically missing or enabled" >&2 ;;
  esac
  case "|$items|" in
    *"|Copy Diagnostics=true|"*) ;;
    *) FAILURES=$((FAILURES + 1)); echo "e2e FAIL: Copy Diagnostics missing or disabled" >&2 ;;
  esac
  soft_eq "$(telemetry_log "$app_pid" | grep -c 'evt=update.disabled reason=debug_build' || true)" "1" "update.disabled logged once"
  net="$(/usr/bin/log show --style compact --info --debug --start "$SCENARIO_START" \
    --predicate "processID == $app_pid" 2>/dev/null \
    | grep -Ei 'sparkle|appcast|SUUpdater|nw_connection|nw_endpoint|CFNetwork|github\.com' || true)"
  soft_eq "$(printf '%s' "$net" | grep -c . || true)" "0" "Sparkle or network log lines from the app"
  [ "$FAILURES" -eq 0 ] || die "updates: $FAILURES failed checks"
  echo "e2e updates: PASS"
}

# Stops the local feed server of the `update` scenario by its recorded PID, only while that PID still runs python.
stop_feed_server() {
  local pid="$FEED_SERVER_PID"
  [ -n "$pid" ] || return 0
  FEED_SERVER_PID=""
  if pid_alive "$pid" && ps -p "$pid" -o comm= 2>/dev/null | grep -qi python; then
    terminate_pid "$pid" || true
  fi
}

# Makes an ed25519 test key in Sparkle's seed file format. Prints the public key (base64).
# PKCS#8 DER ends with the 32-byte seed; the public key in SPKI DER ends with its 32 bytes.
# Usage: make_test_key <scratch-dir> <seed-file>
make_test_key() {
  openssl genpkey -algorithm ed25519 -out "$1/key.pem" 2>/dev/null || return 1
  openssl pkey -in "$1/key.pem" -outform DER | tail -c 32 | base64 >"$2"
  openssl pkey -in "$1/key.pem" -pubout -outform DER | tail -c 32 | base64
  rm -f "$1/key.pem"
}

# Writes a test appcast with one item and signs it (item enclosure and feed) with a key file.
# Usage: write_test_appcast <dir> <sparkle-bin> <key-file> <version> <base-url>
write_test_appcast() {
  local dir="$1" bin="$2" keyfile="$3" version="$4" url="$5" sig
  mkdir -p "$dir"
  printf 'test archive for the update e2e; never installed\n' >"$dir/update.zip"
  sig="$("$bin/sign_update" --ed-key-file "$keyfile" "$dir/update.zip")"
  cat >"$dir/appcast.xml" <<EOF2
<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>MinimAltTab e2e test feed</title>
    <sparkle:bundleIdentifier>io.github.helgeu.minimalttab.dev</sparkle:bundleIdentifier>
    <item>
      <title>$version</title>
      <sparkle:version>$version</sparkle:version>
      <sparkle:shortVersionString>$version</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>14.0</sparkle:minimumSystemVersion>
      <enclosure url="$url/update.zip" type="application/octet-stream" $sig/>
    </item>
  </channel>
</rss>
EOF2
  "$bin/sign_update" --ed-key-file "$keyfile" "$dir/appcast.xml" >/dev/null
}

# One `--probe-update` run against a feed URL. Prints the app output; sets PROBE_RC.
# Usage: probe_update <feed-url>
probe_update() {
  PROBE_RC=0
  PROBE_OUT="$(run_as_app "$APP" --probe-update -MTTUpdateFeedURL "$1" 2>&1)" || PROBE_RC=$?
  echo "  | ${PROBE_OUT//$'\n'/$'\n'  | }"
}

# Waits until the unified log has a line of our app with the text, since scenario start.
# Usage: wait_app_log_line <text>
wait_app_log_line() {
  for _ in $(seq 1 20); do
    if /usr/bin/log show --style compact --info --debug --start "$SCENARIO_START" \
      --predicate "subsystem == \"io.github.helgeu.minimalttab\" AND process == \"MinimAltTab Dev\"" 2>/dev/null \
      | grep -qF -- "$1"; then
      return 0
    fi
    sleep 0.5
  done
  return 1
}

# A Debug build (CFBundleVersion 1) with a test public key finds a newer entry in a local signed appcast
# and ignores an older one. The test key pair is made here, in $TMPDIR, and is deleted on exit.
scenario_update() {
  local bin="${SPARKLE_BIN:-$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin}" base pub port i
  [ -x "$bin/sign_update" ] || die "update: $bin/sign_update not found (scripts/build.sh makes it)"
  SCENARIO_TMP="$(mktemp -d "${TMPDIR:?}/mtt-update.XXXXXX")"
  local tmp="$SCENARIO_TMP" keyfile="$SCENARIO_TMP/seed.txt"

  echo "step 1: test key pair in a scratch folder"
  pub="$(make_test_key "$tmp" "$keyfile")" || die "update: openssl cannot make an ed25519 key"

  echo "step 2: build Debug with the test public key"
  # shellcheck disable=SC2046
  xcb -project minimalttab.xcodeproj -scheme minimalttab -configuration Debug \
    $(extra_build_args) build MTT_TEST_ED_PUBLIC_KEY="$pub"
  assert_eq "$(plutil -extract SUPublicEDKey raw "$APP/Contents/Info.plist")" "$pub" "SUPublicEDKey of the built app"
  assert_eq "$(plutil -extract CFBundleVersion raw "$APP/Contents/Info.plist")" "1" "CFBundleVersion of the built app"

  echo "step 3: signed appcasts (newer and older than the build)"
  mkdir -p "$tmp/feed"
  : >"$tmp/server.log"
  python3 -u -m http.server 0 --bind 127.0.0.1 --directory "$tmp/feed" >"$tmp/server.log" 2>&1 &
  FEED_SERVER_PID=$!
  port=""
  for i in $(seq 1 50); do
    port="$(sed -n 's/^Serving HTTP on 127.0.0.1 port \([0-9]*\).*/\1/p' "$tmp/server.log")"
    [ -n "$port" ] && break
    sleep 0.1
  done
  [ -n "$port" ] || die "update: the feed server did not start: $(cat "$tmp/server.log")"
  echo "feed server: pid $FEED_SERVER_PID, port $port"
  write_test_appcast "$tmp/feed/new" "$bin" "$keyfile" 999999 "http://127.0.0.1:$port/new"
  write_test_appcast "$tmp/feed/old" "$bin" "$keyfile" 0 "http://127.0.0.1:$port/old"
  make_test_key "$tmp" "$tmp/other-seed.txt" >/dev/null || die "update: openssl cannot make a second key"
  write_test_appcast "$tmp/feed/foreign" "$bin" "$tmp/other-seed.txt" 999999 "http://127.0.0.1:$port/foreign"
  base="http://127.0.0.1:$port"

  echo "step 4: with automatic checks off and no probe, a 10 s run logs no update.check and sends no request"
  START_INSTANCE_ARGS=(-MTTUpdateFeedURL "$base/new/appcast.xml")
  start_instance >/dev/null
  START_INSTANCE_ARGS=()
  local app_pid
  app_pid="$(recorded_instance)"
  sleep 10
  soft_eq "$(telemetry_log "$app_pid" | grep -c 'evt=app.started' || true)" "1" "the app started (control)"
  soft_eq "$(telemetry_log "$app_pid" | grep -c 'evt=update.disabled' || true)" "0" "the updater was on (no update.disabled)"
  soft_eq "$(telemetry_log "$app_pid" | grep -c 'evt=update\.' || true)" "0" "update lines in a run without probe"
  soft_eq "$(grep -c 'GET ' "$tmp/server.log" || true)" "0" "requests to the feed server without probe"
  stop_own_instance >/dev/null

  echo "step 5: --probe-update with a newer entry"
  probe_update "$base/new/appcast.xml"
  soft_eq "$PROBE_RC" "0" "probe exit code (newer entry)"
  case "$PROBE_OUT" in *"evt=update.found version=999999"*) echo "  ok: update.found version=999999" ;; *) soft_eq "missing" "evt=update.found version=999999" "probe output (newer entry)" ;; esac
  case "$PROBE_OUT" in *"evt=update.check"*) echo "  ok: update.check" ;; *) soft_eq "missing" "evt=update.check" "probe output (newer entry)" ;; esac
  wait_app_log_line "evt=update.found version=999999" || soft_eq "missing" "evt=update.found in the unified log" "log (newer entry)"
  soft_eq "$(grep -c 'GET /new/appcast.xml' "$tmp/server.log" || true)" "1" "requests for the new appcast"

  echo "step 6: --probe-update with an older entry"
  probe_update "$base/old/appcast.xml"
  soft_eq "$PROBE_RC" "0" "probe exit code (older entry)"
  case "$PROBE_OUT" in *"evt=update.none"*) echo "  ok: update.none" ;; *) soft_eq "missing" "evt=update.none" "probe output (older entry)" ;; esac
  case "$PROBE_OUT" in *"evt=update.found"*) soft_eq "found" "no update.found" "probe output (older entry)" ;; esac
  wait_app_log_line "evt=update.none" || soft_eq "missing" "evt=update.none in the unified log" "log (older entry)"

  echo "step 7: --probe-update with a newer entry that another key signed (the signature check is on)"
  probe_update "$base/foreign/appcast.xml"
  soft_eq "$PROBE_RC" "1" "probe exit code (foreign signature)"
  case "$PROBE_OUT" in *"evt=update.failed code=other:1000"*) echo "  ok: update.failed code=other:1000" ;; *) soft_eq "missing" "evt=update.failed code=other:1000" "probe output (foreign signature)" ;; esac
  case "$PROBE_OUT" in *"evt=update.found"*) soft_eq "found" "no update.found" "probe output (foreign signature)" ;; esac

  stop_feed_server
  [ "$FAILURES" -eq 0 ] || die "update: $FAILURES failed checks"
  echo "e2e update: PASS"
}

scenario_telemetry() {
  start_instance_ready
  local app_pid lines
  app_pid="$(recorded_instance)"
  start_fixture_front "Alpha,Beta"
  sleep 2
  send_keys opt-down tab opt-up
  for _ in $(seq 1 40); do
    telemetry_log "$app_pid" | grep -q 'evt=panel.shown' && break
    sleep 0.25
  done
  lines="$(telemetry_log "$app_pid")"
  echo "$lines" | grep -E 'evt=(cache.snapshot|panel.shown|ax.read) ' | head -n 6
  soft_eq "$(echo "$lines" | grep -c '<private>' || true)" "0" "no <private> in telemetry lines"
  echo "$lines" | grep -Eq 'evt=cache.snapshot .*untracked=' || soft_eq "missing" "found" "cache.snapshot with untracked"
  echo "$lines" | grep -Eq 'evt=panel.shown raw=[0-9]+ listed=[0-9]+ step=' || soft_eq "missing" "found" "panel.shown with raw and listed"
  echo "$lines" | grep -Eq 'evt=ax.read pid=' || soft_eq "missing" "found" "ax.read"
  local signposts name
  signposts="$(signpost_log "$app_pid")"
  echo "$signposts" | grep -E 'interval: (switch|list|render|shown)$' | head -n 8
  for name in switch list render; do
    echo "$signposts" | grep -Eq "begin\\].* $name\$" || soft_eq "missing" "found" "signpost begin $name"
  done
  echo "$signposts" | grep -Eq 'end\].* shown$' || soft_eq "missing" "found" "signpost end of switch with outcome shown"
  [ "$FAILURES" = 0 ] || die "telemetry: $FAILURES assertion(s) failed"
  echo "e2e telemetry: PASS"
}

# `--dump-diagnostics` runs inside a fresh MinimAltTab Dev process: it opens the panel once
# through the real effect path, reads its own log store and prints the Copy Diagnostics text.
scenario_diagnostics() {
  require_no_foreign_instance || exit 4
  start_fixture_front "Alpha,Beta"
  local out code=0
  out="$(run_as_app "$APP" --dump-diagnostics)" || code=$?
  echo "$out" | head -n 40
  soft_eq "$code" "0" "--dump-diagnostics exit code"
  echo "$out" | grep -qx 'minimalttab_panel_shown_total 1' || soft_eq "missing" "found" "minimalttab_panel_shown_total 1"
  local count
  count="$(echo "$out" | sed -n 's/^minimalttab_switch_panel_seconds_count //p')"
  [ "${count:-0}" -ge 1 ] 2>/dev/null || soft_eq "${count:-none}" ">= 1" "minimalttab_switch_panel_seconds_count"
  echo "$out" | grep -qx '# EOF' || soft_eq "missing" "found" "# EOF"
  [ "$FAILURES" = 0 ] || die "diagnostics: $FAILURES assertion(s) failed"
  echo "e2e diagnostics: PASS"
}

# Windows that open while the app is busy (role reads fail with -25204) and are never
# focused must still be in the cache and the panel.
scenario_panel() {
  START_INSTANCE_ARGS=(-showAppsWithoutWindows NO)
  start_instance_ready
  START_INSTANCE_ARGS=()
  local app_pid pid lines count
  app_pid="$(recorded_instance)"
  fx start "Alpha,Beta"
  pid="$(fixture_pid)"
  sleep 5
  fx minimize Beta
  sleep 2
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 1
  fx busy on
  fx open Gamma
  fx open Delta
  fx open Epsilon
  sleep 3
  fx busy off
  sleep 10
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 0.3
  send_keys opt-down tab opt-up
  for _ in $(seq 1 40); do
    telemetry_log "$app_pid" | grep -q 'evt=cache.snapshot' && break
    sleep 0.25
  done
  lines="$(telemetry_log "$app_pid" | grep -E 'evt=(cache.snapshot|panel.shown) ' | tail -n 2)"
  echo "$lines"
  count="$(echo "$lines" | grep 'evt=cache.snapshot' | tail -n 1 | tr ' ' '\n' \
    | sed -n 's/^per_app=//p' | tr ',' '\n' | sed -n "s/^$pid://p")"
  soft_eq "${count:-none}" "5" "cached fixture windows (Alpha, Beta minimized, 3 opened while busy, never focused)"
  # More windows than the minimum row cap: the panel lists all of them (raw = listed)
  # and shows between 12 rows and all rows (the cap depends on the display).
  local n
  for n in $(seq 1 9); do fx open "Extra$n"; done
  sleep 4
  e2e activate "$FIXTURE_BUNDLE_ID" Alpha --pid "$pid" >/dev/null
  sleep 0.3
  send_keys opt-down tab opt-up
  sleep 1
  local line raw listed visible
  line="$(telemetry_log "$app_pid" | grep 'evt=panel.shown' | tail -n 1)"
  echo "$line"
  raw="$(echo "$line" | sed -n 's/.* raw=\([0-9]*\) .*/\1/p')"
  listed="$(echo "$line" | sed -n 's/.* listed=\([0-9]*\) .*/\1/p')"
  visible="$(echo "$line" | sed -n 's/.* visible=\([0-9]*\).*/\1/p')"
  soft_eq "$([ "${raw:-0}" -ge 14 ] && echo yes || echo no)" "yes" "panel.shown raw >= 14 (got ${raw:-none})"
  soft_eq "${listed:-none}" "${raw:-none}" "panel.shown listed equals raw"
  soft_eq "$([ "${visible:-0}" -ge 12 ] && [ "${visible:-0}" -le "${listed:-0}" ] && echo yes || echo no)" "yes" "panel.shown visible between 12 and listed (got ${visible:-none})"
  [ "$FAILURES" = 0 ] || die "panel: $FAILURES assertion(s) failed"
  echo "e2e panel: PASS"
}

SECOND_PID_FILE="$ROOT/build/fixture2.pid"
SECOND_TEXT_FILE="${TMPDIR:?}/mttFixture-text2-$$.txt"
COVERAGE_DUMP="$ROOT/build/coverage-dump.json"

# A second fixture instance (own pid), started the same way as fixture.sh start.
start_second_fixture() {
  local titles="$1" pid
  rm -f "$SECOND_PID_FILE"
  open -n "$FIXTURE_APP" --args --windows "$titles" --pid-file "$SECOND_PID_FILE" \
    --text-file "$SECOND_TEXT_FILE"
  for _ in $(seq 1 80); do
    pid="$(cat "$SECOND_PID_FILE" 2>/dev/null || true)"
    [ -n "$pid" ] && pid_alive "$pid" && { echo "$pid"; return 0; }
    sleep 0.1
  done
  die "second fixture did not start"
}

# Stops the second fixture by its recorded PID, only when that PID is our fixture binary.
stop_second_fixture() {
  local pid
  pid="$(cat "$SECOND_PID_FILE" 2>/dev/null || true)"
  if [ -n "$pid" ] && pid_alive "$pid" && [ "$(ps -p "$pid" -o comm= 2>/dev/null)" = "$FIXTURE_APP/Contents/MacOS/mttFixture" ]; then
    terminate_pid "$pid" || true
  fi
  rm -f "$SECOND_PID_FILE" "$SECOND_TEXT_FILE" "$COVERAGE_DUMP"
}

# Two fixture apps (two pids): every window must be in the dump with the right flags.
# Spaces and full screen are not scriptable; see "Known gaps" in docs/TESTING.md.
# The dump is read again (up to 8 times) until all four states match.
scenario_coverage() {
  local pid1 pid2 attempt state s1 s2 s3 s4 expected="false/false true/false false/true true/true"
  fx start "Alpha,Beta"
  pid1="$(fixture_pid)"
  pid2="$(start_second_fixture "Gamma,Delta")"
  field() { "$E2E_TOOL" dump-window "$2" --pid "$1" --field "$3" <"$COVERAGE_DUMP" 2>/dev/null || echo missing; }
  states() {
    echo "$(field "$pid1" Alpha isMinimized)/$(field "$pid1" Alpha isHidden)" \
      "$(field "$pid1" Beta isMinimized)/$(field "$pid1" Beta isHidden)" \
      "$(field "$pid2" Gamma isMinimized)/$(field "$pid2" Gamma isHidden)" \
      "$(field "$pid2" Delta isMinimized)/$(field "$pid2" Delta isHidden)"
  }
  sleep 1
  e2e fixture minimize Beta --pid "$pid1" >/dev/null
  e2e fixture minimize Delta --pid "$pid2" >/dev/null
  e2e fixture hide --pid "$pid2" >/dev/null
  for attempt in $(seq 1 8); do
    run_dump_required --also-pid "$pid2" --settle 3 >"$COVERAGE_DUMP" || die "coverage: dump failed (permission or AX read failure; see stderr above)"
    state="$(states)"
    [ "$state" = "$expected" ] && break
    echo "  attempt $attempt: not yet ($state)"
  done
  echo "app 1 (pid $pid1), not hidden:"
  read -r s1 s2 s3 s4 <<<"$state"
  soft_eq "${s1:-missing}" "false/false" "Alpha normal"
  soft_eq "${s2:-missing}" "true/false" "Beta minimized"
  echo "app 2 (pid $pid2), hidden:"
  soft_eq "${s3:-missing}" "false/true" "Gamma in hidden app"
  soft_eq "${s4:-missing}" "true/true" "Delta minimized in hidden app"
  [ "$FAILURES" = 0 ] || die "coverage: $FAILURES assertion(s) failed after 8 attempts"
  echo "e2e coverage: PASS"
}

# Two fixture windows go to full screen (each on its own Space). The probe holds the AX
# elements from before and reads them after. MinimAltTab runs all the time: its cache must
# still count every fixture window, and a closed window must drop out (mtt-zp3.121).
scenario_offspace() {
  start_instance_ready
  local app_pid pid gate probe_out probe_pid n count front
  app_pid="$(recorded_instance)"
  fx start "Alpha,Beta,Gamma,Delta"
  pid="$(fixture_pid)"
  gate="${TMPDIR:?}offspace-gate-$$"
  rm -rf "$gate"
  mkdir -p "$gate"
  probe_out="${TMPDIR:?}offspace-probe-$$.txt"
  sleep 5
  MTT_APP_TIMEOUT=150 run_e2e offspace-probe --pid "$pid" --gate "$gate" "Alpha,Beta" Alpha >"$probe_out" &
  probe_pid=$!
  panel_count() {
    local before after
    before="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
    send_keys opt-down tab esc opt-up
    for _ in $(seq 1 40); do
      after="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
      [ "$after" -gt "$before" ] && break
      sleep 0.25
    done
    telemetry_log "$app_pid" | grep 'evt=cache.snapshot' | tail -n 1 | tr ' ' '\n' \
      | sed -n 's/^per_app=//p' | tr ',' '\n' | sed -n "s/^$pid://p"
  }
  wait_gate() {
    for _ in $(seq 1 300); do
      [ -e "$gate/phase$1" ] && return 0
      sleep 0.2
    done
    die "offspace: probe did not reach phase $1"
  }
  wait_gate 0
  ensure_fixture_front Gamma "$pid"
  count="$(panel_count)"
  soft_eq "${count:-none}" "4" "before full screen: cached fixture windows"
  touch "$gate/go0"
  wait_gate 1
  ensure_fixture_front_any "$pid"
  count="$(panel_count)"
  soft_eq "${count:-none}" "4" "two windows in full screen: cached fixture windows still 4"
  front="$(e2e front --field title 2>/dev/null || true)"
  echo "  front title after the panel was opened and cancelled with Esc: ${front:-none}"
  touch "$gate/go1"
  wait_gate 2
  ensure_fixture_front_any "$pid"
  count="$(panel_count)"
  soft_eq "${count:-none}" "3" "after closing Alpha: cached fixture windows"
  touch "$gate/go2"
  wait "$probe_pid" || die "offspace: probe failed"
  echo "probe reads (held AXUIElements, codes):"
  cat "$probe_out"
  rm -rf "$gate" "$probe_out"
  n="$FAILURES"
  [ "$n" = 0 ] || die "offspace: $n assertion(s) failed"
  echo "e2e offspace: PASS"
}

# MinimAltTab starts while a full-screen Space is active (mtt-bom.5). Two of four fixture
# windows are in full screen, and Beta's Space is the active one. The probe holds the AX
# elements from before. Gates: Beta is in full screen when MinimAltTab runs (start side).
# After the probe leaves full screen by AX (`AXFullScreen` false): the running instance caches
# all 4 fixture windows from a new snapshot, a `space.changed` event is logged after the exit
# began, and a fresh dump lists all 4 titles. The counts while the full-screen Space is active
# are printed only: the private AX path may list more there.
# Needs a real full-screen Space on an unlocked Mac (owner window).
scenario_fullscreen-start() {
  local app_pid pid gate probe_out probe_pid count title dump stamp changed state
  SCENARIO_TMP="${TMPDIR:?}fullscreen-start-$$"
  rm -rf "$SCENARIO_TMP"
  gate="$SCENARIO_TMP/gate"
  probe_out="$SCENARIO_TMP/probe.txt"
  dump="$SCENARIO_TMP/dump.json"
  mkdir -p "$gate"
  fx start "Alpha,Beta,Gamma,Delta"
  pid="$(fixture_pid)"
  wait_gate() {
    for _ in $(seq 1 300); do
      [ -e "$gate/$1" ] && return 0
      sleep 0.2
    done
    die "fullscreen-start: probe did not reach $1"
  }
  # Opens the panel and prints the fixture count of a NEW cache.snapshot. It prints nothing
  # when no new snapshot arrives after two tries, so a stale count never passes a gate.
  panel_count() {
    local before after attempt
    for attempt in 1 2; do
      before="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
      ensure_fixture_front_any "$pid"
      send_keys opt-down tab esc opt-up
      for _ in $(seq 1 40); do
        after="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
        if [ "$after" -gt "$before" ]; then
          telemetry_log "$app_pid" | snapshot_app_count "$pid" || true
          return 0
        fi
        sleep 0.25
      done
    done
    echo "  no new cache.snapshot after the panel opened (2 tries)" >&2
  }
  sleep 3
  MTT_APP_TIMEOUT=200 run_e2e fullscreen-exit-probe --pid "$pid" --gate "$gate" "Alpha,Beta" >"$probe_out" &
  probe_pid=$!
  wait_gate phase0
  echo "case 1: Alpha and Beta in full screen; Beta's Space is active"
  e2e fixture fullscreen Alpha --pid "$pid" >/dev/null
  sleep 4
  e2e fixture fullscreen Beta --pid "$pid" >/dev/null
  sleep 4
  ensure_fixture_front_any "$pid"
  echo "case 2: start MinimAltTab inside the full-screen Space"
  start_instance_ready
  app_pid="$(recorded_instance)"
  sleep 5
  count="$(panel_count)"
  echo "  note (not a gate): cached fixture windows while the full-screen Space is active: ${count:-none} of 4"
  touch "$gate/go0"
  wait_gate phase1
  for title in Alpha Beta; do
    state="$(cat "$gate/state-$title" 2>/dev/null || echo none)"
    echo "  $title AXFullScreen while MinimAltTab runs: $state"
    [ "$title" != "Beta" ] || soft_eq "$state" "true" "Beta was in full screen when MinimAltTab started"
  done
  [ "$FAILURES" = 0 ] || die "fullscreen-start: the start state is wrong, so the exit checks prove nothing"
  echo "case 3: leave full screen by AX"
  sleep 2
  stamp="$(date '+%Y-%m-%d %H:%M:%S')"
  touch "$gate/go1"
  wait_gate phase2
  echo "probe reads (AXFullScreen before the exit, then write and read-back per window):"
  cat "$gate/probe.log" 2>/dev/null || true
  sleep 3
  count="$(panel_count)"
  soft_eq "${count:-none}" "4" "after full screen ended: cached fixture windows (new snapshot)"
  changed=0
  for _ in $(seq 1 20); do
    changed="$(space_changed_since "$app_pid" "$stamp")"
    [ "$changed" -gt 0 ] && break
    sleep 0.5
  done
  soft_eq "$([ "$changed" -gt 0 ] && echo yes || echo no)" "yes" \
    "a space.changed event was logged after full screen began to end ($changed since $stamp)"
  run_dump_required --settle 3 >"$dump" || die "fullscreen-start: dump failed (permission or AX read failure; see stderr above)"
  for title in Alpha Beta Gamma Delta; do
    soft_eq "$("$E2E_TOOL" dump-window "$title" --pid "$pid" --field title <"$dump" 2>/dev/null || echo missing)" \
      "$title" "fresh dump lists $title"
  done
  touch "$gate/go2"
  wait "$probe_pid" || die "fullscreen-start: probe failed"
  [ "$FAILURES" = 0 ] || die "fullscreen-start: $FAILURES assertion(s) failed"
  echo "e2e fullscreen-start: PASS"
}

# A window that the app hides with orderOut (Slack does this on Command+W) must leave the
# cache, while the cache keeps windows that are only on another Space (mtt-jar.8).
# AppKit invalidates the AX element of an orderOut window (-25202), so the cache drops it.
scenario_orderout() {
  start_instance_ready
  local app_pid pid count
  app_pid="$(recorded_instance)"
  fx start "Alpha,Beta,Gamma"
  pid="$(fixture_pid)"
  sleep 3
  cached_count() {
    local before after
    before="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
    ensure_fixture_front_any "$pid"
    send_keys opt-down tab esc opt-up
    for _ in $(seq 1 40); do
      after="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
      [ "$after" -gt "$before" ] && break
      sleep 0.25
    done
    telemetry_log "$app_pid" | grep 'evt=cache.snapshot' | tail -n 1 | tr ' ' '\n' \
      | sed -n 's/^per_app=//p' | tr ',' '\n' | sed -n "s/^$pid://p"
  }
  count="$(cached_count)"
  soft_eq "${count:-none}" "3" "before orderOut: cached fixture windows"
  fx orderout Alpha
  sleep 2
  count="$(cached_count)"
  soft_eq "${count:-none}" "2" "after orderOut of Alpha: the hidden window left the cache"
  fx orderin Alpha
  sleep 2
  count="$(cached_count)"
  soft_eq "${count:-none}" "3" "after Alpha is shown again: cached fixture windows"
  [ "$FAILURES" = 0 ] || die "orderout: $FAILURES assertion(s) failed"
  echo "e2e orderout: PASS"
}

# Opens the panel with Option+Tab and closes it with Esc. Prints the rows of the new
# `panel.shown` line that are not windows (listed minus raw), or "none" when there is no line.
# Usage: panel_extra_rows <instance pid> <fixture pid>
panel_extra_rows() {
  local before after line raw listed
  before="$(telemetry_log "$1" | grep -c 'evt=panel.shown' || true)"
  ensure_fixture_front_any "$2"
  send_keys opt-down tab esc opt-up
  for _ in $(seq 1 40); do
    after="$(telemetry_log "$1" | grep -c 'evt=panel.shown' || true)"
    [ "$after" -gt "$before" ] && break
    sleep 0.25
  done
  line="$(telemetry_log "$1" | grep 'evt=panel.shown' | tail -n 1)"
  echo "  $line" >&2
  raw="$(echo "$line" | sed -n 's/.* raw=\([0-9]*\) .*/\1/p')"
  listed="$(echo "$line" | sed -n 's/.* listed=\([0-9]*\) .*/\1/p')"
  if [ -n "$raw" ] && [ -n "$listed" ]; then echo $((listed - raw)); else echo none; fi
}

# A running app with no window (Safari after its last window closed). With the setting off
# (default) it has no row in the panel (mtt-ale.42). With the setting on it has one row, and
# the row goes away when the app opens a window (mtt-ale.43). The fixture stays running after
# its last window closes. The launch argument `-showAppsWithoutWindows` sets the setting for
# one run. No key or window robot selects the row: that is a hand test (docs/TESTING.md).
scenario_nowindow() {
  START_INSTANCE_ARGS=(-showAppsWithoutWindows NO)
  start_instance_ready
  START_INSTANCE_ARGS=()
  local app_pid pid count extra extra_none extra_one
  app_pid="$(recorded_instance)"
  fx start "Alpha,Beta"
  pid="$(fixture_pid)"
  sleep 3
  cached_count() {
    local before after
    before="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
    ensure_fixture_front_any "$pid"
    send_keys opt-down tab esc opt-up
    for _ in $(seq 1 40); do
      after="$(telemetry_log "$app_pid" | grep -c 'evt=cache.snapshot' || true)"
      [ "$after" -gt "$before" ] && break
      sleep 0.25
    done
    telemetry_log "$app_pid" | grep 'evt=cache.snapshot' | tail -n 1 | tr ' ' '\n' \
      | sed -n 's/^per_app=//p' | tr ',' '\n' | sed -n "s/^$pid://p"
  }
  count="$(cached_count)"
  soft_eq "${count:-none}" "2" "before the close: cached fixture windows"
  fx close Alpha
  fx close Beta
  sleep 2
  count="$(cached_count)"
  soft_eq "${count:-none}" "none" "after the last window closed: no cache entry for the app"
  soft_eq "$(pid_alive "$pid" && echo running || echo gone)" "running" "the fixture app still runs with no window"
  extra="$(panel_extra_rows "$app_pid" "$pid")"
  soft_eq "$extra" "0" "setting off: the panel lists windows only"
  fx open Gamma
  sleep 2
  count="$(cached_count)"
  soft_eq "${count:-none}" "1" "after a new window opened: cached fixture windows"
  echo "setting on: the app with no window has a row"
  fx close Gamma
  # The fixture keeps a closed window under its title, so the next window needs a new title.
  START_INSTANCE_ARGS=(-showAppsWithoutWindows YES)
  start_instance_ready
  START_INSTANCE_ARGS=()
  app_pid="$(recorded_instance)"
  sleep 3
  extra_none="$(panel_extra_rows "$app_pid" "$pid")"
  soft_eq "$([ "${extra_none:-0}" -ge 1 ] 2>/dev/null && echo yes || echo no)" "yes" "setting on, fixture has no window: at least 1 app row (got $extra_none)"
  fx open Delta
  sleep 2
  extra_one="$(panel_extra_rows "$app_pid" "$pid")"
  soft_eq "$extra_one" "$(( ${extra_none//none/0} - 1 ))" "setting on, fixture opened a window: its app row is gone"
  [ "$FAILURES" = 0 ] || die "nowindow: $FAILURES assertion(s) failed"
  echo "e2e nowindow: PASS"
}

# Focus a window of one fixture app by pid, then wait for it to be the front window.
focus_fixture_window() {
  local title="$1" pid="$2"
  e2e activate "$FIXTURE_BUNDLE_ID" "$title" --pid "$pid" >/dev/null
  wait_front_title "$title" || die "$title did not become the front window"
  sleep 1
}

# Option+Tab and release, with the key guard on the given front pid.
switch_keys() {
  e2e keys opt-down tab opt-up --expect-front-pid "$1" >/dev/null
}

# Three windows: focus Gamma, then Beta. Option+Tab once goes to Gamma, the one before.
scenario_toggle3() {
  start_instance_ready
  local pid
  start_fixture_front "Alpha,Beta,Gamma"
  pid="$(fixture_pid)"
  focus_fixture_window Alpha "$pid"
  focus_fixture_window Gamma "$pid"
  focus_fixture_window Beta "$pid"
  switch_keys "$pid"
  wait_front_title Gamma || true
  soft_eq "$(e2e front --field title)" "Gamma" "front window after the quick toggle with 3 windows"
  switch_keys "$pid"
  wait_front_title Beta || true
  soft_eq "$(e2e front --field title)" "Beta" "second quick toggle goes back to Beta"
  e2e modifiers
  soft_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  [ "$FAILURES" = 0 ] || die "toggle3: $FAILURES assertion(s) failed"
  echo "e2e toggle3: PASS"
}

# Two fixture apps, one window each: Option+Tab goes to the window of the other app, and back.
scenario_multiapp() {
  start_instance_ready
  local pid1 pid2
  start_fixture_front "Alpha"
  pid1="$(fixture_pid)"
  pid2="$(start_second_fixture "Gamma")"
  sleep 1
  focus_fixture_window Alpha "$pid1"
  focus_fixture_window Gamma "$pid2"
  switch_keys "$pid2"
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after Option+Tab across apps"
  soft_eq "$(e2e front --field pid)" "$pid1" "front app is the first fixture"
  switch_keys "$pid1"
  wait_front_title Gamma || true
  soft_eq "$(e2e front --field title)" "Gamma" "Option+Tab goes back to the second app"
  soft_eq "$(e2e front --field pid)" "$pid2" "front app is the second fixture"
  # A window that opens in the background and never gets focus goes behind the used windows
  # (mtt-zp3.53.5). Order: Gamma, Alpha, Delta. One Option+Tab still fronts Alpha, not Delta.
  fx open Delta
  sleep 1.5
  soft_eq "$(e2e front --field title)" "Gamma" "front window after Delta opened in the background"
  switch_keys "$pid2"
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "one Option+Tab skips the never-focused Delta"
  # Order is now Alpha, Gamma, other windows of the desktop, Delta. Shift+Tab from the start
  # wraps to the last window: that is Delta, behind every other window.
  e2e keys opt-down shift-tab opt-up --expect-front-pid "$pid1" >/dev/null
  wait_front_title Delta || true
  soft_eq "$(e2e front --field title)" "Delta" "Option+Shift+Tab reaches the never-focused Delta, the last window"
  e2e modifiers
  soft_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  [ "$FAILURES" = 0 ] || die "multiapp: $FAILURES assertion(s) failed"
  echo "e2e multiapp: PASS"
}

# The app of the target window is hidden. Option+Tab unhides it and fronts the window.
scenario_hiddenapp() {
  start_instance_ready
  local pid1 pid2
  start_fixture_front "Alpha"
  pid1="$(fixture_pid)"
  pid2="$(start_second_fixture "Gamma")"
  sleep 1
  focus_fixture_window Alpha "$pid1"
  focus_fixture_window Gamma "$pid2"
  e2e fixture hide --pid "$pid1" >/dev/null
  sleep 1.5
  soft_eq "$(e2e windows "$FIXTURE_BUNDLE_ID" --pid "$pid1" --field isHidden 2>/dev/null || echo unknown)" "true"     "first fixture is hidden before the switch"
  switch_keys "$pid2"
  wait_front_title Alpha || true
  soft_eq "$(e2e front --field title)" "Alpha" "front window after Option+Tab to a hidden app"
  soft_eq "$(e2e front --field pid)" "$pid1" "front app is the unhidden fixture"
  e2e modifiers
  soft_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  [ "$FAILURES" = 0 ] || die "hiddenapp: $FAILURES assertion(s) failed"
  echo "e2e hiddenapp: PASS"
}

# Key-to-panel time: Option+Tab key press until the panel is on screen (owner decision
# 2026-12-31, bead mtt-zp3.53.3). The 100 ms target is reported, not gated. The scenario fails
# only above the hard limits (median 130 ms, warm p95 250 ms, first press after idle 130 ms) or
# when a press shows no panel within 2 s. All are product timing misses, not test bugs.
# The first press after idle is one sample, so it has a hard limit of 130 ms and a reported
# target miss at 100 ms (owner decision 2027-01-01, bead mtt-zp3.53.7).
scenario_panelspeed() {
  start_instance_ready
  local app_pid pid out
  app_pid="$(recorded_instance)"
  start_fixture_front "Alpha,Beta"
  pid="$(fixture_pid)"
  focus_fixture_window Alpha "$pid"
  sleep 2
  out="$(MTT_APP_TIMEOUT=150 e2e panel-speed --pid "$app_pid" --expect-front-pid "$pid" --cold 5 --warm 20 \
    --idle-ms 3000 --target-ms 100 --median-limit-ms 130 --p95-limit-ms 250 --first-limit-ms 130)" || die "panel-speed did not run"
  echo "$out" | sed -n 's/.*"coldSamples":"\([^"]*\)".*/  cold ms: \1/p'
  echo "$out" | sed -n 's/.*"warmSamples":"\([^"]*\)".*/  warm ms: \1/p'
  for part in cold warm all; do
    echo "$out" | sed -n "s/.*\"$part\":{\([^}]*\)}.*/  $part: \1/p"
  done
  echo "$out" | sed -n 's/.*"firstPressMs":"\([^"]*\)".*/  first press after idle (cold): \1 ms/p'
  echo "  limits judge: median over all presses, p95 over the warm presses only, first press after idle on its own"
  local median
  median="$(echo "$out" | sed -n 's/.*"all":{[^}]*"median":"\([0-9.]*\)".*/\1/p')"
  if [ "$(echo "$out" | sed -n 's/.*"targetMiss":\([a-z]*\).*/\1/p')" = "true" ]; then
    echo "TARGET MISS: median ${median} ms is above the 100 ms target (product timing miss, not a test bug; reported, not gated)"
  fi
  local first
  first="$(echo "$out" | sed -n 's/.*"firstPressMs":"\([0-9.]*\)".*/\1/p')"
  if [ -n "$first" ] && awk -v v="$first" 'BEGIN { exit !(v > 100) }'; then
    echo "TARGET MISS: first press after idle ${first} ms is above the 100 ms target (product timing miss, not a test bug; reported, gated at 130 ms)"
  fi
  if [ "$(echo "$out" | sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p')" = "INCONCLUSIVE" ]; then
    inconclusive "panelspeed: $(echo "$out" | sed -n 's/.*"reason":"\([^"]*\)".*/\1/p')"
  fi
  if [ "$(echo "$out" | sed -n 's/.*"verdict":"\([A-Z]*\)".*/\1/p')" != "PASS" ]; then
    die "panelspeed FAIL (product timing miss, not a test bug): $(echo "$out" | sed -n 's/.*"failures":"\([^"]*\)".*/\1/p')"
  fi
  echo "e2e panelspeed: PASS"
}

# Opens the panel and saves a PNG of it (docs/TESTING.md "Screenshot of the panel").
# Fixture windows by default; MTT_SHOT_LIVE=1 shows the real windows of the owner.
scenario_screenshot() {
  e2e capture --check >/dev/null || {
    echo "e2e BLOCKED: mtte2e.app has no Screen Recording permission (see docs/TESTING.md, Screenshot of the panel)." >&2
    exit 3
  }
  start_instance_ready
  local app_pid front keys_pid out_dir="${TMPDIR:?}opencode" out
  app_pid="$(recorded_instance)"
  mkdir -p "$out_dir"
  if [ "${MTT_SHOT_LIVE:-}" = "1" ]; then
    out="${MTT_SHOT_OUT:-$out_dir/panel-live.png}"
    front="$(e2e front --field pid)"
    ps -p "$front" -o comm= 2>/dev/null | grep -q loginwindow && die "loginwindow is in front: the Mac is locked"
    sleep 3
  else
    out="${MTT_SHOT_OUT:-$out_dir/panel.png}"
    local pid1 pid2
    start_fixture_front "Alpha,Beta"
    pid1="$(fixture_pid)"
    pid2="$(start_second_fixture "Gamma,Delta")"
    sleep 1
    focus_fixture_window Alpha "$pid1"
    focus_fixture_window Gamma "$pid2"
    focus_fixture_window Beta "$pid1"
    focus_fixture_window Delta "$pid2"
    front="$pid2"
  fi
  e2e keys opt-down tab opt-up --delay-ms 4000 --expect-front-pid "$front" >/dev/null &
  keys_pid=$!
  SHOT_KEYS_PID="$keys_pid"
  # The panel shows after the Tab key (one delay after Option down) and stays for one delay.
  local shot=0
  for _ in $(seq 1 30); do
    sleep 0.5
    if e2e capture --pid "$app_pid" --out "$out" >/dev/null 2>"$out.err"; then shot=1; break; fi
  done
  [ "$shot" = 1 ] || die "capture failed: no panel window: $(cat "$out.err" 2>/dev/null)"
  wait "$keys_pid" || true
  e2e modifiers
  soft_eq "$(e2e modifiers --field option)" "false" "option key stuck"
  [ "$FAILURES" = 0 ] || die "screenshot: $FAILURES assertion(s) failed"
  echo "e2e screenshot: $out"
}

scenario="${1:-smoke}"
case "$scenario" in
  smoke | hotkey | windows | mru | switch | startup | record | telemetry | diagnostics | panel | coverage | offspace | fullscreen-start | orderout | nowindow | about | updates | update | toggle3 | multiapp | hiddenapp | panelspeed | screenshot) ;;
  *) echo "unknown scenario: $scenario (available: smoke, hotkey, windows, mru, switch, startup, record, telemetry, diagnostics, panel, coverage, offspace, fullscreen-start, orderout, nowindow, about, updates, update, toggle3, multiapp, hiddenapp, panelspeed, screenshot)" >&2; exit 2 ;;
esac

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
acquire_run_lock_when_free
SCENARIO_START="$(date '+%Y-%m-%d %H:%M:%S')"
if [ -n "$(fixture_pid)" ]; then
  die "a fixture from this worktree already runs (pid $(fixture_pid)); run scripts/fixture.sh quit"
fi
"$ROOT/scripts/build.sh"
"$ROOT/scripts/build-harness.sh"
require_permission
mkdir -p "$ROOT/build"
: >"$E2E_LEDGER"
INPUT_BASELINE="$(run_e2e input-counts --field csv)"
SCENARIO_RUNNING=1
"scenario_$scenario"
