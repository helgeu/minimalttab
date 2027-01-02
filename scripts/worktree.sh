#!/usr/bin/env bash
# Create or remove a worktree under .worktrees/<name>. One worktree per branch.
# Usage: worktree.sh create <type>/<name>   (implementers; branch = <type>/<name>)
#        A branch needs a type prefix: <type>/<rest>, as in fix/x. The folder name
#        replaces "/" with "-" (fix/x -> .worktrees/fix-x); the branch keeps the "/".
#        worktree.sh create <name> --detach <sha>   (reviewers; no local branch)
#        worktree.sh create <name> <branch>   (a fixed folder with a named branch, for example retros)
#        worktree.sh remove <name>
# Never uses -f. Branches from origin/main. Copies Local.xcconfig.
# remove refuses while a process runs from the folder (its scripts must stop it first).
set -euo pipefail
MAIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# From inside a worktree, use the main checkout.
MAIN="$(cd "$(git -C "$MAIN" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"

die() { echo "worktree: $*" >&2; exit 1; }

TYPES_FILE="$(dirname "${BASH_SOURCE[0]}")/commit-types.txt"
[ -f "$TYPES_FILE" ] || die "commit type list '$TYPES_FILE' is missing"
TYPES="$(paste -sd'|' "$TYPES_FILE")"
readonly TYPES

valid_name() {
  case "$1" in
    "" | . | .. | */* | -* | *[!A-Za-z0-9._-]*) die "invalid name '$1' (use letters, digits, . _ -)" ;;
  esac
}

checked_out() {
  local list
  list="$(git -C "$MAIN" worktree list --porcelain)"
  grep -Fxq "branch refs/heads/$1" <<<"$list"
}

create_detached() {
  local name="$1" sha="${2:-}" dir
  [ -n "$sha" ] || die "--detach needs a commit sha"
  dir="$MAIN/.worktrees/$name"
  [ ! -e "$dir" ] || die "$dir exists"
  git -C "$MAIN" fetch origin
  git -C "$MAIN" cat-file -e "$sha^{commit}" 2>/dev/null || die "commit '$sha' not found"
  mkdir -p "$MAIN/.worktrees"
  git -C "$MAIN" worktree add --detach "$dir" "$sha"
  if [ -f "$MAIN/Local.xcconfig" ]; then cp "$MAIN/Local.xcconfig" "$dir/Local.xcconfig"; fi
  echo "created $dir detached at $sha (no branch)"
}

create() {
  local arg="${1:-}" name branch dir
  name="${arg//\//-}"
  valid_name "$name"
  if [ "${2:-}" = "--detach" ]; then
    [ "$#" -eq 3 ] || die "usage: create <name> --detach <sha>"
    create_detached "$name" "$3"
    return
  fi
  branch="${2:-$arg}"
  [[ "$branch" =~ ^(${TYPES})/.+ ]] ||
    die "branch '$branch' has no type prefix. Use <type>/<name> with type one of: ${TYPES//|/ } (or --detach <sha> for a review worktree)"
  git -C "$MAIN" check-ref-format --branch "$branch" >/dev/null || die "invalid branch '$branch'"
  dir="$MAIN/.worktrees/$name"
  [ ! -e "$dir" ] || die "$dir exists"
  if checked_out "$branch"; then die "branch '$branch' is already checked out in a worktree"; fi
  if git -C "$MAIN" show-ref --verify --quiet "refs/heads/$branch"; then
    die "branch '$branch' exists; use a new branch name"
  fi
  git -C "$MAIN" fetch origin
  mkdir -p "$MAIN/.worktrees"
  git -C "$MAIN" worktree add "$dir" -b "$branch" origin/main
  if [ -f "$MAIN/Local.xcconfig" ]; then cp "$MAIN/Local.xcconfig" "$dir/Local.xcconfig"; fi
  echo "created $dir on branch $branch"
}

# PIDs of running processes whose executable lies inside <dir>.
running_from() {
  local dir pid comm
  dir="$(cd "$1" && pwd -P)"
  ps -axo pid=,comm= | while read -r pid comm; do
    case "$comm" in "$dir"/*) echo "$pid" ;; esac
  done
}

remove() {
  local name="${1:-}" dir pids
  valid_name "$name"
  dir="$MAIN/.worktrees/$name"
  [ -d "$dir" ] || die "$dir does not exist"
  pids="$(running_from "$dir" | tr '\n' ' ')"
  [ -z "$pids" ] || die "not removing $dir: process(es) run from it (pid ${pids% }). Stop them first with scripts/stop.sh and scripts/fixture.sh quit from that worktree"
  local detached=0
  if [ -z "$(git -C "$dir" symbolic-ref -q HEAD || true)" ]; then detached=1; fi
  git -C "$MAIN" worktree remove "$dir"
  git -C "$MAIN" worktree prune
  if [ "$detached" -eq 1 ]; then
    echo "removed $dir (detached; no branch to delete)"
  else
    echo "removed $dir (the branch stays; delete it with git branch -d)"
  fi
}

case "${1:-}" in
  create) shift; create "$@" ;;
  remove) shift; remove "$@" ;;
  *) echo "usage: worktree.sh create <type>/<name> | create <name> --detach <sha> | remove <name>" >&2; exit 2 ;;
esac
