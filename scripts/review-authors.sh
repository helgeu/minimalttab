#!/usr/bin/env bash
# Print the logins that the merge gate trusts, as a JSON array (for jq --argjson).
# Usage: review-authors.sh
# Source: .github/review-authors on origin/main (one login per line, "#" starts a
# comment). The PR head is never read, so a PR cannot add its own author.
# Exit 1 with a message when the list is missing or empty (fail closed).
# Env (for tests): MTT_REVIEW_AUTHORS_FILE is a path used instead of origin/main.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN="$(cd "$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

if [ -n "${MTT_REVIEW_AUTHORS_FILE:-}" ]; then
  raw="$(cat "$MTT_REVIEW_AUTHORS_FILE" 2>/dev/null || true)"
else
  raw="$(git -C "$MAIN" show origin/main:.github/review-authors 2>/dev/null || true)"
fi
list="$(sed -e 's/#.*//' -e 's/[[:space:]]//g' <<<"$raw" | jq -R -s -c 'split("\n") | map(select(. != ""))')"
if [ "$list" = "[]" ]; then
  echo "review-authors: .github/review-authors on origin/main is missing or empty (run git fetch origin)" >&2
  exit 1
fi
echo "$list"
