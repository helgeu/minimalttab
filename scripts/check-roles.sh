#!/usr/bin/env bash
# Fail when a commit in the range has no valid "Agent-Role:" trailer.
# Merge commits and commits by a [bot] author are ignored.
# Usage: check-roles.sh [range]   (default: origin/main..HEAD)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=.githooks/lib.sh
source "$ROOT/.githooks/lib.sh"
cd "$ROOT"

range="${1:-origin/main..HEAD}"
msg="$(mktemp)"
trap 'rm -f "$msg"' EXIT
fail=0
count=0
while read -r sha; do
  [ -n "$sha" ] || continue
  if is_bot_author "$(git log -1 --format=%an "$sha")" "$(git log -1 --format=%ae "$sha")"; then
    continue
  fi
  count=$((count + 1))
  git log -1 --format=%B "$sha" >"$msg"
  if ! has_role_trailer "$msg"; then
    echo "roles: $sha has no valid Agent-Role trailer: $(git log -1 --format=%s "$sha")" >&2
    fail=1
  fi
done < <(git rev-list --no-merges "$range")
[ "$fail" = 0 ] || exit 1
echo "roles: $count commit(s) ok"
