#!/usr/bin/env bash
# Tests for snapshot_app_count in scripts/lib.sh (no GUI). Run: scripts/tests/snapshot-app-count.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
# shellcheck source=scripts/lib.sh
source scripts/lib.sh

failed=0
check() { # <name> <want> <got>
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (want '$2', got '$3')"; failed=1; fi
}

old='2027-01-01 10:00:00 I  evt=cache.snapshot total=3 apps=1 per_app=100:3 untracked=
'
new='2027-01-01 10:01:00 I  evt=cache.snapshot total=9 apps=2 per_app=50:5,100:4 untracked=7'

check "one line" "3" "$(printf '%s' "$old" | snapshot_app_count 100)"
check "last line wins" "4" "$(printf '%s\n%s\n' "$old" "$new" | snapshot_app_count 100)"
check "other pid in the list" "5" "$(printf '%s\n' "$new" | snapshot_app_count 50)"
check "pid 10 does not match 100" "" "$(printf '%s\n' "$new" | snapshot_app_count 10)"
check "pid not listed" "" "$(printf '%s\n' "$new" | snapshot_app_count 999)"
check "no snapshot line" "" "$(printf 'evt=panel.shown raw=1\n' | snapshot_app_count 100)"

exit "$failed"
