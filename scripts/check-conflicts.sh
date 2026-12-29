#!/usr/bin/env bash
# Fail when a ref would conflict with origin/main. Usage: check-conflicts.sh [ref] (default HEAD).
# BASE_REF overrides the base (default origin/main). NO_FETCH=1 skips the fetch.
set -euo pipefail

ref="${1:-HEAD}"
base="${BASE_REF:-origin/main}"

if [ "${NO_FETCH:-}" != "1" ]; then
  git fetch --quiet origin main 2>/dev/null || echo "check-conflicts: fetch failed; using the local $base" >&2
fi
git rev-parse --git-dir >/dev/null || exit 128
git rev-parse --verify --quiet "$base" >/dev/null || {
  echo "check-conflicts: $base not found; skipping the conflict check" >&2
  exit 0
}
git rev-parse --verify --quiet "$ref^{commit}" >/dev/null || {
  echo "check-conflicts: ref '$ref' not found" >&2
  exit 2
}

version="$(git version | sed -E 's/^git version ([0-9]+)\.([0-9]+).*/\1 \2/')"
read -r major minor <<<"$version"
if [ "${major:-0}" -lt 2 ] || { [ "${major:-0}" -eq 2 ] && [ "${minor:-0}" -lt 38 ]; }; then
  echo "check-conflicts: git $(git version) is older than 2.38 (no merge-tree --write-tree); skipping" >&2
  exit 0
fi

if out="$(git merge-tree --write-tree --name-only "$base" "$ref" 2>&1)"; then
  exit 0
else
  status=$?
fi
if [ "$status" -ne 1 ]; then
  echo "check-conflicts: git merge-tree failed with exit $status:" >&2
  echo "$out" >&2
  exit "$status"
fi

echo "$ref conflicts with $base in these files:" >&2
# Line 1 is the tree id. File names follow until the first blank line.
echo "$out" | sed '1d;/^$/,$d' | sort -u | sed 's/^/  /' >&2
echo "Rebase or merge $base, fix the conflicts, then push again." >&2
exit 1
