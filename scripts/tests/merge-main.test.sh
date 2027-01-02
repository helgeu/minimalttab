#!/usr/bin/env bash
# Tests for the clean-merge rule in merge.sh and for merge-main.sh.
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
ROOT="$PWD"
# shellcheck source=scripts/merge.sh
source scripts/merge.sh

pass=0
failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
G() { git -C "$tmp/work" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null "$@"; }

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$tmp/work" 2>/dev/null
G switch -q -c main
printf 'docs/LIST.md merge=union\n' >"$tmp/work/.gitattributes"
printf 'a\n' >"$tmp/work/LIST_BASE"
printf 'l1\n' >"$tmp/work/docs_LIST" ; mkdir -p "$tmp/work/docs"; mv "$tmp/work/docs_LIST" "$tmp/work/docs/LIST.md"
printf '1\n2\n3\n' >"$tmp/work/code.txt"
G add -A; G commit -q -m base; G push -q origin main

# PR branch changes the union file (would conflict without union) and a code file top
G switch -q -c pr
printf 'l1\npr\n' >"$tmp/work/docs/LIST.md"
G commit -q -am pr1
A="$(G rev-parse HEAD)"
# main also changes the union file and another file
G switch -q main
printf 'l1\nmain\n' >"$tmp/work/docs/LIST.md"
printf 'm\n' >"$tmp/work/main.txt"
G add -A; G commit -q -m main1; G push -q origin main
M="$(G rev-parse HEAD)"
export MTT_MAIN_REF=main

G switch -q pr
G merge -q --no-edit main
H="$(G rev-parse HEAD)"
out="$(clean_merge_chain "$tmp/work" "${A:0:7}" "$H")" && rc=0 || rc=$?
if [ "$rc" = 0 ] && [ "$out" = "approved head ${A:0:7} + clean merge of main" ]; then ok "accepts a clean merge of main on the approved head"; else bad "accept (rc=$rc): $out"; fi

# manual edit in the merge commit
printf 'extra\n' >>"$tmp/work/code.txt"
G commit -q --amend -a --no-edit
H2="$(G rev-parse HEAD)"
out="$(clean_merge_chain "$tmp/work" "${A:0:7}" "$H2")" && rc=0 || rc=$?
if [ "$rc" = 1 ] && grep -q "manual edits" <<<"$out"; then ok "refuses a merge commit with manual edits"; else bad "manual edit (rc=$rc): $out"; fi

# a normal commit on top of the approved head
G reset -q --hard "$A"
printf 'x\n' >"$tmp/work/new.txt"; G add -A; G commit -q -m extra
out="$(clean_merge_chain "$tmp/work" "${A:0:7}" "$(G rev-parse HEAD)")" && rc=0 || rc=$?
if [ "$rc" = 1 ] && grep -q "not a two-parent merge" <<<"$out"; then ok "refuses a new non-merge commit"; else bad "new commit (rc=$rc): $out"; fi

# merge of a commit that is not on main
G reset -q --hard "$A"
G switch -q -c side main
printf 's\n' >"$tmp/work/side.txt"; G add -A; G commit -q -m side
G switch -q pr
G merge -q --no-edit side
out="$(clean_merge_chain "$tmp/work" "${A:0:7}" "$(G rev-parse HEAD)")" && rc=0 || rc=$?
if [ "$rc" = 1 ] && grep -q "is not on main" <<<"$out"; then ok "refuses a merge whose second parent is not on main"; else bad "non-main parent (rc=$rc): $out"; fi

# head equals the approved head: not this rule
out="$(clean_merge_chain "$tmp/work" "${A:0:7}" "$A")" && rc=0 || rc=$?
if [ "$rc" = 1 ]; then ok "refuses when head is the approved head (no rule needed)"; else bad "same head (rc=$rc)"; fi

# decide honours cleanMerge
S="$(jq -n '{state:"OPEN",isDraft:false,mergeStateStatus:"CLEAN",body:"- [x] a",author:"owner",reviewAuthors:["owner"],headRefOid:"bbbbbbb1111111",
  comments:[{body:"## Review: m @ aaaaaaa — APPROVE\n- [x] ok",createdAt:"2026-12-29T11:00:00Z",author:"owner"}],
  checks:[{name:"lint",status:"COMPLETED",conclusion:"SUCCESS"},{name:"pr-title",status:"COMPLETED",conclusion:"SUCCESS"}]}')"
if decide fast <<<"$S" >/dev/null 2>&1; then bad "decide accepted a stale review"; else ok "decide refuses a stale review"; fi
if decide fast <<<"$(jq '.cleanMerge = true' <<<"$S")" >/dev/null 2>&1; then ok "decide accepts a stale review with cleanMerge"; else bad "decide cleanMerge"; fi

# apply_clean_merge counts only a review from a listed author (public repo: a stranger can post a header)
G push -q origin "$H:refs/pull/1/head"
SAVED_MAIN="$MAIN"
MAIN="$tmp/work"
cm_state() {
  jq -n --arg a "$1" --arg h "$H" --arg s "${A:0:7}" '{reviewAuthors:["owner"],headRefOid:$h,
    comments:[{body:("## Review: m @ " + $s + " — APPROVE\n- [x] ok"),createdAt:"2026-12-29T11:00:00Z",author:$a}]}'
}
STATE_JSON="$(cm_state owner)"; apply_clean_merge 1 >/dev/null 2>&1
if [ "$(jq -r '.cleanMerge // false' <<<"$STATE_JSON")" = true ]; then ok "apply_clean_merge accepts a listed author's review of an earlier head"; else bad "apply_clean_merge owner"; fi
STATE_JSON="$(cm_state stranger)"; apply_clean_merge 1 >/dev/null 2>&1
if [ "$(jq -r '.cleanMerge // false' <<<"$STATE_JSON")" = false ]; then ok "apply_clean_merge ignores a stranger's review of an earlier head"; else bad "apply_clean_merge stranger turned on cleanMerge"; fi
STATE_JSON="$(cm_state "")"; apply_clean_merge 1 >/dev/null 2>&1
if [ "$(jq -r '.cleanMerge // false' <<<"$STATE_JSON")" = false ]; then ok "apply_clean_merge ignores a review with an empty author"; else bad "apply_clean_merge empty author turned on cleanMerge"; fi
MAIN="$SAVED_MAIN"

# merge-main.sh: clean case pushes, conflict case refuses
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
echo "$FAKE_BRANCH"
FAKE
chmod +x "$tmp/bin/gh"
G push -q -f origin "$A:refs/heads/pr"
G switch -q main
before="$(git -C "$tmp/origin.git" rev-parse pr)"
git -C "$tmp/work" reset -q --hard
out="$(MTT_REPO="$tmp/work" PATH="$tmp/bin:$PATH" FAKE_BRANCH=pr "$ROOT/scripts/merge-main.sh" 5 2>&1)" && rc=0 || rc=$?
after="$(git -C "$tmp/origin.git" rev-parse pr)"
if [ "$rc" = 0 ] && [ "$before" != "$after" ] && git -C "$tmp/origin.git" merge-base --is-ancestor "$M" "$after"; then ok "merge-main pushes a clean merge"; else bad "merge-main clean (rc=$rc): $out"; fi

G switch -q -c pr2 "${A}"
printf 'one\n' >"$tmp/work/code.txt"; G commit -q -am pr2
G push -q origin pr2
G switch -q main
printf 'two\n' >"$tmp/work/code.txt"; G commit -q -am conflict; G push -q origin main
before="$(git -C "$tmp/origin.git" rev-parse pr2)"
out="$(MTT_REPO="$tmp/work" PATH="$tmp/bin:$PATH" FAKE_BRANCH=pr2 "$ROOT/scripts/merge-main.sh" 6 2>&1)" && rc=0 || rc=$?
after="$(git -C "$tmp/origin.git" rev-parse pr2)"
if [ "$rc" = 1 ] && [ "$before" = "$after" ] && grep -q "manual resolution" <<<"$out"; then ok "merge-main refuses on conflict and pushes nothing"; else bad "merge-main conflict (rc=$rc): $out"; fi

echo "$pass passed, $failed failed"
[ "$failed" = 0 ]
