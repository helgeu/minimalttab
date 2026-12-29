#!/usr/bin/env bash
# Merge a PR through the merge gate (AGENTS.md "Merge gate").
# Usage: merge.sh <pr> --subject <s> --body-file <f> [--dry-run]
# Reads fresh PR state from GitHub, refuses unless the gate holds, arms squash
# auto-merge, then fast-forwards the main checkout and removes the PR worktree.
# Env: MTT_MERGE_TIMEOUT (seconds to wait for MERGED, default 1800).
set -euo pipefail

MAIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MAIN="$(cd "$(git -C "$MAIN" rev-parse --git-common-dir)/.." && pwd)"

die() { echo "merge: $*" >&2; exit 1; }

# Pure decision. Input: PR state JSON on stdin. Output: one line per refusal
# ("REFUSE: <reason>"), then "ACTION: update-branch" when BEHIND, or
# "OK" when nothing refuses. Exit 0 when OK, 1 when refused.
# State shape:
#   { state, mergeStateStatus, body, lastCommitAt,
#     comments: [{body, createdAt}],
#     checks: [{status, conclusion}] }
decide() {
  local out
  out="$(jq -r '
    def verdict: (.body | split("\n") | map(select(test("^## Review:"))) | .[0] // "");
    def is_review: (verdict | length) > 0;
    def unchecked: (.body // "") | test("(^|\n)\\s*[-*] \\[ \\]");
    . as $s
    | ([.comments[] | select(is_review)] | sort_by(.createdAt) | last) as $r
    | ($s.checks | length > 0 and all(.status == "COMPLETED" and (.conclusion | IN("SUCCESS","SKIPPED","NEUTRAL")))) as $green
    | [
        (if $s.state != "OPEN" then "REFUSE: PR is \($s.state), not OPEN" else empty end),
        (if $r == null then "REFUSE: no review comment found (needs a \"## Review: <id> — APPROVE\" comment)"
         elif ($r | verdict | test("APPROVE\\s*$") | not) then "REFUSE: the latest review verdict is not APPROVE: \($r | verdict)"
         elif $r.createdAt <= $s.lastCommitAt then "REFUSE: the latest review (\($r.createdAt)) is not after the last commit (\($s.lastCommitAt)); review again"
         else empty end),
        (if ($s | unchecked) then "REFUSE: the PR body has an unchecked [ ] item" else empty end),
        (if $r != null and ($r | unchecked) then "REFUSE: the latest review has an unchecked [ ] item" else empty end),
        (if $s.mergeStateStatus == "DIRTY" then "REFUSE: the PR has merge conflicts"
         elif $s.mergeStateStatus == "CLEAN" or $green then empty
         else "REFUSE: required checks are not green and the PR is not CLEAN (state \($s.mergeStateStatus))" end)
      ] | .[]' )" || die "cannot parse PR state"
  if [ -n "$out" ]; then
    echo "$out"
    return 1
  fi
  if [ "$(jq -r '.mergeStateStatus' <<<"$STATE_JSON")" = "BEHIND" ]; then
    echo "ACTION: update-branch"
  fi
  echo "OK"
}

fetch_state() {
  local pr="$1" raw
  raw="$(gh pr view "$pr" --json state,mergeStateStatus,body,headRefName,commits,comments,statusCheckRollup)" || die "gh pr view failed"
  jq '{
    state, mergeStateStatus, body, headRefName,
    lastCommitAt: ([.commits[].committedDate] | max),
    comments: [.comments[] | {body, createdAt}],
    checks: [(.statusCheckRollup // [])[] | {status: (.status // "COMPLETED"), conclusion: (.conclusion // .state)}]
  }' <<<"$raw"
}

main_checkout_ff() {
  [ -z "$(git -C "$MAIN" status --porcelain)" ] || die "main checkout is dirty; not fast-forwarding"
  git -C "$MAIN" fetch origin
  git -C "$MAIN" switch main
  git -C "$MAIN" merge --ff-only origin/main
}

remove_pr_worktree() {
  local branch="$1" wt path name
  wt="$(git -C "$MAIN" worktree list --porcelain)"
  path="$(awk -v b="branch refs/heads/$branch" '/^worktree /{p=substr($0,10)} $0==b{print p}' <<<"$wt")"
  [ -n "$path" ] || { echo "no worktree for $branch"; return 0; }
  case "$path" in
    "$MAIN/.worktrees/"*) name="${path#"$MAIN"/.worktrees/}" ;;
    *) echo "worktree $path is outside .worktrees; leaving it"; return 0 ;;
  esac
  "$MAIN/scripts/worktree.sh" remove "$name"
}

run() {
  local pr="" subject="" body_file="" dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --subject) subject="${2:?--subject needs a value}"; shift 2 ;;
      --body-file) body_file="${2:?--body-file needs a value}"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      -*) die "unknown option $1" ;;
      *) [ -z "$pr" ] || die "one PR number only"; pr="$1"; shift ;;
    esac
  done
  [[ "$pr" =~ ^[0-9]+$ ]] || die "usage: merge.sh <pr> --subject <s> --body-file <f> [--dry-run]"
  [ -n "$subject" ] || die "--subject is required"
  [ -f "$body_file" ] || die "--body-file must be an existing file"

  STATE_JSON="$(fetch_state "$pr")"
  local result rc=0
  result="$(decide <<<"$STATE_JSON")" || rc=$?
  echo "$result"
  [ "$rc" -eq 0 ] || exit 1
  local branch
  branch="$(jq -r '.headRefName' <<<"$STATE_JSON")"

  if [ "$dry" = 1 ]; then
    echo "dry run: would merge PR #$pr (branch $branch) with subject: $subject"
    exit 0
  fi

  if grep -q "ACTION: update-branch" <<<"$result"; then
    gh pr update-branch "$pr"
  fi
  gh pr merge "$pr" --auto --squash --delete-branch --subject "$subject" --body-file "$body_file"

  local waited=0 limit="${MTT_MERGE_TIMEOUT:-1800}" state
  while :; do
    state="$(gh pr view "$pr" --json state --jq .state)"
    [ "$state" = "MERGED" ] && break
    [ "$state" = "CLOSED" ] && die "PR #$pr was closed without merge"
    [ "$waited" -lt "$limit" ] || die "PR #$pr not merged after ${limit}s; auto-merge stays armed"
    sleep 10
    waited=$((waited + 10))
  done
  echo "PR #$pr merged"
  main_checkout_ff
  remove_pr_worktree "$branch"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  run "$@"
fi
