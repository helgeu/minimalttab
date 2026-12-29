#!/usr/bin/env bash
# Usage: pr-title-scope.sh <title> < files   (one changed path per line)
# Refuse a feat or fix type, or a "!" breaking mark, when every changed file is
# dev tooling or docs. GitVersion bumps the app version from these types.
# Exit 0 when OK, 1 when refused.
set -euo pipefail

title="${1:?usage: pr-title-scope.sh <title> < files}"
type="${title%%[(:!]*}"
[[ "$title" =~ ^[a-z]+(\([^\)]*\))?(!)?: ]] || exit 0
bang="${BASH_REMATCH[2]}"

files=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  files=$((files + 1))
  case "$f" in
    scripts/* | .githooks/* | .github/* | .opencode/* | .agents/* | docs/*) ;;
    */*) exit 0 ;;
    *.md) ;;
    *) exit 0 ;;
  esac
done
[ "$files" -gt 0 ] || exit 0

if [ "$type" = feat ] || [ "$type" = fix ] || [ -n "$bang" ]; then
  echo "pr-title: every changed file is dev tooling or docs (scripts/, .githooks/, .github/, .opencode/, .agents/, docs/, top-level *.md)." >&2
  echo "pr-title: type '$type'${bang:+ with '!'} would bump the app version. Use build, chore, ci, docs, or test." >&2
  exit 1
fi
