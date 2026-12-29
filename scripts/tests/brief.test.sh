#!/usr/bin/env bash
# Test scripts/brief.sh with bd and gh stubbed. Run: scripts/tests/brief.test.sh
set -euo pipefail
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

# Independent extraction of the block: lines between the first ```markdown fence and the next fence.
# shellcheck disable=SC2016
sed -n '/^```markdown$/,/^```$/p' "$ROOT/docs/ai/BRIEF.md" | sed '1d;$d' > "$TMP/block.txt"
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

out="$("$ROOT/scripts/brief.sh" merger mtt-x.1)"
[[ "$out" == *"Merge gate"* ]] || fail "merger workflow missing"

cp "$ROOT/docs/ai/BRIEF.md" "$TMP/BRIEF.md"
# shellcheck disable=SC2016
sed -i.bak 's/Use `\$TMPDIR` for scratch files\./Use anything for scratch files./' "$TMP/BRIEF.md"
out="$(BRIEF_FILE="$TMP/BRIEF.md" "$ROOT/scripts/brief.sh" retro mtt-x.1)"
contains_block "$out" && fail "changed BRIEF.md still yields the original block"

echo "brief tests passed"
