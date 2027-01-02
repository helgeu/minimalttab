#!/usr/bin/env bash
# checkout_root_problem and require_checkout_root: a copy of the tree is refused; the main
# checkout and a worktree in .worktrees are accepted. The e2e and run scripts refuse a copy.
# Run: scripts/tests/checkout-root.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL="$(cd "$HERE/../.." && pwd)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export TMPDIR="$tmp/scratch"
mkdir -p "$TMPDIR"
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
main="$tmp/main"
git init -q -b main "$main"
mkdir "$main/scripts"
for f in lib.sh e2e.sh run.sh stop.sh fixture.sh e2e-verdict.sh; do cp "$REAL/scripts/$f" "$main/scripts/"; done
git -C "$main" add -A
git -C "$main" -c commit.gpgsign=false commit -q -m init
git -C "$main" worktree add -q "$main/.worktrees/good" -b good
git -C "$main" worktree add -q "$tmp/elsewhere" -b far
cp -R "$main" "$TMPDIR/copy"
mkdir "$tmp/nogit"
cp -R "$main/scripts" "$tmp/nogit/scripts"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
has() {
  case "$1" in *"$2"*) echo "ok: $3" ;; *) echo "FAIL: $3: '$2' not in '$1'" >&2; fails=$((fails + 1)) ;; esac
}

check "$(checkout_root_problem "$main")" "" "main checkout is accepted"
check "$(checkout_root_problem "$main/.worktrees/good")" "" "worktree in .worktrees is accepted"
has "$(checkout_root_problem "$tmp/elsewhere")" "outside the .worktrees folder" "worktree elsewhere is refused"
has "$(checkout_root_problem "$TMPDIR/copy")" "scratch folder" "copy with .git inside the scratch folder is refused"
has "$(checkout_root_problem "$TMPDIR/copy/.worktrees/good")" "scratch folder" "copy of a worktree inside the scratch folder is refused"
has "$(checkout_root_problem "$tmp/nogit")" "not the top folder of a git checkout" "copy without .git is refused"
has "$(checkout_root_problem "$main/scripts")" "not the top folder of a git checkout" "a sub folder is refused"
check "$(require_checkout_root >/dev/null 2>&1 && echo ok || echo refused)" "ok" "this checkout is accepted"

# The scripts refuse from a copy (exit 6, before they take the lock or touch a process).
for s in e2e run stop fixture; do
  rc=0
  out="$("$TMPDIR/copy/scripts/$s.sh" pid 2>&1)" || rc=$?
  check "$rc" "6" "$s.sh refuses from a copy"
  has "$out" "refused:" "$s.sh names the refusal"
  rc=0
  "$tmp/nogit/scripts/$s.sh" pid >/dev/null 2>&1 || rc=$?
  check "$rc" "6" "$s.sh refuses from a copy without .git"
done
rc=0
out="$("$main/scripts/fixture.sh" pid 2>&1)" || rc=$?
check "$rc" "0" "fixture.sh pid runs from the main checkout"
check "$out" "" "fixture.sh pid prints nothing when no fixture runs"
[ "$fails" -eq 0 ]
