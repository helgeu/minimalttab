#!/usr/bin/env bash
# mutate.sh in a temp repo with stub build and e2e scripts: the verdict (KILLED, SURVIVED,
# INCONCLUSIVE), the exit code, the patch in a detached worktree, and the cleanup.
# Run: scripts/tests/mutate.test.sh
# shellcheck disable=SC2016  # the stub bodies expand when the stub runs
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL="$(cd "$HERE/../.." && pwd)"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
scratch="$tmp/scratch"
mkdir -p "$scratch"

seed="$tmp/seed"
git init -q -b main "$seed"
mkdir "$seed/scripts"
for f in mutate.sh worktree.sh commit-types.txt lib.sh; do cp "$REAL/scripts/$f" "$seed/scripts/"; done
echo alpha >"$seed/src.txt"
stub() {
  printf '#!/usr/bin/env bash\ncd "$(dirname "$0")/.."\n%s\n' "$2" >"$seed/scripts/$1"
  chmod +x "$seed/scripts/$1"
}
stub build.sh 'exit "${STUB_BUILD_CODE:-0}"'
stub build-harness.sh 'exit 0'
stub e2e.sh 'echo "e2e $* saw $(cat src.txt)" >>"$STUB_LOG"; if [ "$(grep -c "^e2e" "$STUB_LOG")" -ge 2 ]; then exit "${STUB_BASELINE_CODE:-0}"; fi; exit "${STUB_E2E_CODE:-0}"'
stub stop.sh 'echo "stop" >>"$STUB_LOG"'
stub fixture.sh 'echo "fixture $*" >>"$STUB_LOG"'
git -C "$seed" add -A
git -C "$seed" -c commit.gpgsign=false commit -q -m init
git clone -q "$seed" "$tmp/root"
root="$tmp/root"

good="$tmp/good.patch"
printf -- '--- a/src.txt\n+++ b/src.txt\n@@ -1,9 +1,9 @@\n-alpha\n+beta\n' >"$good"
bad="$tmp/bad.patch"
printf -- '--- a/src.txt\n+++ b/src.txt\n@@ -1 +1 @@\n-nothing\n+beta\n' >"$bad"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
has() {
  case "$1" in *"$2"*) echo "ok: $3" ;; *) echo "FAIL: $3: '$2' not in '$1'" >&2; fails=$((fails + 1)) ;; esac
}

# Usage: run_mutate <patch> [env...]. Sets OUT and RC; the stub log is $tmp/log.
run_mutate() {
  local patch="$1"
  shift
  : >"$tmp/log"
  RC=0
  OUT="$(cd "$root" && env TMPDIR="$scratch" STUB_LOG="$tmp/log" "$@" scripts/mutate.sh smoke "$patch" 2>&1)" || RC=$?
  LAST="$(printf '%s\n' "$OUT" | tail -n 1)"
}
worktrees() { find "$root/.worktrees" -mindepth 1 -maxdepth 1 2>/dev/null | wc -l | tr -d ' '; }

run_mutate "$good" STUB_E2E_CODE=0
check "$RC" "1" "e2e passes: exit 1"
has "$LAST" "MUTATE: SURVIVED smoke" "e2e passes: SURVIVED is the last line"
has "$(cat "$tmp/log")" "e2e smoke saw beta" "the scenario ran against the patched tree"
has "$(cat "$tmp/log")" "stop" "the worktree's own stop.sh ran"
has "$(cat "$tmp/log")" "fixture quit" "the worktree's own fixture quit ran"
check "$(worktrees)" "0" "the worktree is removed"
check "$(cat "$root/src.txt")" "alpha" "the original tree is unchanged"

check "$(grep -c '^e2e' "$tmp/log")" "1" "e2e passes: no baseline run"

run_mutate "$good" STUB_E2E_CODE=1 STUB_BASELINE_CODE=0
check "$RC" "0" "e2e fails, baseline passes: exit 0"
has "$LAST" "MUTATE: KILLED smoke" "e2e fails, baseline passes: KILLED"
check "$(grep '^e2e' "$tmp/log")" "e2e smoke saw beta
e2e smoke saw alpha" "KILLED: the second run is without the patch"

run_mutate "$good" STUB_E2E_CODE=1 STUB_BASELINE_CODE=1
check "$RC" "3" "e2e fails, baseline fails: exit 3"
has "$LAST" "MUTATE: INCONCLUSIVE smoke" "e2e fails, baseline fails: INCONCLUSIVE"
has "$LAST" "also fails without the patch" "e2e fails, baseline fails: names the reason"
check "$(worktrees)" "0" "baseline fails: the worktree is removed"

run_mutate "$good" STUB_E2E_CODE=5
check "$RC" "3" "e2e disturbed (5): exit 3"
has "$LAST" "MUTATE: INCONCLUSIVE smoke" "e2e disturbed: INCONCLUSIVE"
has "$LAST" "exit code 5" "INCONCLUSIVE names the code"

run_mutate "$good" STUB_E2E_CODE=3
has "$LAST" "MUTATE: INCONCLUSIVE smoke" "e2e blocked (3): INCONCLUSIVE"

run_mutate "$bad"
check "$RC" "3" "bad patch: exit 3"
has "$LAST" "the patch does not apply" "bad patch: INCONCLUSIVE with the reason"
check "$(cat "$tmp/log")" "stop
fixture quit" "bad patch: no e2e run, processes still stopped"
check "$(worktrees)" "0" "bad patch: the worktree is removed"

run_mutate "$good" STUB_BUILD_CODE=1
check "$RC" "3" "build fails: exit 3"
has "$LAST" "does not build" "build fails: INCONCLUSIVE with the reason"
case "$(cat "$tmp/log")" in *e2e*) echo "FAIL: e2e ran after a failed build" >&2; fails=$((fails + 1)) ;; *) echo "ok: no e2e after a failed build" ;; esac

newfile="$tmp/new.patch"
printf -- '--- /dev/null\n+++ b/added.txt\n@@ -0,0 +1 @@\n+x\n' >"$newfile"
run_mutate "$newfile" STUB_E2E_CODE=0
has "$LAST" "MUTATE: SURVIVED smoke" "a patch that adds a file runs"
check "$(worktrees)" "0" "a patch that adds a file: the worktree is removed"

rc=0
(cd "$root" && TMPDIR="$scratch" scripts/mutate.sh >/dev/null 2>&1) || rc=$?
check "$rc" "2" "no arguments: usage, exit 2"
rc=0
(cd "$root" && TMPDIR="$scratch" scripts/mutate.sh smoke "$tmp/missing.patch" >/dev/null 2>&1) || rc=$?
check "$rc" "2" "missing patch file: usage, exit 2"

cp -R "$root" "$scratch/copy"
rc=0
(cd "$scratch/copy" && TMPDIR="$scratch" scripts/mutate.sh smoke "$good" >/dev/null 2>&1) || rc=$?
check "$rc" "6" "refuses from a copy"
[ "$fails" -eq 0 ]
