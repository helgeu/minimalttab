#!/usr/bin/env bash
# Tests for the retros branch restart in scripts/close.sh, in temp git repos with bd and gh stubbed.
# Run: scripts/tests/close.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/close-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

fails=0
eq() { [ "$1" = "$2" ] || { echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); }; }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir "$T/bin"
cat >"$T/bin/bd" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = show ]; then
  printf '[{"id":"%s","title":"Task %s","labels":[],"dependencies":[{"id":"mtt-e","dependency_type":"parent-child"}]}]\n' "$2" "$2"
fi
STUB
cat >"$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
# gh pr list --head B --state S --json F -q Q: $GH_STATE_FILE holds "open" or
# "merged <sha> <sha>..." (oldest merge first). Merged PRs list newest first, like gh.
state="" q=""
while [ "$#" -gt 0 ]; do
  [ "$1" = --state ] && state="$2"
  [ "$1" = -q ] && q="$2"
  shift
done
read -r cur shas <"$GH_STATE_FILE"
[ "$state" = "$cur" ] || exit 0
if [ "$state" = merged ]; then
  n=0
  json=""
  for s in $shas; do
    n=$((n + 1))
    json="{\"headRefOid\":\"$s\",\"mergedAt\":\"2026-01-0${n}T00:00:00Z\"},$json"
  done
  echo "[${json%,}]" | jq -r "$q"
else
  echo 1
fi
exit 0
STUB
chmod +x "$T/bin/bd" "$T/bin/gh"
export PATH="$T/bin:$PATH" GH_STATE_FILE="$T/gh-state"

# new_env <name>: bare origin, main clone with the scripts, one step check (t-1) on the retros branch.
new_env() {
  E="$T/$1"
  mkdir "$E"
  git init -q --bare -b main "$E/origin.git"
  git clone -q "$E/origin.git" "$E/repo" 2>/dev/null
  mkdir "$E/repo/scripts"
  cp "$SRC/close.sh" "$SRC/lib.sh" "$SRC/retro-lib.sh" "$SRC/worktree.sh" "$SRC/commit-types.txt" "$E/repo/scripts/"
  echo x >"$E/repo/README"
  git -C "$E/repo" add -A
  git -C "$E/repo" commit -q -m init
  git -C "$E/repo" push -q
  RETROS="$E/repo/.worktrees/retros"
  echo open >"$GH_STATE_FILE"
  close t-1
}

close() {
  (cd "$E/repo" && scripts/close.sh "$1" --reason finished --went-wrong "w $1" --slowed nothing --change nothing >/dev/null 2>&1)
}

# squash_merge: put the branch file on main in one new commit. The PR is then merged.
squash_merge() {
  local head
  head="$(git -C "$RETROS" rev-parse HEAD)"
  git clone -q "$E/origin.git" "$E/squash" 2>/dev/null
  git -C "$E/squash" checkout -q "$head" -- docs/retros/mtt-e.md
  git -C "$E/squash" commit -q -m "docs: squash of step checks (#1)"
  git -C "$E/squash" push -q
  echo "merged $head" >"$GH_STATE_FILE"
}

# squash_merge_again: a second PR merges. The newest merged head is the branch head now.
squash_merge_again() {
  local head
  head="$(git -C "$RETROS" rev-parse HEAD)"
  git -C "$E/squash" pull -q --ff-only
  git -C "$E/squash" fetch -q "$E/repo" "$head"
  git -C "$E/squash" checkout -q "$head" -- docs/retros/mtt-e.md
  git -C "$E/squash" commit -q -m "docs: second squash (#2)"
  git -C "$E/squash" push -q
  echo "$(cat "$GH_STATE_FILE") $head" >"$GH_STATE_FILE"
}

close_rc() {
  (cd "$E/repo" && scripts/close.sh "$1" --reason finished --went-wrong "w $1" --slowed nothing --change nothing >"$E/out" 2>&1)
}

# extra_commit: a step check that lands after the merge.
extra_commit() {
  echo "## extra-entry" >>"$RETROS/docs/retros/mtt-e.md"
  git -C "$RETROS" commit -q -am "docs: later step check"
}

expect_on_main() { # <label> <commits-over-main> <text>...
  local label="$1" n="$2" diff
  shift 2
  git -C "$E/repo" fetch -q origin
  eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" "$n" "$label: commits over origin/main"
  diff="$(git -C "$RETROS" diff origin/main HEAD)"
  for text in "$@"; do
    grep -q -- "$text" <<<"$diff" || { echo "FAIL: $label: missing $text" >&2; fails=$((fails + 1)); }
  done
  eq "$(git -C "$RETROS" merge-base HEAD origin/main)" "$(git -C "$RETROS" rev-parse origin/main)" "$label: based on origin/main"
  grep -q '^+.*t-1' <<<"$diff" && { echo "FAIL: $label: merged entry stacked again" >&2; fails=$((fails + 1)); }
  return 0
}

new_env reset
eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" 1 "first entry commit"
squash_merge
close t-2
expect_on_main "squash merge" 1 "t-2"
eq "$(git -C "$E/origin.git" rev-parse docs/retros-mtt-e)" "$(git -C "$RETROS" rev-parse HEAD)" "remote branch replaced"

new_env unpushed
squash_merge
extra_commit
close t-2
expect_on_main "unpushed later commit" 2 "extra-entry" "t-2"

new_env pushed
squash_merge
extra_commit
git -C "$RETROS" push -q
close t-2
expect_on_main "pushed later commit" 2 "extra-entry" "t-2"
eq "$(git -C "$E/origin.git" rev-parse docs/retros-mtt-e)" "$(git -C "$RETROS" rev-parse HEAD)" "remote has later commit"

new_env remote_only
squash_merge
git -C "$E/repo" worktree remove "$RETROS"
git -C "$E/repo" branch -D docs/retros-mtt-e >/dev/null
close t-2
expect_on_main "remote branch only" 1 "t-2"

new_env local_only
squash_merge
git -C "$E/repo" worktree remove "$RETROS"
close t-2
expect_on_main "worktree gone" 1 "t-2"

new_env newest
squash_merge
echo mid >"$RETROS/mid.txt"
echo "## mid-entry" >>"$RETROS/docs/retros/mtt-e.md"
git -C "$RETROS" add mid.txt docs
git -C "$RETROS" commit -q -m "docs: middle commit"
squash_merge_again
echo "## later-entry" >>"$RETROS/docs/retros/mtt-e.md"
git -C "$RETROS" commit -q -am "docs: after second merge"
close t-2
expect_on_main "two merged PRs" 2 "later-entry" "t-2"
git -C "$RETROS" diff origin/main HEAD | grep -q '^+mid' && { echo "FAIL: older merged head used" >&2; fails=$((fails + 1)); }

new_env conflict
squash_merge
extra_commit
git clone -q "$E/origin.git" "$E/other" 2>/dev/null
echo "## main-edit" >>"$E/other/docs/retros/mtt-e.md"
git -C "$E/other" commit -q -am "docs: other edit"
git -C "$E/other" push -q
before="$(git -C "$RETROS" rev-parse HEAD)"
rc=0
close_rc t-2 || rc=$?
eq "$([ "$rc" -ne 0 ] && echo stop)" stop "conflict: stops"
grep -q 'cannot replay' "$E/out" || { echo "FAIL: conflict: no message" >&2; fails=$((fails + 1)); }
eq "$(git -C "$RETROS" rev-parse HEAD)" "$before" "conflict: branch not reset"
[ ! -d "$(git -C "$RETROS" rev-parse --git-path rebase-merge)" ] || { echo "FAIL: conflict: rebase not aborted" >&2; fails=$((fails + 1)); }

new_env diverged
squash_merge
git clone -q "$E/origin.git" "$E/other" 2>/dev/null
git -C "$E/other" switch -q docs/retros-mtt-e
echo "## remote-entry" >>"$E/other/docs/retros/mtt-e.md"
git -C "$E/other" commit -q -am "docs: remote only"
git -C "$E/other" push -q
before="$(git -C "$RETROS" rev-parse HEAD)"
rc=0
close_rc t-2 || rc=$?
eq "$([ "$rc" -ne 0 ] && echo stop)" stop "diverged: stops"
grep -q 'lacks' "$E/out" || { echo "FAIL: diverged: no message" >&2; fails=$((fails + 1)); }
eq "$(git -C "$RETROS" rev-parse HEAD)" "$before" "diverged: branch not reset"

new_env dry
squash_merge
extra_commit
out="$(cd "$E/repo" && scripts/close.sh t-2 --reason finished --went-wrong "w" --slowed nothing --change nothing --dry-run 2>&1)"
grep -q 'push -u --force-with-lease' <<<"$out" || { echo "FAIL: dry run hides the force push" >&2; fails=$((fails + 1)); }
grep -q -- '- \[x\] step check for t-2 recorded in docs/retros/' <<<"$out" || { echo "FAIL: PR body has no checked step-check item" >&2; fails=$((fails + 1)); }
eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" 2 "dry run changes nothing"

if [ "$fails" -gt 0 ]; then echo "$fails failure(s)" >&2; exit 1; fi
echo "ok: close.test.sh"
