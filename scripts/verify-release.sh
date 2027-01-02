#!/usr/bin/env bash
# Check that an app bundle meets the notarization rules. See scripts/README.md.
set -euo pipefail

# Pure parsers. They read text on stdin (codesign output).
has_runtime_flag() { grep -qE '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime' ; }
has_timestamp() { grep -qE '^Timestamp=.+' ; }
has_get_task_allow() { grep -q 'com.apple.security.get-task-allow' ; }
has_developer_id() { grep -qE '^Authority=Developer ID Application:' ; }

# $1 = plist, $2 = key, $3 = wanted value (optional). Reads one Info.plist value.
plist_check() {
  local value
  value="$(plutil -extract "$2" raw -o - "$1" 2>/dev/null)" || return 1
  [ -z "${3+x}" ] || [ "$value" = "$3" ]
}

# $1 = app. Checks Sparkle: signed helpers, no XPC services, Info.plist keys.
verify_sparkle() {
  local app="$1" fw="$1/Contents/Frameworks/Sparkle.framework" fails=0 part out
  if [ ! -d "$fw" ]; then echo "FAIL: Sparkle.framework is missing"; return 1; fi
  echo "ok: Sparkle.framework present"
  for part in "" "Versions/B/Autoupdate" "Versions/B/Updater.app"; do
    if [ ! -e "$fw/$part" ]; then echo "FAIL: missing Sparkle/$part"; fails=$((fails + 1)); continue; fi
    out="$(codesign -dvv "$fw/$part" 2>&1 || true)"
    if has_developer_id <<<"$out" && has_runtime_flag <<<"$out" && has_timestamp <<<"$out"; then
      echo "ok: Sparkle/${part:-framework} signed (Developer ID, runtime, timestamp)"
    else
      echo "FAIL: Sparkle/${part:-framework} needs Developer ID, runtime flag and timestamp"; fails=$((fails + 1))
    fi
  done
  if [ -e "$fw/Versions/B/XPCServices" ] || [ -e "$fw/XPCServices" ]; then
    echo "FAIL: Sparkle XPCServices present"; fails=$((fails + 1))
  else echo "ok: no Sparkle XPCServices"; fi
  local plist="$app/Contents/Info.plist" key
  for key in SUFeedURL SUPublicEDKey; do
    if plist_check "$plist" "$key"; then echo "ok: plist $key present"; else echo "FAIL: plist $key missing"; fails=$((fails + 1)); fi
  done
  for key in SUVerifyUpdateBeforeExtraction:true SURequireSignedFeed:true SURequireFeedBundleIdentifier:true \
    SUEnableSystemProfiling:false SUAllowsAutomaticUpdates:false SUAllowsPackageUpdates:false; do
    if plist_check "$plist" "${key%%:*}" "${key##*:}"; then echo "ok: plist ${key%%:*} ${key##*:}"; else echo "FAIL: plist ${key%%:*} must be ${key##*:}"; fails=$((fails + 1)); fi
  done
  [ "$fails" -eq 0 ]
}

# $1 = app. Debug-only demo code must not reach the binary. Demo mode reads the
# flag below; see DemoWindows.flag (one verbatim literal).
DEMO_FLAG="--demo-windows"
verify_no_demo_flag() {
  local bin found=0 text rc
  if ! command -v strings >/dev/null 2>&1; then echo "FAIL: strings not found; cannot check for $DEMO_FLAG"; return 1; fi
  for bin in "$1"/Contents/MacOS/*; do
    [ -f "$bin" ] || continue
    found=1
    if ! text="$(strings -a "$bin")"; then echo "FAIL: strings failed on $bin"; return 1; fi
    rc=0; grep -qF -- "$DEMO_FLAG" <<<"$text" || rc=$?
    if [ "$rc" -eq 0 ]; then echo "FAIL: binary contains the string $DEMO_FLAG"; return 1; fi
    if [ "$rc" -ne 1 ]; then echo "FAIL: grep failed on the strings of $bin"; return 1; fi
  done
  if [ "$found" -eq 0 ]; then echo "FAIL: no executable in Contents/MacOS"; return 1; fi
  echo "ok: no $DEMO_FLAG string in the binary"
}

usage() { echo "usage: verify-release.sh <app> [--notarized]" >&2; }

verify_main() {
  local app="" notarized=0 arg
  for arg in "$@"; do
    case "$arg" in
      --notarized) notarized=1 ;;
      -*) usage; return 2 ;;
      *) if [ -n "$app" ]; then usage; return 2; fi; app="$arg" ;;
    esac
  done
  if [ -z "$app" ]; then usage; return 2; fi
  if [ ! -d "$app" ]; then echo "error: not a directory: $app" >&2; return 2; fi

  local fails=0 out
  if out="$(codesign -vvv --deep --strict "$app" 2>&1)"; then
    echo "ok: codesign --deep --strict"
  else
    echo "FAIL: codesign --deep --strict"; echo "$out"; fails=$((fails + 1))
  fi

  out="$(codesign -dvv "$app" 2>&1 || true)"
  if has_runtime_flag <<<"$out"; then echo "ok: hardened runtime flag"; else echo "FAIL: no runtime flag"; fails=$((fails + 1)); fi
  if has_timestamp <<<"$out"; then echo "ok: secure timestamp"; else echo "FAIL: no Timestamp="; fails=$((fails + 1)); fi

  if ! out="$(codesign -d --entitlements - "$app" 2>&1)"; then
    echo "FAIL: codesign cannot read the entitlements"; echo "$out"; fails=$((fails + 1))
  elif has_get_task_allow <<<"$out"; then echo "FAIL: get-task-allow entitlement present"; fails=$((fails + 1)); else echo "ok: no get-task-allow"; fi

  if ! verify_sparkle "$app"; then fails=$((fails + 1)); fi
  if ! verify_no_demo_flag "$app"; then fails=$((fails + 1)); fi

  if [ "$notarized" -eq 1 ]; then
    if out="$(spctl -vvv --assess --type exec "$app" 2>&1)"; then echo "ok: spctl assess"; else echo "FAIL: spctl assess"; echo "$out"; fails=$((fails + 1)); fi
    if out="$(xcrun stapler validate "$app" 2>&1)"; then echo "ok: stapler validate"; else echo "FAIL: stapler validate"; echo "$out"; fails=$((fails + 1)); fi
  fi

  if [ "$fails" -gt 0 ]; then echo "verify-release: $fails check(s) failed"; return 1; fi
  echo "verify-release: all checks passed"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then verify_main "$@"; fi
