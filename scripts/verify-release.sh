#!/usr/bin/env bash
# Check that an app bundle meets the notarization rules. See scripts/README.md.
set -euo pipefail

# Pure parsers. They read text on stdin (codesign output).
has_runtime_flag() { grep -qE '^CodeDirectory .*flags=0x[0-9a-f]+\([^)]*runtime' ; }
has_timestamp() { grep -qE '^Timestamp=.+' ; }
has_get_task_allow() { grep -q 'com.apple.security.get-task-allow' ; }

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

  if [ "$notarized" -eq 1 ]; then
    if out="$(spctl -vvv --assess --type exec "$app" 2>&1)"; then echo "ok: spctl assess"; else echo "FAIL: spctl assess"; echo "$out"; fails=$((fails + 1)); fi
    if out="$(xcrun stapler validate "$app" 2>&1)"; then echo "ok: stapler validate"; else echo "FAIL: stapler validate"; echo "$out"; fails=$((fails + 1)); fi
  fi

  if [ "$fails" -gt 0 ]; then echo "verify-release: $fails check(s) failed"; return 1; fi
  echo "verify-release: all checks passed"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then verify_main "$@"; fi
