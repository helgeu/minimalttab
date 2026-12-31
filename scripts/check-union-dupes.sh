#!/usr/bin/env bash
# Fail when a union-merged doc has duplicate rows or duplicate keys. Run: scripts/check-union-dupes.sh [root]
# Union merge (.gitattributes) keeps both sides when two branches edit the same line. This check finds that result.
set -euo pipefail

ROOT="${1:-$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)}"
UNION_FILES=(scripts/README.md docs/GOTCHAS.md docs/PLAN.md docs/TESTING.md)
fails=0

fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

# Print each duplicated table row or bullet of a file. Table header and separator rows are not rows.
dup_rows() {
  awk '
    function flush() { if (held != "") { print held; held = "" } }
    /^\|[-| :]+\|?$/ { held = ""; next }
    { flush() }
    /^\| / { held = $0; next }
    /^- / { print }
    END { flush() }' "$1" | LC_ALL=C sort | uniq -d
}

# Print each duplicated first-column key of the table under a heading.
dup_keys() {
  awk -v h="$2" '
    /^## / { in_sec = ($0 == h) }
    in_sec && /^\| / {
      split($0, c, "|"); k = c[2]; gsub(/^ +| +$/, "", k)
      if (k != "" && k != "Area") print k
    }' "$1" | LC_ALL=C sort | uniq -d
}

# Print each e2e scenario that the Commands block lists twice.
dup_scenarios() {
  awk '
    /^## / { in_sec = ($0 == "## Commands") }
    in_sec && /^scripts\/e2e\.sh [a-z]/ { print $2 }' "$1" | LC_ALL=C sort | uniq -d
}

for f in "${UNION_FILES[@]}"; do
  [ -f "$ROOT/$f" ] || continue
  d="$(dup_rows "$ROOT/$f")"
  [ -z "$d" ] || fail "$f: duplicate rows:"$'\n'"$d"
done
if [ -f "$ROOT/docs/PLAN.md" ]; then
  d="$(dup_keys "$ROOT/docs/PLAN.md" "## Decisions")"
  [ -z "$d" ] || fail "docs/PLAN.md: duplicate Decisions keys:"$'\n'"$d"
fi
if [ -f "$ROOT/docs/TESTING.md" ]; then
  d="$(dup_scenarios "$ROOT/docs/TESTING.md")"
  [ -z "$d" ] || fail "docs/TESTING.md: duplicate e2e scenarios in Commands:"$'\n'"$d"
fi

[ "$fails" -eq 0 ] || exit 1
echo "no duplicate union rows"
