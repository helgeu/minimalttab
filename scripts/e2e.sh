#!/usr/bin/env bash
# Run end-to-end scenarios against the real macOS UI. Not part of check.sh or CI.
# Needs a GUI session and Accessibility permission for the terminal app.
# Usage: e2e.sh [scenario]   (default: smoke)
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"

die() {
  echo "e2e FAIL: $*" >&2
  exit 1
}

cleanup() {
  "$ROOT/scripts/fixture.sh" quit >/dev/null 2>&1 || true
  pkill -x mttFixture >/dev/null 2>&1 || true
}

json_get() {
  python3 -c 'import json,sys; print(json.load(sys.stdin)[sys.argv[1]])' "$1"
}

assert_eq() {
  [ "$1" = "$2" ] || die "$3: expected '$2', got '$1'"
}

require_permission() {
  if ! "$E2E_TOOL" trusted >/dev/null 2>&1; then
    echo "e2e BLOCKED: the terminal has no Accessibility permission." >&2
    echo "Grant Accessibility to Ghostty: System Settings → Privacy & Security → Accessibility" >&2
    exit 3
  fi
}

scenario_smoke() {
  "$ROOT/scripts/fixture.sh" start "Alpha,Beta,Gamma"
  sleep 1
  "$E2E_TOOL" activate "$FIXTURE_BUNDLE_ID" Beta >/dev/null
  local front
  front="$("$E2E_TOOL" front)"
  echo "$front"
  assert_eq "$(echo "$front" | json_get bundleID)" "$FIXTURE_BUNDLE_ID" "front app"
  assert_eq "$(echo "$front" | json_get title)" "Beta" "front window title"

  "$ROOT/scripts/fixture.sh" minimize Gamma
  sleep 1
  local wins
  wins="$("$E2E_TOOL" windows "$FIXTURE_BUNDLE_ID")"
  echo "$wins"
  echo "$wins" | python3 -c '
import json,sys
w={x["title"]:x["isMinimized"] for x in json.load(sys.stdin)["windows"]}
sys.exit(0 if w.get("Gamma") is True and w.get("Beta") is False else 1)' \
    || die "Gamma should be minimized and Beta not"

  local dump
  dump="$("$APP/Contents/MacOS/minimalttab" --dump-windows)"
  assert_eq "$(echo "$dump" | json_get schemaVersion)" "1" "dump schemaVersion"
  echo "e2e smoke: PASS"
}

scenario="${1:-smoke}"
case "$scenario" in
  smoke) ;;
  *) echo "unknown scenario: $scenario (available: smoke)" >&2; exit 2 ;;
esac

trap cleanup EXIT
pkill -x mttFixture >/dev/null 2>&1 || true
"$ROOT/scripts/build.sh"
"$ROOT/scripts/build-harness.sh"
require_permission
"scenario_$scenario"
