#!/usr/bin/env bash
# Read-only diagnostic: compare the running apps and their CoreGraphics windows
# with the window list of `MinimAltTab --dump-windows`. Prints one row per regular
# app. Never prints window titles. The dump (it has titles) lives in $TMPDIR and
# is deleted at the end. Takes the run lock. Does not touch a running MinimAltTab.
# Usage: compare-windows.sh [minutes-of-log]   (default 10)
# Verdict: ok (dump >= CG on-screen and dump <= CG total), missing (dump < CG
# on-screen), extra (dump > CG total). Off-screen CG windows can be on another
# Space, so "dump < CG total" alone is not "missing". Always exits 0 on a report.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

minutes="${1:-10}"
case "$minutes" in '' | *[!0-9]*) echo "usage: compare-windows.sh [minutes]" >&2; exit 2 ;; esac

work="$(mktemp -d "${TMPDIR:?TMPDIR must be set}/compare-windows.XXXXXX")"
cleanup() {
  stop_app_runs >/dev/null 2>&1 || true
  rm -rf "$work"
  release_run_lock
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
acquire_run_lock
[ -d "$APP" ] && [ -d "$E2E_APP" ] || { "$ROOT/scripts/build.sh" && "$ROOT/scripts/build-harness.sh"; }

run_e2e cg-windows >"$work/cg.json" || { echo "compare-windows: cg-windows failed" >&2; exit 1; }
run_dump --settle 3 --allow-ax-failures >"$work/dump.json" \
  || { echo "compare-windows: dump failed (permission for MinimAltTab Dev.app?)" >&2; exit 1; }
/usr/bin/log show --style compact --info --debug --last "${minutes}m" \
  --predicate 'subsystem == "io.github.helgeu.minimalttab" AND category == "ax"' 2>/dev/null \
  | grep -E 'evt=ax\.[a-z_.]*failed|evt=ax\.unresponsive' \
  | sed -E 's/.*evt=([a-z_.]+) pid=([0-9]+).*code=(-?[0-9]+).*/\2 \1:\3/' \
  | sort | uniq -c | awk '{print $2, $3 "x" $1}' >"$work/ax.txt" || true

jq -r --slurpfile dump "$work/dump.json" '
  ($dump[0].windows | group_by(.pid) | map({key: (.[0].pid | tostring), value: length}) | from_entries) as $d
  | .apps[]
  | [.pid, .name, .onScreen, .offScreen, ($d[.pid | tostring] // 0), .isHidden] | @tsv' \
  "$work/cg.json" | sort -t$'\t' -k2 | while IFS=$'\t' read -r pid name on off dumped _; do
  verdict=ok
  [ "$dumped" -lt "$on" ] && verdict=missing
  [ "$dumped" -gt $((on + off)) ] && verdict=extra
  errs="$(awk -v p="$pid" '$1 == p {printf "%s ", $2}' "$work/ax.txt")"
  printf '%-28s %7s  cg=%s/%s  dump=%s  %s  %s\n' "${name:0:28}" "$pid" "$on" "$off" "$dumped" "$verdict" "${errs:+ax: $errs}"
done
echo "cg = on-screen/off-screen layer-0 windows of at least 50x50. Off-screen can mean another Space."
