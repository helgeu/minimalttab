#!/usr/bin/env bash
# Create or remove a worktree under .worktrees/<name>. One worktree per branch.
# Usage: worktree.sh create <name> [branch]   (branch default: <name>)
#        worktree.sh remove <name>
# Never uses -f. Branches from origin/main. Copies Local.xcconfig.
set -euo pipefail
MAIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# From inside a worktree, use the main checkout.
MAIN="$(cd "$(git -C "$MAIN" rev-parse --git-common-dir)/.." && pwd)"

die() { echo "worktree: $*" >&2; exit 1; }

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

create() {
  local name="${1:-}" branch dir
  valid_name "$name"
  branch="${2:-$name}"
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

remove() {
  local name="${1:-}" dir
  valid_name "$name"
  dir="$MAIN/.worktrees/$name"
  [ -d "$dir" ] || die "$dir does not exist"
  git -C "$MAIN" worktree remove "$dir"
  echo "removed $dir (the branch stays; delete it with git branch -d)"
}

case "${1:-}" in
  create) shift; create "$@" ;;
  remove) shift; remove "$@" ;;
  *) echo "usage: worktree.sh create <name> [branch] | remove <name>" >&2; exit 2 ;;
esac
