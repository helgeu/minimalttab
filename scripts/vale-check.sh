#!/usr/bin/env bash
# Run vale-commit and fail on any alert, also suggestion-level ones.
# Usage: vale-check.sh -            (message on stdin)
#        vale-check.sh <git range>  (for example origin/main..HEAD)
set -euo pipefail

[ "$#" -eq 1 ] || { echo "usage: vale-check.sh <- | git-range>" >&2; exit 2; }

out="" rc=0
out="$(vale-commit "$1" 2>&1)" || rc=$?
[ -z "$out" ] || printf '%s\n' "$out" >&2

if [ "$rc" -ne 0 ]; then
  echo "vale-check: vale-commit found problems." >&2
  exit 1
fi
if ! grep -Eq '^[0-9]+ checked, [0-9]+ with alerts, [0-9]+ skipped\.$' <<<"$out"; then
  echo "vale-check: vale-commit output format changed: no summary line found. Raw output is above." >&2
  exit 1
fi
if ! grep -Eq '^[0-9]+ checked, 0 with alerts, ' <<<"$out"; then
  echo "vale-check: vale-commit reported alerts. Fix the message." >&2
  exit 1
fi
