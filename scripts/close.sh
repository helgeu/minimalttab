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

# True when a PR of this branch was merged and no PR is open. The local branch
# then holds merged (squashed) commits and must restart from origin/main.
retros_branch_is_stale() {
  local branch="$1"
  git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch" || return 1
  [ -z "$(gh pr list --head "$branch" --state open --json number -q '.[].number')" ] || return 1
  [ -n "$(gh pr list --head "$branch" --state merged --json number -q '.[].number')" ]
}

# Sets STALE_RESET=1 when the branch restarted, so the push replaces the old remote branch.
STALE_RESET=0
reset_stale_retros_branch() {
  local branch="$1"
  [ "$dry" = 0 ] || { echo "+ (when the PR of $branch is merged and none is open: restart $branch from origin/main)"; return 0; }
  git -C "$MAIN" fetch --quiet --prune origin
  retros_branch_is_stale "$branch" || return 0
  STALE_RESET=1
  if [ -d "$RETROS_DIR" ]; then
    [ -z "$(git -C "$RETROS_DIR" status --porcelain)" ] || { echo "close: $RETROS_DIR has uncommitted changes. Commit or discard them first." >&2; exit 1; }
    git -C "$RETROS_DIR" switch --quiet "$branch"
    git -C "$RETROS_DIR" reset --quiet --hard origin/main
  else
    git -C "$MAIN" branch -D "$branch" >/dev/null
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
  local file="$1" branch="$2" epic="$3"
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
    echo "+ gh pr list --head $branch --state open  # when none: gh pr create --draft --head $branch --title \"docs: step checks for $epic\""
  elif [ -z "$(gh pr list --head "$branch" --state open --json number -q '.[].number')" ]; then
    gh pr create --draft --head "$branch" --title "docs: step checks for $epic" \
      --body "Step checks for closed issues of $epic, written by scripts/close.sh. The epic retro reviews and merges this PR."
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
