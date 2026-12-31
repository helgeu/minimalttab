#!/usr/bin/env bash
# Close a beads issue and record its three-line step check.
# Usage: close.sh <id> --reason <r> --went-wrong <t> --slowed <t> --change <t>
#                [--retro <path-or-url>] [--dry-run]
# Write "nothing" for an answer that has no content. The entry goes to
# docs/retros/<epic-id>.md in the fixed worktree .worktrees/retros, on branch
# docs/retros-<epic-id>. The script commits it (Agent-Role: orchestrator),
# pushes, and opens a draft PR per epic when none is open. The epic retro
# merges that PR. The calling checkout stays clean. When all three answers are
# "nothing", the script writes no entry. An issue with label `process` and a
# title that starts with "Incident:" needs --retro <path>: a file under
# docs/retros/ that exists and contains the issue id.
# --dry-run prints the git and gh commands and changes nothing.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/retro-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/retro-lib.sh"

usage() {
  echo "usage: close.sh <id> --reason <r> --went-wrong <t> --slowed <t> --change <t> [--retro <path-or-url>] [--dry-run]" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
id="$1"
shift
reason="" wrong="" slowed="" change="" retro="" dry=0
have_wrong=0 have_slowed=0 have_change=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --reason) reason="${2:?--reason needs a value}"; shift 2 ;;
    --went-wrong) wrong="${2:?--went-wrong needs a value}"; have_wrong=1; shift 2 ;;
    --slowed) slowed="${2:?--slowed needs a value}"; have_slowed=1; shift 2 ;;
    --change) change="${2:?--change needs a value}"; have_change=1; shift 2 ;;
    --retro) retro="${2:?--retro needs a value}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$reason" ] || { echo "close: --reason is required" >&2; exit 2; }
if [ "$have_wrong$have_slowed$have_change" != "111" ]; then
  echo "close: give all of --went-wrong, --slowed and --change. Write \"nothing\" for no content." >&2
  exit 2
fi

MAIN="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
RETROS_DIR="$MAIN/.worktrees/retros"

# Print the command in a dry run; run it otherwise.
run() {
  if [ "$dry" = 1 ]; then
    echo "+ $*"
  else
    "$@"
  fi
}

find_retro_file() {
  local base
  for base in "$RETROS_DIR" "$MAIN"; do
    if retro_links_id "$base/$1" "$id"; then
      return 0
    fi
  done
  return 1
}

check_incident_retro() {
  if [ -z "$retro" ]; then
    echo "close: $id is an incident issue. Write the retro first, then pass --retro docs/retros/<file>.md." >&2
    exit 1
  fi
  retro_path_ok "$retro" || { echo "close: --retro must be a path under docs/retros/ (got: $retro)." >&2; exit 1; }
  find_retro_file "$retro" || {
    echo "close: $retro does not exist in .worktrees/retros or the main checkout, or it does not contain $id." >&2
    exit 1
  }
}

branch_exists_remote() {
  git -C "$MAIN" show-ref --verify --quiet "refs/remotes/origin/$1"
}

# Decide what to do with the retros branch after a squash merge. Sets
# STALE_MODE: "" (keep as is), "reset" (every local commit is in a merged PR:
# restart from origin/main) or "rebase" (later commits exist: replay them onto
# origin/main). STALE_HEAD is the newest merged PR head (by mergedAt) that the
# rebase starts after.
# Stops when it cannot keep every commit.
STALE_MODE="" STALE_HEAD=""
plan_stale_retros_branch() {
  local branch="$1" local_ref="refs/heads/$1" remote_ref="refs/remotes/origin/$1" tip heads h
  STALE_MODE="" STALE_HEAD=""
  if git -C "$MAIN" show-ref --verify --quiet "$local_ref"; then
    tip="$local_ref"
  elif git -C "$MAIN" show-ref --verify --quiet "$remote_ref"; then
    tip="$remote_ref"
  else
    return 0
  fi
  [ -z "$(gh pr list --head "$branch" --state open --json number -q '.[].number')" ] || return 0
  heads="$(gh pr list --head "$branch" --state merged --json headRefOid,mergedAt -q 'sort_by(.mergedAt) | .[].headRefOid')"
  [ -n "$heads" ] || return 0
  for h in $heads; do
    git -C "$MAIN" cat-file -e "$h^{commit}" 2>/dev/null || git -C "$MAIN" fetch --quiet origin "$h" 2>/dev/null || continue
    if git -C "$MAIN" merge-base --is-ancestor "$tip" "$h"; then
      STALE_MODE=reset
      break
    fi
    if git -C "$MAIN" merge-base --is-ancestor "$h" "$tip"; then
      STALE_MODE=rebase
      STALE_HEAD="$h"
    fi
  done
  if [ -z "$STALE_MODE" ]; then
    echo "close: $branch has commits that no merged PR contains. Not resetting it. Inspect it in $RETROS_DIR." >&2
    exit 1
  fi
  if [ "$tip" = "$local_ref" ] && git -C "$MAIN" show-ref --verify --quiet "$remote_ref" \
    && ! git -C "$MAIN" merge-base --is-ancestor "$remote_ref" "$local_ref"; then
    echo "close: origin/$branch has commits that the local $branch lacks. Not resetting it. Inspect it first." >&2
    exit 1
  fi
}

# Apply STALE_MODE. STALE_RESET=1 means the history changed, so the push replaces the remote branch.
STALE_RESET=0
reset_stale_retros_branch() {
  local branch="$1"
  git -C "$MAIN" fetch --quiet --prune origin
  plan_stale_retros_branch "$branch"
  [ -n "$STALE_MODE" ] || return 0
  STALE_RESET=1
  if [ "$dry" = 1 ]; then
    echo "+ (PR of $branch is merged: $STALE_MODE $branch onto origin/main)"
    return 0
  fi
  if [ ! -d "$RETROS_DIR" ]; then
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch"; then
      git -C "$MAIN" worktree add --quiet "$RETROS_DIR" "$branch"
    else
      git -C "$MAIN" worktree add --quiet -b "$branch" "$RETROS_DIR" "origin/$branch"
    fi
  fi
  [ -z "$(git -C "$RETROS_DIR" status --porcelain)" ] || { echo "close: $RETROS_DIR has uncommitted changes. Commit or discard them first." >&2; exit 1; }
  git -C "$RETROS_DIR" switch --quiet "$branch"
  if [ "$STALE_MODE" = reset ]; then
    git -C "$RETROS_DIR" reset --quiet --hard origin/main
  elif ! git -C "$RETROS_DIR" rebase --quiet --onto origin/main "$STALE_HEAD"; then
    git -C "$RETROS_DIR" rebase --abort || true
    echo "close: cannot replay the later commits of $branch onto origin/main. Resolve it by hand in $RETROS_DIR." >&2
    exit 1
  fi
}

ensure_retros_worktree() {
  local branch="$1" current
  reset_stale_retros_branch "$branch"
  if [ ! -d "$RETROS_DIR" ]; then
    run "$ROOT/scripts/worktree.sh" create retros "$branch"
    if [ "$dry" = 0 ] && [ "$STALE_RESET" = 0 ] && branch_exists_remote "$branch"; then
      git -C "$RETROS_DIR" rebase "origin/$branch"
    fi
    return 0
  fi
  [ "$dry" = 1 ] && { echo "+ (reuse $RETROS_DIR; switch to $branch if needed)"; return 0; }
  [ -z "$(git -C "$RETROS_DIR" status --porcelain)" ] || { echo "close: $RETROS_DIR has uncommitted changes. Commit or discard them first." >&2; exit 1; }
  current="$(git -C "$RETROS_DIR" symbolic-ref --short HEAD)"
  if [ "$current" != "$branch" ]; then
    if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch"; then
      git -C "$RETROS_DIR" switch "$branch"
    elif branch_exists_remote "$branch"; then
      git -C "$RETROS_DIR" switch -c "$branch" "origin/$branch"
    else
      git -C "$RETROS_DIR" switch -c "$branch" origin/main
    fi
  fi
  if [ "$STALE_RESET" = 0 ] && branch_exists_remote "$branch"; then
    git -C "$RETROS_DIR" pull --rebase --quiet origin "$branch"
  fi
}

commit_and_publish() {
  local file="$1" branch="$2" epic="$3" body
  body="Step checks for closed issues of $epic, written by scripts/close.sh. The epic retro reviews and merges this PR.

- [x] step check for $id recorded in $file"
  run git -C "$RETROS_DIR" add "$file"
  run git -C "$RETROS_DIR" commit \
    -m "docs: add step check for $id" \
    -m "Each closed issue needs a recorded step check. The epic retro reviews this file." \
    --trailer "Refs: $id" --trailer "Agent-Role: orchestrator"
  if [ "$STALE_RESET" = 1 ]; then
    run git -C "$RETROS_DIR" push -u --force-with-lease origin "$branch"
  else
    run git -C "$RETROS_DIR" push -u origin "$branch"
  fi
  if [ "$dry" = 1 ]; then
    echo "+ gh pr list --head $branch --state open  # when none: gh pr create --draft --head $branch --title \"docs: step checks for $epic\" --body \"$body\""
  elif [ -z "$(gh pr list --head "$branch" --state open --json number -q '.[].number')" ]; then
    gh pr create --draft --head "$branch" --title "docs: step checks for $epic" \
      --body "$body"
  fi
}

cd "$ROOT"
json="$(bd show "$id" --json)"
if issue_requires_retro "$json"; then
  check_incident_retro
fi

epic="$(issue_parent "$json")"
file="docs/retros/$epic.md"
branch="docs/retros-$epic"
if step_check_empty "$wrong" "$slowed" "$change" && [ -z "$retro" ]; then
  step "step check: nothing to record"
else
  entry="$(format_step_check "$(date +%F)" "$id" "$(issue_title "$json")" "$wrong" "$slowed" "$change" "$retro")"
  step "step check for $id -> $file on $branch"
  printf '%s\n' "$entry"
  ensure_retros_worktree "$branch"
  if [ "$dry" = 0 ]; then
    mkdir -p "$(dirname "$RETROS_DIR/$file")"
    [ -f "$RETROS_DIR/$file" ] || retro_file_header "$epic" >"$RETROS_DIR/$file"
    printf '%s\n' "$entry" >>"$RETROS_DIR/$file"
  fi
  commit_and_publish "$file" "$branch" "$epic"
fi

if [ "$dry" = 1 ]; then
  step "dry run: would run bd close $id"
else
  bd close "$id" --reason "$reason"
fi
