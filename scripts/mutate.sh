#!/usr/bin/env bash
# Run one e2e scenario against a patch (a "mutant") in a new detached worktree.
# Usage: mutate.sh <scenario> <patch-file> [<sha>]
#   <patch-file>  a unified diff (git diff format). Hunk counts may be wrong (git apply --recount).
#   <sha>         the tree to patch (default: HEAD of the current checkout).
# The last line is "MUTATE: KILLED|SURVIVED|INCONCLUSIVE <scenario> (<reason>)".
#   KILLED        the scenario failed with the patch and passed again without it (the script
#                 reverses the patch and runs the scenario once more): the test sees the change.
#   SURVIVED      the scenario passed with the patch: the test misses the change.
#   INCONCLUSIVE  no verdict: the patch does not apply, the build fails, or the run was
#                 blocked, disturbed or stopped (see the e2e exit codes in docs/TESTING.md).
# Exit: 0 KILLED, 1 SURVIVED, 3 INCONCLUSIVE, 2 usage. The worktree is removed at the end; its own scripts stop its processes first.
# The cleanup uses stop.sh and fixture.sh of the patched tree, so keep a mutant to app code.
# Stop your own app (scripts/stop.sh) before you run this: a foreign instance blocks e2e.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_checkout_root || exit 6

usage() {
  echo "usage: mutate.sh <scenario> <patch-file> [<sha>]" >&2
  exit 2
}

scenario="${1:-}"
patch="${2:-}"
sha="${3:-}"
[ -n "$scenario" ] && [ -f "$patch" ] || usage
patch="$(cd "$(dirname "$patch")" && pwd -P)/$(basename "$patch")"
[ -n "$sha" ] || sha="$(git -C "$ROOT" rev-parse HEAD)"
MAIN="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
name="mutate-$$"
dir="$MAIN/.worktrees/$name"
result=""

cleanup() {
  [ -d "$dir" ] || return 0
  "$dir/scripts/stop.sh" >/dev/null 2>&1 || true
  "$dir/scripts/fixture.sh" quit >/dev/null 2>&1 || true
  # worktree.sh remove refuses a dirty folder; the patch is the only change and it is thrown away.
  git -C "$dir" reset -q --hard && git -C "$dir" clean -fdq || true
  "$ROOT/scripts/worktree.sh" remove "$name" >&2 || echo "warning: $dir stays; stop its processes with its scripts, then run worktree.sh remove $name" >&2
}

finish() {
  local rc=$?
  cleanup
  [ -n "$result" ] || result="MUTATE: INCONCLUSIVE $scenario (script stopped with exit $rc)"
  echo "$result"
  case "$result" in
    "MUTATE: KILLED "*) exit 0 ;;
    "MUTATE: SURVIVED "*) exit 1 ;;
    *) exit 3 ;;
  esac
}

trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

step "create the detached worktree $name at $sha"
"$ROOT/scripts/worktree.sh" create "$name" --detach "$sha" >&2

step "apply the patch"
if ! git -C "$dir" apply --recount "$patch"; then
  result="MUTATE: INCONCLUSIVE $scenario (the patch does not apply to $sha)"
  exit 3
fi

step "build the patched tree"
if ! (cd "$dir" && scripts/build.sh && scripts/build-harness.sh); then
  result="MUTATE: INCONCLUSIVE $scenario (the patched tree does not build)"
  exit 3
fi

step "run e2e $scenario"
rc=0
"$dir/scripts/e2e.sh" "$scenario" || rc=$?
case "$rc" in
  0) result="MUTATE: SURVIVED $scenario (the scenario passed with the patch)" ;;
  1)
    # Exit 1 also comes from a held run lock or a failed start, so prove the scenario passes without the patch.
    step "run e2e $scenario again without the patch"
    if ! git -C "$dir" apply -R --recount "$patch"; then
      result="MUTATE: INCONCLUSIVE $scenario (the scenario failed with the patch; the patch does not reverse, so no baseline run)"
      exit 3
    fi
    base=0
    "$dir/scripts/e2e.sh" "$scenario" || base=$?
    if [ "$base" = 0 ]; then
      result="MUTATE: KILLED $scenario (the scenario failed with the patch and passed without it; read its output for the failed check)"
    else
      result="MUTATE: INCONCLUSIVE $scenario (the scenario also fails without the patch: e2e exit code $base)"
    fi
    ;;
  *) result="MUTATE: INCONCLUSIVE $scenario (e2e exit code $rc: 2 unknown scenario, 3 blocked, 4 foreign instance, 5 disturbed, 6 refused, 124 timeout)" ;;
esac
