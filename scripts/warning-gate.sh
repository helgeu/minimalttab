#!/usr/bin/env bash
# Usage: warning-gate.sh [--root DIR] <raw-xcodebuild-log>...
# Fail when a raw xcodebuild log has a compiler warning line from one of our files:
# a line that starts with "/abs/path/File.swift:L:C: warning: " and whose path is under the repo root
# (default: the repo of this script) and not under <root>/build/ (derived data, with
# the Sparkle package checkout). Lines without an absolute path (tool noise such as
# "not stripping binary", CoreSimulator, AppIntents metadata) never match.
# Why: Swift 6.4.4 keeps the group SendableClosureCaptures as a warning under
# -warnings-as-errors (docs/GOTCHAS.md), so SWIFT_TREAT_WARNINGS_AS_ERRORS is not enough.
# Read the RAW log: xcbeautify rewrites the lines. Exit 0 ok, 1 warnings found, 2 bad usage.
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
logs=()
while [ $# -gt 0 ]; do
  case "$1" in
    --root) root="${2:?--root needs a directory}"; shift 2 ;;
    -*) echo "usage: warning-gate.sh [--root DIR] <log>..." >&2; exit 2 ;;
    *) logs+=("$1"); shift ;;
  esac
done
[ "${#logs[@]}" -gt 0 ] || { echo "usage: warning-gate.sh [--root DIR] <log>..." >&2; exit 2; }
for log in "${logs[@]}"; do
  [ -f "$log" ] || { echo "warning gate: no log file: $log" >&2; exit 2; }
done
[ -d "$root" ] || { echo "warning gate: no such root: $root" >&2; exit 2; }

# xcodebuild may print the physical path of the root, so test both spellings.
root_logical="${root%/}"
root_physical="$(cd "$root" && pwd -P)"

found="$(
  awk -v a="$root_logical/" -v b="$root_physical/" '
    function ours(root) {
      return index($0, root) == 1 && index($0, root "build/") != 1
    }
    /: warning:/ { if (ours(a) || ours(b)) print }
  ' "${logs[@]}"
)"

if [ -n "$found" ]; then
  count="$(wc -l <<<"$found" | tr -d ' ')"
  echo "warning gate: $count compiler warning(s) in our files. Fix the cause; do not suppress." >&2
  echo "$found" >&2
  exit 1
fi
echo "warning gate: ok"
