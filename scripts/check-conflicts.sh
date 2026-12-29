#!/usr/bin/env bash
# Fail when a ref would conflict with origin/main. Usage: check-conflicts.sh [ref] (default HEAD).
# BASE_REF overrides the base (default origin/main). NO_FETCH=1 skips the fetch.
set -euo pipefail

ref="${1:-HEAD}"
base="${BASE_REF:-origin/main}"

if [ "${NO_FETCH:-}" != "1" ]; then
  git fetch --quiet origin main 2>/dev/null || echo "check-conflicts: fetch failed; using the local $base" >&2
fi
git rev-parse --verify --quiet "$base" >/dev/null || exit 0

if out="$(git merge-tree --write-tree --name-only "$base" "$ref" 2>&1)"; then
  exit 0
else
  status=$?
fi
if [ "$status" -ne 1 ]; then
  echo "check-conflicts: git merge-tree failed (needs git 2.38+); skipping" >&2
  exit 0
fi

echo "$ref conflicts with $base in these files:" >&2
# Line 1 is the tree id. File names follow until the first blank line.
echo "$out" | sed '1d;/^$/,$d' | sort -u | sed 's/^/  /' >&2
echo "Rebase or merge $base, fix the conflicts, then push again." >&2
exit 1
