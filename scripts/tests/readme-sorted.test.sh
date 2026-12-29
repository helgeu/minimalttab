#!/usr/bin/env bash
# Fail when the script rows in scripts/README.md are not in alphabetical order. Run: scripts/tests/readme-sorted.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
README="${1:-$HERE/../README.md}"

names="$(grep '^| `' "$README" | cut -d'`' -f2)"
sorted="$(printf '%s\n' "$names" | LC_ALL=C sort)"
if [ "$names" != "$sorted" ]; then
  echo "FAIL: rows in $README are not sorted. Expected order:" >&2
  printf '%s\n' "$sorted" >&2
  exit 1
fi
echo "readme rows sorted"
