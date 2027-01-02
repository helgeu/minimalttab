#!/usr/bin/env bash
# Print everything a session needs to resume. Read only: it changes nothing.
# Usage: resume.sh
# Env (for tests; each is a path to a JSON file used instead of the live call):
#   MTT_RESUME_MEMORIES  output of `bd memories --json` (object: key -> text)
#   MTT_RESUME_PRS       output of `gh pr list --json number,title,headRefOid,isDraft,mergeable,mergeStateStatus,comments`
#   MTT_RESUME_ISSUES    output of `bd list --json` (all open and in-progress issues)
# Env (for tests): MTT_REVIEW_AUTHORS_FILE is a file of allowed review authors, one login per line (see review-authors.sh).
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN="$(cd "$(git -C "$HERE" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

src() { # src <env-file-var> <command...>
  local var="$1"
  shift
  if [ -n "${!var:-}" ]; then cat "${!var}"; else "$@"; fi
}

MEMORIES="$(src MTT_RESUME_MEMORIES bd memories --json)"
PRS="$(src MTT_RESUME_PRS gh pr list --json number,title,headRefOid,isDraft,mergeable,mergeStateStatus,comments)"
ISSUES="$(src MTT_RESUME_ISSUES bd list --json --limit 0)"

echo "== Owner and agent rules (follow these) =="
jq -r 'to_entries[] | select(.key | test("^(owner-|hard-rule|orchestrator-)")) | "- [\(.key)]\n  \(.value)"' <<<"$MEMORIES"

echo
echo "== RESUME memories =="
jq -r 'to_entries[] | select(.key | test("^resume")) | "- [\(.key)]\n  \(.value)"' <<<"$MEMORIES"

echo
echo "== Open PRs =="
AUTHORS="$("$HERE/review-authors.sh")" || AUTHORS="[]"
jq -r -L "$HERE" --argjson allowed "$AUTHORS" '
  include "review";
  .[] | . as $p
  | ([$p.comments[] | select(by($allowed) and is_review)] | sort_by(.createdAt) | last) as $r
  | ([$p.comments[] | select((by($allowed) | not) and is_review)] | length) as $ignored
  | ($p.headRefOid[0:7]) as $h
  | "#\($p.number) \($p.title)\n  head \($h)"
    + (if $p.isDraft then " | DRAFT" else "" end)
    + " | mergeable \($p.mergeable) | state \($p.mergeStateStatus)\n  review: "
    + (if $r == null then "none"
       else "\($r | verdict) @ \($r | sha7) — " + (if ($r | sha7) == $h then "matches head" else "STALE, head is \($h)" end) end)
    + (if $ignored > 0 then " | STRANGER-ignored: \($ignored) review comment(s) from authors not in .github/review-authors" else "" end)' <<<"$PRS"

echo
echo "== In progress =="
jq -r '.[] | select(.status == "in_progress") | "- \(.id) \(.title) [\((.labels // []) | join(","))]"' <<<"$ISSUES"
echo
echo "== Owner-labelled =="
jq -r '.[] | select((.labels // []) | index("owner")) | "- \(.id) \(.status) \(.title)"' <<<"$ISSUES"

echo
echo "== Worktrees =="
git -C "$MAIN" worktree list --porcelain | awk '/^worktree /{print substr($0, 10)}' | while read -r wt; do
  case "$wt" in
    "$MAIN/.worktrees/"*)
      if [ -n "$(git -C "$wt" status --porcelain 2>/dev/null)" ]; then
        echo "- ${wt#"$MAIN"/} DIRTY"
      else echo "- ${wt#"$MAIN"/} clean"; fi
      ;;
  esac
done

echo
echo "== Balance (in progress) =="
read -r proc feat det < <(jq -r '
  def has($l): (.labels // []) | index($l);
  [.[] | select(.status == "in_progress")] as $w
  | ($w | map(select(has("deterministic") | not))) as $c
  | "\($c | map(select(has("process"))) | length) \($c | map(select(has("process") | not)) | length) \($w | map(select(has("deterministic") and has("process"))) | length)"' <<<"$ISSUES")
echo "process: $proc, feature: $feat"
echo "deterministic process (not counted): $det"
if [ $((proc * 2)) -gt "$feat" ]; then
  echo "WARNING: owner rule broken: max 1 process task per 2 feature tasks. Start feature work, not more process work."
fi
