#!/usr/bin/env bash
# Merge a PR through the merge gate (AGENTS.md "Merge gate").
# Usage: merge.sh <pr> --subject <s> --body-file <f> [--dry-run] [--bd <id>]
# Reads fresh PR state from GitHub, refuses unless the gate holds, checks the
# squash message with vale-commit (also in a dry run), arms squash auto-merge,
# then fast-forwards the main checkout and removes the PR worktree.
# After the merge it prints the merge commit oid from gh; --bd <id> adds it to a bd note.
# Env: MTT_MERGE_TIMEOUT (seconds to wait for MERGED, default 1800).
#      MTT_RETRY_SLEEP (seconds between state reads, default 10; merge-commit reads use half).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MAIN="$(cd "$SCRIPT_DIR/.." && pwd)"
MAIN="$(cd "$(git -C "$MAIN" rev-parse --git-common-dir)/.." && pwd)"

die() { echo "merge: $*" >&2; exit 1; }

TRAILER="Agent-Role: merger"
MERGE_BODY_TMP=""

# Pure decision. Usage: decide <fast|strict>. Input: PR state JSON on stdin.
# fast: required checks lint + pr-title; BEHIND is fine and the review stays valid.
# strict: required checks check + lint + pr-title; BEHIND asks for update-branch
# and a fresh review. See docs/PLAN.md "Merge modes". Output: one line per refusal
# ("REFUSE: <reason>"), then "ACTION: update-branch" when BEHIND, or "OK" when
# nothing refuses. Exit 0 when OK, 1 when refused.
# A review for an earlier head is valid when state.cleanMerge is true (set by
# clean_merge_chain; see AGENTS.md "Merge gate").
# State shape:
#   { state, isDraft, mergeStateStatus, body, author, headRefOid, cleanMerge,
#     reviewAuthors: [login],
#     comments: [{body, createdAt, author}],
#     checks: [{name, status, conclusion, at}] }
# The review binds to the head commit through the sha7 in its header. Only a
# comment whose author is in reviewAuthors counts (.github/review-authors on
# origin/main; the repo is public, so any user can post a header). The PR body
# counts only when the PR author is in reviewAuthors. An empty or missing list
# refuses everything.
decide() {
  local out mode="${1:?mode required}"
  out="$(jq -r -L "$SCRIPT_DIR" --arg mode "$mode" '
    include "review";
    include "required-checks";
    def unchecked: (.body // "") | gsub("(?s)(```|~~~).*?(```|~~~)"; "")
      | test("(^|\n)[ \t]*(>[ \t]*)*([-*+]|[0-9]+\\.)[ \t]+\\[ \\]");
    def checked: (.body // "") | gsub("(?s)(```|~~~).*?(```|~~~)"; "")
      | test("(^|\n)[ \t]*(>[ \t]*)*([-*+]|[0-9]+\\.)[ \t]+\\[[xX]\\]");
    . as $s
    | ($s.reviewAuthors // []) as $allowed
    | ([.comments[] | select(by($allowed) and is_review)] | sort_by(.createdAt) | last) as $r
    | [
        (if $s.state != "OPEN" then "REFUSE: PR is \($s.state), not OPEN" else empty end),
        (if $s.isDraft == true then "REFUSE: PR is a draft" else empty end),
        (if ($s | by($allowed) | not) then "REFUSE: the PR author \($s.author // "unknown") is not in .github/review-authors, so the PR body checkboxes do not count" else empty end),
        (if $r == null then "REFUSE: no review comment found from an allowed author (\($allowed | join(", "))); it needs a \"## Review: <id> @ <sha7> — APPROVE\" first line"
         elif ($r | verdict_ok | not) then "REFUSE: the latest review header is not an exact APPROVE: \($r | first_line)"
         elif ($r | sha7) != ($s.headRefOid[0:7]) and ($s.cleanMerge != true) then "REFUSE: the latest review is for \($r | sha7 | if . == "" then "no commit" else . end), but the head is \($s.headRefOid[0:7]); review again"
         else empty end),
        (if ($s | unchecked) then "REFUSE: the PR body has an unchecked [ ] item" else empty end),
        (if ($s | unchecked | not) and ($s | checked | not) then "REFUSE: the PR body has no acceptance items; add \"- [x]\" items" else empty end),
        (if $r != null and ($r | unchecked) then "REFUSE: the latest review has an unchecked [ ] item" else empty end),
        (if $s.mergeStateStatus == "DIRTY" then "REFUSE: the PR has merge conflicts" else empty end),
        ($s.checks | check_problems($mode)),
        (if ["CLEAN","BEHIND","HAS_HOOKS","UNSTABLE","BLOCKED"] | index($s.mergeStateStatus) | not then "REFUSE: unexpected merge state \($s.mergeStateStatus)" else empty end)
      ] | .[]
    , (if $mode == "strict" and $s.mergeStateStatus == "BEHIND" then "ACTION: update-branch" else empty end)')" || die "cannot parse PR state"
  if grep -q '^REFUSE' <<<"$out"; then
    echo "$out"
    return 1
  fi
  [ -z "$out" ] || echo "$out"
  echo "OK"
}

# Rule: the head H may sit on top of the approved head A when each commit from A
# to H is a merge commit whose first parent is the previous commit, whose second
# parent is reachable from origin/main, and whose tree equals the tree of
# `git merge-tree --write-tree <first> <second>` (no manual edits; the repo
# .gitattributes applies). Usage: clean_merge_chain <repo> <approved-sha7> <head-oid>
# Prints the accepting rule on success. Prints the reason and returns 1 otherwise.
clean_merge_chain() {
  local repo="$1" a7="$2" cur="$3" ref="${MTT_MAIN_REF:-origin/main}" depth=0 p1 p2 extra tree want
  [ -n "$a7" ] || { echo "no approved head"; return 1; }
  while :; do
    case "$cur" in "$a7"*) break ;; esac
    depth=$((depth + 1))
    [ "$depth" -le 10 ] || { echo "more than 10 merge commits on top of the approved head"; return 1; }
    read -r _ p1 p2 extra <<<"$(git -C "$repo" rev-list --parents -n 1 "$cur" 2>/dev/null)" || true
    [ -n "$p2" ] && [ -z "$extra" ] || { echo "commit ${cur:0:7} is not a two-parent merge commit"; return 1; }
    git -C "$repo" merge-base --is-ancestor "$p2" "$ref" 2>/dev/null || { echo "second parent ${p2:0:7} of ${cur:0:7} is not on $ref"; return 1; }
    want="$(git -C "$repo" merge-tree --write-tree "$p1" "$p2" 2>/dev/null)" || { echo "merge of ${p2:0:7} into ${p1:0:7} needs manual resolution"; return 1; }
    want="${want%%$'\n'*}"
    tree="$(git -C "$repo" rev-parse "$cur^{tree}")"
    [ "$tree" = "$want" ] || { echo "merge commit ${cur:0:7} has manual edits (tree differs from the clean merge)"; return 1; }
    cur="$p1"
  done
  [ "$depth" -gt 0 ] || { echo "head is the approved head"; return 1; }
  echo "approved head $a7 + clean merge of main"
}

# Add cleanMerge to the state when the latest review is for an earlier head and
# clean_merge_chain accepts the head. Usage: apply_clean_merge <pr>. Uses STATE_JSON.
apply_clean_merge() {
  local pr="$1" a7 head reason
  a7="$(jq -r -L "$SCRIPT_DIR" 'include "review"; (.reviewAuthors // []) as $allowed | [.comments[] | select(by($allowed) and is_review)] | sort_by(.createdAt) | last | if . != null and verdict_ok then sha7 else "" end' <<<"$STATE_JSON")"
  head="$(jq -r '.headRefOid' <<<"$STATE_JSON")"
  { [ -n "$a7" ] && [ "${head:0:7}" != "$a7" ]; } || return 0
  git -C "$MAIN" fetch -q origin main "pull/$pr/head" 2>/dev/null || { echo "merge: cannot fetch PR head; no clean-merge rule" >&2; return 0; }
  if reason="$(clean_merge_chain "$MAIN" "$a7" "$head")"; then
    echo "merge: $reason"
    STATE_JSON="$(jq '.cleanMerge = true' <<<"$STATE_JSON")"
  else
    echo "merge: clean-merge rule not met: $reason"
  fi
}

# The mode comes from .github/merge-mode on origin/main.
read_mode() {
  local mode="" file="${MTT_MODE_FILE:-}"
  if [ -n "$file" ]; then
    mode="$(cat "$file" 2>/dev/null || true)"
  else
    git -C "$MAIN" fetch -q origin main
    mode="$(git -C "$MAIN" show origin/main:.github/merge-mode 2>/dev/null || true)"
  fi
  mode="${mode//[[:space:]]/}"
  case "$mode" in
    fast | strict) echo "$mode" ;;
    *) die ".github/merge-mode must contain fast or strict (got '$mode')" ;;
  esac
}

fetch_state() {
  local pr="$1" raw
  raw="$(gh pr view "$pr" --json title,state,isDraft,mergeStateStatus,body,author,headRefName,headRefOid,comments,statusCheckRollup)" || die "gh pr view failed"
  jq -L "$SCRIPT_DIR" 'include "required-checks"; include "review"; {
    title, state, isDraft, mergeStateStatus, body, headRefName, headRefOid,
    author: login,
    comments: [.comments[] | {body, createdAt, author: login}],
    checks: normalize_checks
  }' <<<"$raw"
}

# Read fresh PR state. GitHub reports UNKNOWN for a short time after a push or
# comment, so read again (3 reads in total, MTT_RETRY_SLEEP seconds apart).
fetch_state_settled() {
  local pr="$1" i st
  for i in 1 2 3; do
    STATE_JSON="$(fetch_state "$pr")"
    st="$(jq -r '.mergeStateStatus' <<<"$STATE_JSON")"
    [ "$st" = "UNKNOWN" ] || return 0
    [ "$i" = 3 ] || { echo "merge state is UNKNOWN; reading again" >&2; sleep "${MTT_RETRY_SLEEP:-10}"; }
  done
}

# Print the merge commit oid from gh (3 reads, half of MTT_RETRY_SLEEP apart).
# With a bd id, add it to a bd note. A failed bd note only warns.
report_merge() {
  local pr="$1" bd_id="$2" sha="" i
  for i in 1 2 3; do
    sha="$(gh pr view "$pr" --json mergeCommit --jq .mergeCommit.oid)" || { echo "merge: gh pr view failed" >&2; return 1; }
    { [ -n "$sha" ] && [ "$sha" != "null" ]; } && break
    [ "$i" = 3 ] || sleep "$(( ${MTT_RETRY_SLEEP:-10} / 2 ))"
  done
  [ -n "$sha" ] && [ "$sha" != "null" ] || { echo "merge: gh has no merge commit for PR #$pr" >&2; return 1; }
  echo "merge commit: $sha"
  if [ -n "$bd_id" ]; then
    bd update "$bd_id" --append-notes "PR #$pr merged as $sha" || echo "merge: warning: bd note failed" >&2
  fi
}

# The squash body as the merge sends it: the body file, plus the merger trailer
# when it has none. The merge and the vale check both use it, so they see one text.
body_with_trailer() {
  cat "$1"
  if ! grep -qxF "$TRAILER" "$1"; then
    printf '\n%s\n' "$TRAILER"
  fi
}

# The squash message: subject, blank line, body. Usage: squash_message <subject> <body-file>
squash_message() {
  printf '%s\n\n' "$1"
  body_with_trailer "$2"
}

# Refuse on any vale-commit alert in the squash message; a missing vale-commit
# refuses too (fail closed). Usage: vale_gate <subject> <body-file>
vale_gate() {
  command -v vale-commit >/dev/null 2>&1 || { echo "merge: vale-commit is not installed; cannot check the squash message" >&2; return 1; }
  # vale-commit reads VALE_COMMIT_CONFIG from the environment; the gate always uses its own configuration.
  (unset VALE_COMMIT_CONFIG VALE_CONFIG_PATH; squash_message "$1" "$2" | "$SCRIPT_DIR/vale-check.sh" -) || { echo "merge: vale-commit reported alerts in the squash message (--subject and --body-file). Fix them, then run merge.sh again" >&2; return 1; }
}

main_checkout_ff() {
  local branch
  branch="$(git -C "$MAIN" branch --show-current)"
  if [ "$branch" != main ]; then
    echo "merge: warning: main checkout is on '${branch:-detached HEAD}', not main; skipping fast-forward" >&2
    return 0
  fi
  if [ -n "$(git -C "$MAIN" status --porcelain)" ]; then
    echo "merge: warning: main checkout is dirty; skipping fast-forward" >&2
    return 0
  fi
  git -C "$MAIN" fetch origin
  echo "main checkout is behind origin/main by $(git -C "$MAIN" rev-list --count main..origin/main) commits (before)"
  git -C "$MAIN" merge --ff-only origin/main
  echo "main checkout is behind origin/main by $(git -C "$MAIN" rev-list --count main..origin/main) commits (after)"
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
  "$MAIN/scripts/worktree.sh" remove "$name" || echo "warning: worktree $name stays (see above); the merge is done" >&2
}

run() {
  local pr="" subject="" body_file="" dry=0 bd_id=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --subject) subject="${2:?--subject needs a value}"; shift 2 ;;
      --body-file) body_file="${2:?--body-file needs a value}"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      --bd) bd_id="${2:?--bd needs a value}"; shift 2 ;;
      -*) die "unknown option $1" ;;
      *) [ -z "$pr" ] || die "one PR number only"; pr="$1"; shift ;;
    esac
  done
  [[ "$pr" =~ ^[0-9]+$ ]] || die "usage: merge.sh <pr> --subject <s> --body-file <f> [--dry-run] [--bd <id>]"
  [ -n "$subject" ] || die "--subject is required"
  [ -f "$body_file" ] || die "--body-file must be an existing file"

  # The vale result comes first, so a dry run shows it even when decide() refuses.
  local vale_rc=0
  vale_gate "$subject" "$body_file" || vale_rc=$?
  if [ "$vale_rc" -eq 0 ]; then echo "vale-commit: squash message is clean"; fi

  local mode
  mode="$(read_mode)"
  echo "merge mode: $mode"
  fetch_state_settled "$pr"
  local authors
  authors="$("$SCRIPT_DIR/review-authors.sh")" || die "cannot read the allowed review authors"
  STATE_JSON="$(jq --argjson a "$authors" '.reviewAuthors = $a' <<<"$STATE_JSON")"
  apply_clean_merge "$pr"
  local result rc=0
  result="$(decide "$mode" <<<"$STATE_JSON")" || rc=$?
  echo "$result"
  [ "$rc" -eq 0 ] || exit 1
  local branch
  branch="$(jq -r '.headRefName' <<<"$STATE_JSON")"
  local title
  title="$(jq -r '.title' <<<"$STATE_JSON")"
  [ "$subject" = "$title" ] || die "--subject must equal the PR title (GitVersion reads the squash subject; pr-title checks the title). Run: gh pr edit $pr --title \"$subject\" ; wait for pr-title to pass ; run merge.sh again. Current PR title: $title"

  [ "$vale_rc" -eq 0 ] || exit 1

  if [ "$dry" = 1 ]; then
    echo "dry run: would merge PR #$pr (branch $branch) with subject: $subject"
    exit 0
  fi

  if grep -q "ACTION: update-branch" <<<"$result"; then
    gh pr update-branch "$pr"
    die "branch was behind main and is updated; strict mode: the head commit changed, so the review no longer binds. Get a fresh review of the new head, then run merge.sh again"
  fi
  local oid
  oid="$(jq -r '.headRefOid' <<<"$STATE_JSON")"
  MERGE_BODY_TMP="$(mktemp "${TMPDIR:-/tmp}/merge-body.XXXXXX")"
  trap 'rm -f "$MERGE_BODY_TMP"' EXIT
  body_with_trailer "$body_file" >"$MERGE_BODY_TMP"
  gh pr merge "$pr" --auto --squash --delete-branch --match-head-commit "$oid" --subject "$subject" --body-file "$MERGE_BODY_TMP"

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
  local rc_report=0
  report_merge "$pr" "$bd_id" || rc_report=$?
  main_checkout_ff
  remove_pr_worktree "$branch"
  return "$rc_report"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  run "$@"
  exit $?
fi
