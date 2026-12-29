#!/usr/bin/env bash
# Fail when a docs/GOTCHAS.md line is not blank, a heading, or a "- " entry (one entry per line, for the union merge). Run: scripts/tests/gotchas-lines.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILE="${1:-$HERE/../../docs/GOTCHAS.md}"

bad="$(grep -nvE '^$|^#|^- ' "$FILE" || true)"
if [ -n "$bad" ]; then
  echo "FAIL: lines in $FILE that are not blank, a heading, or a '- ' entry:" >&2
  printf '%s\n' "$bad" >&2
  exit 1
fi
echo "gotchas lines ok"
