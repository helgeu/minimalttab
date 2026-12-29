#!/usr/bin/env bash
# Print an agent brief. Usage: scripts/brief.sh <role> <issue-id> [--pr <n>]
# Roles: implementer, reviewer, retro, merger. BRIEF_FILE overrides docs/ai/BRIEF.md (tests).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
BRIEF_FILE="${BRIEF_FILE:-$ROOT/docs/ai/BRIEF.md}"
MAIN="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

usage() { echo "usage: brief.sh <role> <issue-id> [--pr <n>]" >&2; exit 2; }
[ $# -ge 2 ] || usage
role="$1"
id="$2"
shift 2
pr=""
while [ $# -gt 0 ]; do
  case "$1" in
    --pr) [ $# -ge 2 ] || usage; pr="$2"; shift 2 ;;
    *) usage ;;
  esac
done

case "$role" in
  implementer) workflow="docs/ai/IMPLEMENT.md" ;;
  reviewer) workflow="docs/ai/REVIEW.md" ;;
  retro) workflow="docs/ai/RETRO.md" ;;
  merger) workflow="AGENTS.md" ;;
  *) echo "unknown role: $role" >&2; usage ;;
esac

safety="$(awk '
  /^## Safety block \(copy verbatim\)/ { sect = 1; next }
  /^## / { sect = 0 }
  sect && /^```markdown$/ { inblock = 1; next }
  inblock && /^```$/ { exit }
  inblock { print }
' "$BRIEF_FILE")"
if [ -z "$safety" ]; then
  echo "safety block not found in $BRIEF_FILE" >&2
  exit 1
fi

json="$(bd show "$id" --json)"
field() { printf '%s' "$json" | jq -r ".[0].$1 // \"\""; }

printf '%s\n' "You are the $role agent for this repo (main checkout: $MAIN)." ""
printf '%s\n' "## Task" "Beads $id: $(field title)" "" "### Description" "$(field description)" ""
printf '%s\n' "### Acceptance criteria" "$(field acceptance_criteria)" ""
notes="$(field notes)"
if [ -n "$notes" ]; then
  printf '%s\n' "### Notes" "$notes" ""
fi
printf '%s\n' "Read first: AGENTS.md, $workflow, docs/ai/BRIEF.md." ""

printf '%s\n' "## Workflow file"
if [ "$role" = merger ]; then
  printf '%s\n' "AGENTS.md \"Merge gate\". Merge only through scripts/merge.sh." ""
else
  printf '%s\n' "$workflow" ""
fi

if [ "$role" = reviewer ] && [ -n "$pr" ]; then
  url="$(gh pr view "$pr" --json url --jq .url)"
  sha="$(gh pr view "$pr" --json headRefOid --jq .headRefOid)"
  sha7="${sha:0:7}"
  printf '%s\n' "## Pull request" "PR: $url" "Head sha7: $sha7" ""
  printf '%s\n' "Post the review with scripts/review-post.sh. It writes the header line (exact: \"## Review: $id @ $sha7 — APPROVE | CHANGES REQUESTED\")." \
    "APPROVE only when there is no BLOCKER or MAJOR finding and every acceptance item is checked." ""
fi

printf '%s\n' "$safety" ""
printf '%s\n' "## Report" "PR URL, head sha, per-criterion status, check.sh result, anything that went wrong."
