#!/usr/bin/env bash
# Test scripts/brief.sh with bd and gh stubbed. Run: scripts/tests/brief.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/../.." && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/brief-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"

cat > "$TMP/bin/bd" <<'STUB'
#!/usr/bin/env bash
echo '[{"id":"mtt-x.1","title":"Stub title","description":"Stub description","acceptance_criteria":"- stub criterion","notes":"stub note"}]'
STUB
cat > "$TMP/bin/gh" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *url*) echo "https://github.com/o/r/pull/7" ;;
  *headRefOid*) echo "abcdef1234567890" ;;
esac
STUB
chmod +x "$TMP/bin/bd" "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

fail() { echo "FAIL: $*" >&2; exit 1; }

# Independent extraction of the block: the first ```markdown fence after the safety heading.
# shellcheck disable=SC2016
sed -n '/^## Safety block (copy verbatim)/,$p' "$ROOT/docs/ai/BRIEF.md" | sed -n '/^```markdown$/,/^```$/p' | sed '1d;$d' > "$TMP/block.txt"
[ -s "$TMP/block.txt" ] || fail "could not extract block from BRIEF.md"
block="$(cat "$TMP/block.txt")"

contains_block() { [[ "$1" == *"$block"* ]]; }

out="$("$ROOT/scripts/brief.sh" implementer mtt-x.1)"
contains_block "$out" || fail "output lacks the BRIEF.md safety block"
[[ "$out" == *"Stub title"* && "$out" == *"- stub criterion"* && "$out" == *"stub note"* ]] || fail "task missing"
[[ "$out" == *"docs/ai/IMPLEMENT.md"* ]] || fail "implementer workflow missing"
[[ "$out" == *"## Report"* ]] || fail "report section missing"

tampered="${out/Report anything that went wrong./Report nothing.}"
contains_block "$tampered" && fail "tampered output still matches"

out="$("$ROOT/scripts/brief.sh" reviewer mtt-x.1 --pr 7)"
[[ "$out" == *"docs/ai/REVIEW.md"* ]] || fail "reviewer workflow missing"
[[ "$out" == *"https://github.com/o/r/pull/7"* ]] || fail "PR url missing"
[[ "$out" == *"## Review: mtt-x.1 @ abcdef1 — APPROVE | CHANGES REQUESTED"* ]] || fail "header template missing"
[[ "$out" == *"scripts/review-post.sh"* ]] || fail "review-post hint missing"
[[ "$out" == *"every acceptance item is checked"* ]] || fail "acceptance hint missing"

out="$("$ROOT/scripts/brief.sh" merger mtt-x.1)"
[[ "$out" == *"Merge gate"* ]] || fail "merger workflow missing"

cp "$ROOT/docs/ai/BRIEF.md" "$TMP/BRIEF.md"
# shellcheck disable=SC2016
sed -i.bak 's/Use `\$TMPDIR` for scratch files\./Use anything for scratch files./' "$TMP/BRIEF.md"
out="$(BRIEF_FILE="$TMP/BRIEF.md" "$ROOT/scripts/brief.sh" retro mtt-x.1)"
contains_block "$out" && fail "changed BRIEF.md still yields the original block"

# The main checkout line names the main checkout, also when run from a real worktree.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$TMP/repo/scripts" "$TMP/repo/docs/ai"
cp "$ROOT/scripts/brief.sh" "$TMP/repo/scripts/"
cp "$ROOT/docs/ai/BRIEF.md" "$TMP/repo/docs/ai/"
git -C "$TMP/repo" init -q -b main
git -C "$TMP/repo" add .
git -C "$TMP/repo" commit -q -m init
git -C "$TMP/repo" worktree add -q "$TMP/wt" -b side
main="$(cd "$TMP/repo" && pwd -P)"
out="$("$TMP/wt/scripts/brief.sh" implementer mtt-x.1)"
[[ "$out" == *"(main checkout: $main)"* ]] || fail "main checkout line is not the main checkout"

# The section flag resets at the next heading: a fence under a later heading is not the block.
cat > "$TMP/LATER.md" <<'DOC'
## Safety block (copy verbatim)

No fence here.

## Other section

```markdown
wrong block
```
DOC
rc=0
BRIEF_FILE="$TMP/LATER.md" "$ROOT/scripts/brief.sh" retro mtt-x.1 >"$TMP/later.out" 2>&1 || rc=$?
[ "$rc" = 1 ] || fail "fence under a later heading: expected exit 1, got $rc"
grep -q "wrong block" "$TMP/later.out" && fail "took a fence from a later heading"

echo "brief tests passed"
