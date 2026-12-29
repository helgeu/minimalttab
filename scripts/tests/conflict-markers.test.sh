#!/usr/bin/env bash
# Test scripts/check-markers.sh. Run: scripts/tests/conflict-markers.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../check-markers.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/markers.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

"$SCRIPT" >/dev/null || fail "real repo has conflict markers"

cd "$tmp"
git init -q
printf 'Title\n=====\nclean\n' > a.md
git add a.md
"$SCRIPT" >/dev/null || fail "clean file (setext heading) failed"
"$SCRIPT" --staged >/dev/null || fail "clean staged file failed"

for m in '<<<<<<<' '|||||||' '=======' '>>>>>>>'; do
  printf 'x\n%s HEAD\ny\n' "$m" > b.txt
  git add b.txt
  "$SCRIPT" >/dev/null 2>&1 && fail "tracked marker $m passed"
  "$SCRIPT" --staged >/dev/null 2>&1 && fail "staged marker $m passed"
  git rm -qf b.txt
done

printf 'x\n|||||||\n' > c.txt
git add c.txt
printf 'x\n' > c.txt
"$SCRIPT" --staged >/dev/null 2>&1 && fail "staged content marker passed"

printf '\x00\n<<<<<<<\n' > bin.dat
git rm -qf c.txt
git add bin.dat
"$SCRIPT" --staged >/dev/null 2>&1 || fail "binary file flagged"

# Hook level: the real pre-commit hook blocks a commit with a marker.
git config core.hooksPath "$HERE/../../.githooks"
git config user.name test
git config user.email test@example.com
commit() { git commit -q -m "chore: add sample file" --trailer "Agent-Role: owner"; }
printf 'clean\n' > h.txt
git add h.txt
commit >/dev/null 2>&1 || fail "hook blocked a clean commit"
before="$(git rev-parse HEAD)"
printf 'x\n|||||||\n' > h.txt
git add h.txt
commit >/dev/null 2>&1 && fail "hook allowed a commit with a marker"
[ "$(git rev-parse HEAD)" = "$before" ] || fail "marker commit created a commit"
echo "conflict markers test ok"
