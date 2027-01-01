#!/usr/bin/env bash
# Tests for scripts/close.sh in a temp git repo with bd and gh stubbed.
# It closes the bead and writes no step check (owner, 2027-01-01).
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
# bd show prints the issue in $ISSUE_JSON; every other call goes to $BD_LOG.
cat >"$T/bin/bd" <<'STUB'
#!/usr/bin/env bash
if [ "$1" = show ]; then
  cat "$ISSUE_JSON"
else
  echo "bd $*" >>"$BD_LOG"
fi
STUB
cat >"$T/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "gh $*" >>"$GH_LOG"
STUB
chmod +x "$T/bin/bd" "$T/bin/gh"
export PATH="$T/bin:$PATH" ISSUE_JSON="$T/issue.json" BD_LOG="$T/bd.log" GH_LOG="$T/gh.log"

git init -q --bare -b main "$T/origin.git"
git clone -q "$T/origin.git" "$T/repo" 2>/dev/null
mkdir "$T/repo/scripts" "$T/repo/docs"
cp "$SRC/close.sh" "$SRC/lib.sh" "$SRC/retro-lib.sh" "$T/repo/scripts/"
echo x >"$T/repo/README"
git -C "$T/repo" add -A
git -C "$T/repo" commit -q -m init
git -C "$T/repo" push -q

plain='[{"id":"t-1","title":"Task","labels":[],"dependencies":[{"id":"mtt-e","dependency_type":"parent-child"}]}]'
incident='[{"id":"t-2","title":"Incident: lost file","labels":["process"],"dependencies":[]}]'

# run_close <issue-json> <args...>: sets RC and OUT, clears the logs.
run_close() {
  printf '%s' "$1" >"$ISSUE_JSON"
  shift
  : >"$BD_LOG"
  : >"$GH_LOG"
  RC=0
  OUT="$(cd "$T/repo" && scripts/close.sh "$@" 2>&1)" || RC=$?
}

# no_retro_output <label>: nothing of a step check exists.
no_retro_output() {
  eq "$(git -C "$T/repo" status --porcelain)" "" "$1: checkout clean"
  eq "$(git -C "$T/repo" worktree list | wc -l | tr -d ' ')" 1 "$1: no worktree made"
  eq "$(git -C "$T/repo" branch --list 'docs/retros-*' | wc -l | tr -d ' ')" 0 "$1: no retros branch"
  eq "$(git -C "$T/repo" ls-remote --heads origin 'docs/retros-*' | wc -l | tr -d ' ')" 0 "$1: no retros branch on origin"
  [ ! -e "$T/repo/docs/retros" ] || { echo "FAIL: $1: docs/retros made" >&2; fails=$((fails + 1)); }
  eq "$(cat "$GH_LOG")" "" "$1: gh not called"
}

run_close "$plain" t-1 --reason finished
eq "$RC" 0 "close: exit"
eq "$(cat "$BD_LOG")" "bd close t-1 --reason finished" "close: bead closed with the reason"
no_retro_output "close"

run_close "$plain" t-1 --reason finished --dry-run
eq "$RC" 0 "dry run: exit"
eq "$(cat "$BD_LOG")" "" "dry run: bead stays open"
grep -q 'would run bd close t-1' <<<"$OUT" || { echo "FAIL: dry run: no message: $OUT" >&2; fails=$((fails + 1)); }
no_retro_output "dry run"

for flag in --went-wrong --slowed --change; do
  run_close "$plain" t-1 --reason finished "$flag" something
  eq "$RC" 2 "$flag: exit"
  eq "$(cat "$BD_LOG")" "" "$flag: bead not closed"
  grep -q 'step checks stopped' <<<"$OUT" || { echo "FAIL: $flag: no message: $OUT" >&2; fails=$((fails + 1)); }
  no_retro_output "$flag"
done

run_close "$plain" t-1
eq "$RC" 2 "no reason: exit"
eq "$(cat "$BD_LOG")" "" "no reason: bead not closed"

run_close "$incident" t-2 --reason finished
eq "$RC" 1 "incident without --retro: exit"
eq "$(cat "$BD_LOG")" "" "incident without --retro: bead not closed"
grep -q 'incident issue' <<<"$OUT" || { echo "FAIL: incident: no message: $OUT" >&2; fails=$((fails + 1)); }

mkdir -p "$T/repo/docs/retros"
echo "Incident t-2" >"$T/repo/docs/retros/2027-01-01.md"
run_close "$incident" t-2 --reason finished --retro docs/retros/2027-01-01.md
eq "$RC" 0 "incident with --retro: exit"
eq "$(cat "$BD_LOG")" "bd close t-2 --reason finished" "incident with --retro: bead closed"
eq "$(git -C "$T/repo" branch --list 'docs/retros-*' | wc -l | tr -d ' ')" 0 "incident with --retro: no retros branch"
eq "$(cat "$GH_LOG")" "" "incident with --retro: gh not called"
eq "$(cat "$T/repo/docs/retros/2027-01-01.md")" "Incident t-2" "incident with --retro: retro file unchanged"

if [ "$fails" -gt 0 ]; then echo "$fails failure(s)" >&2; exit 1; fi
echo "ok: close.test.sh"
