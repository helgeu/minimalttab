#!/usr/bin/env bash
# Print the logins that the merge gate trusts, as a JSON array (for jq --argjson).
# Usage: review-authors.sh
# Source: .github/review-authors on origin/main (one login per line, "#" starts a
# comment). The PR head is never read, so a PR cannot add its own author.
# It runs `git fetch origin main` first, so a removed author is not trusted from a
# stale ref. When the fetch fails it warns on stderr and uses the local ref.
# Exit 1 with a message when the list is missing or empty (fail closed).
# Env (for tests): MTT_REVIEW_AUTHORS_FILE is a path used instead of origin/main.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN="$(cd "$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

if [ -n "${MTT_REVIEW_AUTHORS_FILE:-}" ]; then
  raw="$(cat "$MTT_REVIEW_AUTHORS_FILE" 2>/dev/null || true)"
else
  git -C "$MAIN" fetch --quiet origin main 2>/dev/null || echo "review-authors: origin/main not refreshed (fetch failed); using the local ref" >&2
  raw="$(git -C "$MAIN" show origin/main:.github/review-authors 2>/dev/null || true)"
fi

# One login per line: letters, digits and single hyphens, no hyphen at either end, at most 39 characters.
# A "#" starts a comment at the line start or after whitespace; "a#b" is an invalid line.
# Any other line is ignored with a warning and never joined with another.
logins=()
while IFS= read -r line; do
  case "$line" in "#"*) line="" ;; *) line="${line%%[[:space:]]#*}" ;; esac
  line="${line#"${line%%[![:space:]]*}"}"
  line="${line%"${line##*[![:space:]]}"}"
  [ -n "$line" ] || continue
  if [ "${#line}" -le 39 ] && [[ "$line" =~ ^[A-Za-z0-9]+(-[A-Za-z0-9]+)*$ ]]; then
    logins+=("$line")
  else
    echo "review-authors: ignored line that is not one login: $line" >&2
  fi
done <<<"$raw"
if [ "${#logins[@]}" -eq 0 ]; then
  echo "review-authors: .github/review-authors on origin/main is missing or empty (run git fetch origin)" >&2
  exit 1
fi
printf '%s\n' "${logins[@]}" | jq -R -s -c 'split("\n") | map(select(. != ""))'
