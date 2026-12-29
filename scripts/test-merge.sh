#!/usr/bin/env bash
# Fixture tests for the decision logic in merge.sh, and a dry run with a fake gh.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=scripts/merge.sh
source scripts/merge.sh

pass=0
failed=0

# expect <name> <0|1> <grep-pattern> <state-json>
expect() {
  local name="$1" want="$2" pat="$3" out rc=0
  STATE_JSON="$4"
  out="$(decide <<<"$STATE_JSON")" || rc=$?
  if [ "$rc" = "$want" ] && grep -q -- "$pat" <<<"$out"; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name (rc=$rc): $out"
    failed=$((failed + 1))
  fi
}

# state <review-body> <review-at> <pr-body> <merge-state> <check-conclusion>
state() {
  jq -n --arg rb "$1" --arg ra "$2" --arg pb "$3" --arg ms "$4" --arg cc "$5" '{
    state: "OPEN", mergeStateStatus: $ms, body: $pb, lastCommitAt: "2026-12-29T10:00:00Z",
    comments: (if $rb == "" then [] else [{body: $rb, createdAt: $ra}] end),
    checks: [{status: "COMPLETED", conclusion: $cc}]
  }'
}

APPROVE=$'## Review: mtt-1 — APPROVE\n\n### Acceptance\n- [x] done — evidence'
CHANGES=$'## Review: mtt-1 — CHANGES REQUESTED\n\n- [ ] missing'
OPEN_REVIEW=$'## Review: mtt-1 — APPROVE\n\n- [ ] still open'
AFTER="2026-12-29T11:00:00Z"
BEFORE="2026-12-29T09:00:00Z"

expect "approve after last commit, green" 0 "^OK" "$(state "$APPROVE" $AFTER $'- [x] a' BLOCKED SUCCESS)"
expect "approve after last commit, CLEAN" 0 "^OK" "$(state "$APPROVE" $AFTER $'- [x] a' CLEAN FAILURE)"
expect "approve before last commit" 1 "not after the last commit" "$(state "$APPROVE" $BEFORE $'- [x] a' CLEAN SUCCESS)"
expect "no review comment" 1 "no review comment" "$(state "" $AFTER $'- [x] a' CLEAN SUCCESS)"
expect "latest verdict is CHANGES REQUESTED" 1 "not APPROVE" "$(state "$CHANGES" $AFTER $'- [x] a' CLEAN SUCCESS)"
expect "unchecked item in PR body" 1 "PR body has an unchecked" "$(state "$APPROVE" $AFTER $'- [x] a\n- [ ] b' CLEAN SUCCESS)"
expect "unchecked item in review" 1 "review has an unchecked" "$(state "$OPEN_REVIEW" $AFTER $'- [x] a' CLEAN SUCCESS)"
expect "checks red, not CLEAN" 1 "checks are not green" "$(state "$APPROVE" $AFTER $'- [x] a' BLOCKED FAILURE)"
expect "merge conflicts" 1 "merge conflicts" "$(state "$APPROVE" $AFTER $'- [x] a' DIRTY SUCCESS)"
expect "BEHIND and green updates the branch" 0 "ACTION: update-branch" "$(state "$APPROVE" $AFTER $'- [x] a' BEHIND SUCCESS)"

# Dry run end to end with a fake gh. Merges nothing.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2" = "pr view" ]; then
  cat "$FAKE_PR_JSON"
else
  echo "fake gh: unexpected call $*" >&2
  exit 99
fi
FAKE
chmod +x "$tmp/bin/gh"
cat >"$tmp/pr.json" <<'JSON'
{"state":"OPEN","mergeStateStatus":"CLEAN","body":"- [x] a","headRefName":"build/x",
 "commits":[{"committedDate":"2026-12-29T10:00:00Z"}],
 "comments":[{"body":"## Review: mtt-1 — APPROVE\n- [x] ok","createdAt":"2026-12-29T11:00:00Z"}],
 "statusCheckRollup":[{"status":"COMPLETED","conclusion":"SUCCESS"}]}
JSON
echo "body" >"$tmp/body.md"
out="$(PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run)"
if grep -q "dry run: would merge PR #1" <<<"$out"; then echo "ok   dry run"; pass=$((pass + 1)); else echo "FAIL dry run: $out"; failed=$((failed + 1)); fi
sed -i '' 's/2026-12-29T11:00:00Z/2026-12-29T09:00:00Z/' "$tmp/pr.json"
rc=0
PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then echo "ok   dry run refuses stale approve"; pass=$((pass + 1)); else echo "FAIL dry run stale (rc=$rc)"; failed=$((failed + 1)); fi

echo "$pass passed, $failed failed"
[ "$failed" = 0 ]
