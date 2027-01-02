#!/usr/bin/env bash
# Tests for scripts/resume.sh with injected JSON. Run: scripts/tests/resume.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT

cat >"$T/mem.json" <<'J'
{
  "owner-rule-alpha": "Owner rule ALPHA text",
  "owner-adopted-beta": "Owner adopted BETA text",
  "owner-style-gamma": "Owner style GAMMA text",
  "hard-rule-epsilon": "HARD EPSILON text",
  "orchestrator-zeta": "ORCH ZETA text",
  "resume-delta": "RESUME DELTA text",
  "unrelated-key": "UNRELATED text"
}
J
cat >"$T/prs.json" <<'J'
[{"number":7,"title":"feat: x","headRefOid":"abc1234def","isDraft":true,"mergeable":"MERGEABLE","mergeStateStatus":"CLEAN",
  "comments":[{"body":"## Review: r @ 1111111 — APPROVE\nok","createdAt":"2026-01-01T00:00:00Z","author":{"login":"owner"}},
              {"body":"## Review: r @ 2222222 — CHANGES REQUESTED\nno","createdAt":"2026-01-02T00:00:00Z","author":{"login":"owner"}}]},
 {"number":8,"title":"feat: y","headRefOid":"def5678abc","isDraft":false,"mergeable":"MERGEABLE","mergeStateStatus":"CLEAN",
  "comments":[{"body":"## Review: r @ def5678 — APPROVE\nok","createdAt":"2026-01-03T00:00:00Z","author":{"login":"stranger"}}]},
 {"number":9,"title":"feat: z","headRefOid":"0009999abc","isDraft":false,"mergeable":"MERGEABLE","mergeStateStatus":"CLEAN",
  "comments":[{"body":"## Review: r @ 0009999 — APPROVE\nok","createdAt":"2026-01-03T00:00:00Z","author":{"login":"owner"}}]}]
J
printf '# allowed\nowner\n' >"$T/authors"
export MTT_REVIEW_AUTHORS_FILE="$T/authors"
cat >"$T/issues.json" <<'J'
[{"id":"x-1","title":"P work","status":"in_progress","labels":["process"]},
 {"id":"x-2","title":"F work","status":"in_progress"},
 {"id":"x-4","title":"D work","status":"in_progress","labels":["process","deterministic"]},
 {"id":"x-3","title":"Wait","status":"open","labels":["owner"]}]
J

out="$(MTT_RESUME_MEMORIES="$T/mem.json" MTT_RESUME_PRS="$T/prs.json" MTT_RESUME_ISSUES="$T/issues.json" "$HERE/../resume.sh")"
fails=0
has() { grep -qF -- "$1" <<<"$out" || { echo "FAIL: output lacks '$1'" >&2; fails=$((fails + 1)); }; }
hasnt() { ! grep -qF -- "$1" <<<"$out" || { echo "FAIL: output has '$1'" >&2; fails=$((fails + 1)); }; }

for k in ALPHA BETA GAMMA "HARD EPSILON" "ORCH ZETA"; do has "$k text"; done
has "RESUME DELTA text"
hasnt "UNRELATED text"
has "#7 feat: x"
has "head abc1234 | DRAFT | mergeable MERGEABLE | state CLEAN"
has "CHANGES REQUESTED @ 2222222 — STALE, head is abc1234"
has "review: none | STRANGER-ignored: 1 review comment(s)"
has "review: APPROVE @ 0009999 — matches head"
hasnt "APPROVE @ def5678"
has "x-1 P work [process]"
has "x-3 open Wait"
has "process: 1, feature: 1"
has "deterministic process (not counted): 1"
has "WARNING: owner rule broken"

sed -i.bak 's/"in_progress","labels":\["process"\]/"open","labels":["process"]/' "$T/issues.json"
out="$(MTT_RESUME_MEMORIES="$T/mem.json" MTT_RESUME_PRS="$T/prs.json" MTT_RESUME_ISSUES="$T/issues.json" "$HERE/../resume.sh")"
hasnt "WARNING"


# normal (non-worktree) checkout layout: .git is a directory
R="$T/repo"
mkdir -p "$R/scripts"
git -C "$R" init -q
cp "$HERE/../resume.sh" "$HERE/../review.jq" "$HERE/../review-authors.sh" "$R/scripts/"
out="$(MTT_RESUME_MEMORIES="$T/mem.json" MTT_RESUME_PRS="$T/prs.json" MTT_RESUME_ISSUES="$T/issues.json" "$R/scripts/resume.sh")"
has "Owner rule ALPHA text"
[ "$fails" -eq 0 ] || exit 1
echo "ok   resume.sh tests"
