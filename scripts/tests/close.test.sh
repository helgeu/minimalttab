#!/usr/bin/env bash
# Tests for the retros branch reset in scripts/close.sh, in a temp git repo with bd and gh stubbed.
# Run: scripts/tests/close.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SRC="$(cd "$HERE/.." && pwd)"
T="$(mktemp -d "${TMPDIR:-/tmp}/close-test.XXXXXX")"
trap 'rm -rf "$T"' EXIT

fails=0
eq() { [ "$1" = "$2" ] || { echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); }; }

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/repo" 2>/dev/null
mkdir "$T/repo/scripts"
cp "$SRC/close.sh" "$SRC/lib.sh" "$SRC/retro-lib.sh" "$SRC/worktree.sh" "$T/repo/scripts/"
echo x >"$T/repo/README"
git -C "$T/repo" add -A
git -C "$T/repo" commit -q -m init
git -C "$T/repo" push -q

mkdir "$T/bin"
cat >"$T/bin/bd" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = show ]; then
  printf '[{"id":"%s","title":"Task %s","labels":[],"dependencies":[{"id":"mtt-e","dependency_type":"parent-child"}]}]\n' "$2" "$2"
fi
STUB
cat >"$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
# gh pr list --head B --state S ...: prints a PR number when $GH_STATE_FILE names S.
state=""
while [ "$#" -gt 0 ]; do
  [ "$1" = --state ] && state="$2"
  shift
done
[ "$state" = "$(cat "$GH_STATE_FILE")" ] && echo 1
exit 0
STUB
chmod +x "$T/bin/bd" "$T/bin/gh"
export PATH="$T/bin:$PATH" GH_STATE_FILE="$T/gh-state"

close() {
  (cd "$T/repo" && scripts/close.sh "$1" --reason finished --went-wrong "w $1" --slowed nothing --change nothing >/dev/null)
}

echo open >"$GH_STATE_FILE"
close t-1
RETROS="$T/repo/.worktrees/retros"
eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" 1 "first entry commit"

# Simulate a squash merge of the first entry into main. The PR is now merged.
git clone -q "$T/origin.git" "$T/squash" 2>/dev/null
git -C "$T/squash" checkout -q origin/docs/retros-mtt-e -- docs/retros/mtt-e.md
git -C "$T/squash" commit -q -m "docs: squash of step checks (#1)"
git -C "$T/squash" push -q
echo merged >"$GH_STATE_FILE"

close t-2
git -C "$T/repo" fetch -q origin
eq "$(git -C "$RETROS" rev-parse HEAD~1)" "$(git -C "$RETROS" rev-parse origin/main)" "branch sits on origin/main"
eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" 1 "one new commit"
eq "$(git -C "$RETROS" diff origin/main HEAD | grep -c '^+## ' || true)" 1 "one new entry"
git -C "$RETROS" diff origin/main HEAD | grep -q 't-2' || { echo "FAIL: new entry missing" >&2; fails=$((fails + 1)); }
eq "$(git -C "$T/origin.git" rev-parse docs/retros-mtt-e)" "$(git -C "$RETROS" rev-parse HEAD)" "remote branch replaced"

# Worktree gone, stale local branch left: the script recreates the branch.
git -C "$T/repo" worktree remove "$RETROS"
git -C "$T/squash" fetch -q
git -C "$T/squash" merge -q --ff-only origin/docs/retros-mtt-e
git -C "$T/squash" push -q
close t-3
git -C "$T/repo" fetch -q origin
eq "$(git -C "$RETROS" rev-list --count origin/main..HEAD)" 1 "recreated branch has one commit"

if [ "$fails" -gt 0 ]; then echo "$fails failure(s)" >&2; exit 1; fi
echo "ok: close.test.sh"
