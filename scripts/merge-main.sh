#!/usr/bin/env bash
# Merge origin/main into a PR branch and push it (no force).
# Usage: merge-main.sh <pr>
# Works in a temporary detached worktree. Refuses when the merge needs manual
# resolution. merge.sh accepts the result without a new review when the merge
# is clean (AGENTS.md "Merge gate").
# Env: MTT_REPO (repo to use, default: the main checkout).
set -euo pipefail

MAIN="${MTT_REPO:-}"
if [ -z "$MAIN" ]; then
  MAIN="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
  MAIN="$(cd "$(git -C "$MAIN" rev-parse --git-common-dir)/.." && pwd)"
fi

die() { echo "merge-main: $*" >&2; exit 1; }

pr="${1:-}"
[[ "$pr" =~ ^[0-9]+$ ]] || die "usage: merge-main.sh <pr>"
branch="$(gh pr view "$pr" --json headRefName --jq .headRefName)" || die "gh pr view failed"
[ -n "$branch" ] || die "no head branch for PR #$pr"

git -C "$MAIN" fetch -q origin main "$branch"
tmp="$(mktemp -d)"
wt="$tmp/wt"
cleanup() {
  git -C "$MAIN" worktree remove --force "$wt" >/dev/null 2>&1 || true
  rm -rf "$tmp"
}
trap cleanup EXIT
git -C "$MAIN" worktree add -q --detach "$wt" "origin/$branch"
before="$(git -C "$wt" rev-parse HEAD)"
if git -C "$wt" merge-base --is-ancestor origin/main HEAD; then
  echo "merge-main: PR #$pr already contains origin/main"
  exit 0
fi
if ! git -C "$wt" merge --no-edit -q -m "Merge origin/main into $branch" -m "Agent-Role: merger" origin/main; then
  git -C "$wt" merge --abort 2>/dev/null || true
  die "merge needs manual resolution; nothing pushed"
fi
git -C "$wt" push origin "HEAD:refs/heads/$branch"
echo "merge-main: pushed $(git -C "$wt" rev-parse --short HEAD) (was $(git -C "$MAIN" rev-parse --short "$before")) to $branch"
