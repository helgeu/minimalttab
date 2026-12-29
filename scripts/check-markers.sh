#!/usr/bin/env bash
# Fail when a tracked text file has a leftover conflict marker line. Run: scripts/check-markers.sh [--staged]
set -euo pipefail

mode=()
case "${1:-}" in
  "") ;;
  --staged) mode=(--cached) ;;
  *) echo "usage: check-markers.sh [--staged]" >&2; exit 2 ;;
esac

pattern='^(<{7}|\|{7}|={7}|>{7})( |$)'
if hits="$(git grep -nIE "${mode[@]+"${mode[@]}"}" -e "$pattern")"; then
  echo "FAIL: conflict markers found:" >&2
  printf '%s\n' "$hits" >&2
  exit 1
fi
echo "no conflict markers"
