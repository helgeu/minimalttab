#!/usr/bin/env bash
# Fixture tests for the decision logic in merge.sh, and a dry run with a fake gh.
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
# shellcheck source=scripts/merge.sh
source scripts/merge.sh

pass=0
failed=0

# expect <name> <0|1> <grep-pattern> <state-json>
expect() {
  local name="$1" want="$2" pat="$3" out rc=0
  STATE_JSON="$4"
  out="$(decide "${MODE:-strict}" <<<"$STATE_JSON")" || rc=$?
  if [ "$rc" = "$want" ] && grep -q -- "$pat" <<<"$out"; then
    echo "ok   $name"
    pass=$((pass + 1))
  else
    echo "FAIL $name (rc=$rc): $out"
    failed=$((failed + 1))
  fi
}

HEAD="abc1234def5678abc1234def5678abc1234def56"
CHECKS='[{"name":"check","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"version","status":"COMPLETED","conclusion":"FAILURE"}]'

# state <review-body> <pr-body> <merge-state> [checks-json] [head-oid]
# The review comment and the PR are by "owner"; the allowed list is ["owner"].
state() {
  jq -n --arg rb "$1" --arg pb "$2" --arg ms "$3" --argjson ch "${4:-$CHECKS}" --arg oid "${5:-$HEAD}" '{
    state: "OPEN", mergeStateStatus: $ms, body: $pb, headRefOid: $oid, author: "owner", reviewAuthors: ["owner"],
    comments: (if $rb == "" then [] else [{body: $rb, createdAt: "2026-12-29T11:00:00Z", author: "owner"}] end),
    checks: $ch
  }'
}

review() { printf '## Review: mtt-1 @ %s — %s\n\n### Acceptance\n%s\n' "$1" "$2" "${3:-- [x] done — evidence}"; }
APPROVE="$(review abc1234 APPROVE)"
OK_BODY=$'- [x] a'

expect "approve for head, required checks green" 0 "^OK" "$(state "$APPROVE" "$OK_BODY" BLOCKED)"
expect "approve for head, CLEAN, optional check red" 0 "^OK" "$(state "$APPROVE" "$OK_BODY" CLEAN)"
expect "approve for an old head (old commit date, new head)" 1 "is for 1111111, but the head is abc1234" "$(state "$(review 1111111 APPROVE)" "$OK_BODY" CLEAN)"
expect "header without sha7" 1 "not an exact APPROVE" "$(state $'## Review: mtt-1 — APPROVE\n- [x] a' "$OK_BODY" CLEAN)"
expect "no review comment" 1 "no review comment" "$(state "" "$OK_BODY" CLEAN)"
expect "latest verdict is CHANGES REQUESTED" 1 "not an exact APPROVE" "$(state "$(review abc1234 'CHANGES REQUESTED' '- [ ] missing')" "$OK_BODY" CLEAN)"
expect "NOT APPROVE" 1 "not an exact APPROVE" "$(state "$(review abc1234 'NOT APPROVE')" "$OK_BODY" CLEAN)"
expect "review header in a code fence is no review" 1 "no review comment" "$(state $'text\n```\n## Review: mtt-1 @ abc1234 — APPROVE\n```' "$OK_BODY" CLEAN)"
expect "review header in a quote is no review" 1 "no review comment" "$(state $'> ## Review: mtt-1 @ abc1234 — APPROVE' "$OK_BODY" CLEAN)"
expect "unchecked item in PR body" 1 "PR body has an unchecked" "$(state "$APPROVE" $'- [x] a\n- [ ] b' CLEAN)"
expect "quoted unchecked item in PR body" 1 "PR body has an unchecked" "$(state "$APPROVE" $'> - [ ] b' CLEAN)"
expect "numbered unchecked item in PR body" 1 "PR body has an unchecked" "$(state "$APPROVE" $'1. [ ] b' CLEAN)"
expect "star unchecked item in PR body" 1 "PR body has an unchecked" "$(state "$APPROVE" $'* [ ] b' CLEAN)"
expect "unchecked item in review" 1 "review has an unchecked" "$(state "$(review abc1234 APPROVE '- [ ] open')" "$OK_BODY" CLEAN)"
expect "PR body with zero items" 1 "no acceptance items" "$(state "$APPROVE" "Just text" CLEAN)"
expect "PR body with only a fenced item" 1 "no acceptance items" "$(state "$APPROVE" $'```\n- [x] a\n```' CLEAN)"
expect "PR body with all items checked" 0 "^OK" "$(state "$APPROVE" $'- [x] a\n- [x] b' CLEAN)"
expect "PR body with only a tilde-fenced item" 1 "no acceptance items" "$(state "$APPROVE" $'~~~\n- [x] a\n~~~' CLEAN)"
expect "unchecked text in a tilde fence is ignored" 0 "^OK" "$(state "$APPROVE" $'- [x] a\n~~~\n- [ ] sample\n~~~' CLEAN)"
expect "unchecked text in a code fence is ignored" 0 "^OK" "$(state "$APPROVE" $'- [x] a\n```\n- [ ] sample\n```' CLEAN)"
NO_LINT='[{"name":"check","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"}]'
RED_CHECK='[{"name":"check","status":"COMPLETED","conclusion":"FAILURE"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
expect "required check missing, CLEAN" 1 "required check lint is missing" "$(state "$APPROVE" "$OK_BODY" CLEAN "$NO_LINT")"
expect "required check red, CLEAN" 1 "required check check is not green" "$(state "$APPROVE" "$OK_BODY" CLEAN "$RED_CHECK")"
expect "empty check list, CLEAN" 1 "required check check is missing" "$(state "$APPROVE" "$OK_BODY" CLEAN '[]')"
expect "draft PR" 1 "PR is a draft" "$(state "$APPROVE" "$OK_BODY" CLEAN | jq '.isDraft = true')"
expect "merge conflicts" 1 "merge conflicts" "$(state "$APPROVE" "$OK_BODY" DIRTY)"
expect "BEHIND asks for an update" 0 "ACTION: update-branch" "$(state "$APPROVE" "$OK_BODY" BEHIND)"

# Author rules (AGENTS.md "Merge gate"): the repo is public, so a header alone is not enough.
as_author() { jq -c --arg a "$1" '.comments |= map(.author = $a)' <<<"$(state "${2:-$APPROVE}" "$OK_BODY" CLEAN)"; }
expect "APPROVE with matching sha7 by a stranger is ignored" 1 "no review comment found from an allowed author" "$(as_author stranger)"
expect "APPROVE by the allowed login is accepted" 0 "^OK" "$(as_author owner)"
expect "comment with no author is ignored" 1 "no review comment found from an allowed author" "$(jq -c '.comments |= map(del(.author))' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"
expect "empty allowed list refuses" 1 "no review comment found" "$(jq -c '.reviewAuthors = []' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"
expect "missing allowed list refuses" 1 "no review comment found" "$(jq -c 'del(.reviewAuthors)' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"
expect "stranger APPROVE after the owner CHANGES REQUESTED does not win" 1 "not an exact APPROVE" "$(jq -c --arg a "$APPROVE" '.comments = [{body: "## Review: mtt-1 @ abc1234 — CHANGES REQUESTED", createdAt: "2026-12-29T10:00:00Z", author: "owner"}, {body: $a, createdAt: "2026-12-29T12:00:00Z", author: "stranger"}]' <<<"$(state "" "$OK_BODY" CLEAN)")"
expect "empty author login never matches, even if the list holds an empty entry" 1 "no review comment found" "$(jq -c '.reviewAuthors = [""] | .comments |= map(.author = "")' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"
expect "PR body by a stranger does not count" 1 "PR author stranger is not in .github/review-authors" "$(jq -c '.author = "stranger"' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"
expect "PR with no author refuses" 1 "PR author unknown is not in" "$(jq -c 'del(.author)' <<<"$(state "$APPROVE" "$OK_BODY" CLEAN)")"

# fast mode: required checks lint + pr-title, BEHIND is fine
MODE=fast
NO_CHECK='[{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]'
expect "fast: no check job, lint + pr-title green" 0 "^OK" "$(state "$APPROVE" "$OK_BODY" CLEAN "$NO_CHECK")"
expect "fast: check red is ignored" 0 "^OK" "$(state "$APPROVE" "$OK_BODY" CLEAN "$RED_CHECK")"
expect "fast: lint missing" 1 "required check lint is missing" "$(state "$APPROVE" "$OK_BODY" CLEAN "$(jq -c 'map(select(.name != "lint"))' <<<"$NO_CHECK")")"
expect "fast: pr-title red" 1 "required check pr-title is not green" "$(state "$APPROVE" "$OK_BODY" CLEAN "$(jq -c 'map(if .name == "pr-title" then .conclusion = "FAILURE" else . end)' <<<"$NO_CHECK")")"
expect "fast: BEHIND keeps the approval, no update" 0 "^OK" "$(state "$APPROVE" "$OK_BODY" BEHIND "$NO_CHECK")"
out="$(decide fast <<<"$(state "$APPROVE" "$OK_BODY" BEHIND "$NO_CHECK")")"
if grep -q "ACTION" <<<"$out"; then echo "FAIL fast: BEHIND must not update"; failed=$((failed + 1)); else echo "ok   fast: BEHIND has no action"; pass=$((pass + 1)); fi
expect "fast: stale review still refused" 1 "is for 1111111" "$(state "$(review 1111111 APPROVE)" "$OK_BODY" CLEAN "$NO_CHECK")"
MODE=strict
expect "strict: check job missing" 1 "required check check is missing" "$(state "$APPROVE" "$OK_BODY" CLEAN "$NO_CHECK")"

# Dry run end to end with a fake gh. Merges nothing.
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
echo "$*" >>"${FAKE_GH_LOG:-/dev/null}"
if [ "$1 $2" = "pr merge" ]; then
  # Save what the merge would send, then stop: nothing after `gh pr merge` runs in this test.
  while [ $# -gt 0 ]; do
    case "$1" in
      --body-file) cp "$2" "$FAKE_MERGE_BODY" ;;
      --subject) printf '%s' "$2" >"$FAKE_MERGE_SUBJECT" ;;
    esac
    shift
  done
  exit 1
fi
if [ "$1 $2" = "pr view" ]; then
  cat "$FAKE_PR_JSON"
else
  echo "fake gh: unexpected call $*" >&2
  exit 99
fi
FAKE
# Stub vale-commit: saves the message it gets and reports FAKE_VALE_ALERTS alerts.
cat >"$tmp/bin/vale-commit" <<'FAKE'
#!/usr/bin/env bash
cat >"${FAKE_VALE_IN:-/dev/null}"
echo "${VALE_COMMIT_CONFIG-unset}" >"${FAKE_VALE_ENV:-/dev/null}"
alerts="${FAKE_VALE_ALERTS:-0}"
echo "1 checked, $alerts with alerts, 0 skipped."
[ "$alerts" = 0 ]
FAKE
chmod +x "$tmp/bin/gh" "$tmp/bin/vale-commit"
cat >"$tmp/pr.json" <<'JSON'
{"title":"build: x","state":"OPEN","mergeStateStatus":"CLEAN","body":"- [x] a","author":{"login":"owner"},"headRefName":"build/x",
 "headRefOid":"abc1234def5678abc1234def5678abc1234def56",
 "comments":[{"body":"## Review: mtt-1 @ abc1234 — APPROVE\n- [x] ok","createdAt":"2026-12-29T11:00:00Z","author":{"login":"owner"}}],
 "statusCheckRollup":[{"name":"check","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"}]}
JSON
echo "body" >"$tmp/body.md"
echo strict >"$tmp/mode"
printf '# allowed\nowner\n' >"$tmp/authors"
export MTT_REVIEW_AUTHORS_FILE="$tmp/authors"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_VALE_IN="$tmp/vale-in" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)"
if grep -q "dry run: would merge PR #1" <<<"$out"; then echo "ok   dry run"; pass=$((pass + 1)); else echo "FAIL dry run: $out"; failed=$((failed + 1)); fi
if grep -q "vale-commit: squash message is clean" <<<"$out"; then echo "ok   dry run reports the vale check"; pass=$((pass + 1)); else echo "FAIL dry run vale line: $out"; failed=$((failed + 1)); fi
want=$'build: x\n\nbody\n\nAgent-Role: merger'
if [ "$(cat "$tmp/vale-in")" = "$want" ]; then echo "ok   vale-commit gets subject, body and merger trailer"; pass=$((pass + 1)); else echo "FAIL vale input: $(cat "$tmp/vale-in")"; failed=$((failed + 1)); fi

# dry run: a review by a stranger is refused; an empty allow-list refuses
rc=0
sed 's/"author":{"login":"owner"}}\],/"author":{"login":"stranger"}}],/' "$tmp/pr.json" >"$tmp/pr-stranger.json"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-stranger.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "no review comment found from an allowed author" <<<"$out"; then echo "ok   dry run ignores a review by a stranger"; pass=$((pass + 1)); else echo "FAIL dry run stranger (rc=$rc): $out"; failed=$((failed + 1)); fi
rc=0
: >"$tmp/authors-empty"
out="$(MTT_REVIEW_AUTHORS_FILE="$tmp/authors-empty" MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "cannot read the allowed review authors" <<<"$out"; then echo "ok   dry run refuses with an empty allow-list"; pass=$((pass + 1)); else echo "FAIL dry run empty list (rc=$rc): $out"; failed=$((failed + 1)); fi

# vale alerts refuse, in a dry run and before anything merges
rc=0
: >"$tmp/gh.log"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_VALE_ALERTS=2 scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "reported alerts" <<<"$out" && ! grep -q "dry run: would merge" <<<"$out"; then echo "ok   dry run refuses a message with vale alerts"; pass=$((pass + 1)); else echo "FAIL dry run vale alerts (rc=$rc): $out"; failed=$((failed + 1)); fi
rc=0
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_GH_LOG="$tmp/gh.log" FAKE_VALE_ALERTS=2 scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "reported alerts" <<<"$out" && ! grep -q "pr merge" "$tmp/gh.log"; then echo "ok   a real merge stops on vale alerts before gh pr merge"; pass=$((pass + 1)); else echo "FAIL merge vale alerts (rc=$rc): $out"; failed=$((failed + 1)); fi

# The body that gh pr merge gets is the text that vale-commit checked (MINOR 5)
rc=0
mkdir -p "$tmp/scratch"
rm -f "$tmp/sent-body" "$tmp/sent-subject"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" TMPDIR="$tmp/scratch" FAKE_VALE_IN="$tmp/vale-in2" FAKE_MERGE_BODY="$tmp/sent-body" FAKE_MERGE_SUBJECT="$tmp/sent-subject" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" 2>&1)" || rc=$?
{ printf '%s\n\n' "$(cat "$tmp/sent-subject")"; cat "$tmp/sent-body"; } >"$tmp/sent-message"
if [ "$rc" = 1 ] && [ -s "$tmp/sent-body" ] && cmp -s "$tmp/sent-message" "$tmp/vale-in2"; then echo "ok   the merge sends the message that vale-commit checked"; pass=$((pass + 1)); else echo "FAIL sent message differs from the vale-checked one (rc=$rc): $(cat "$tmp/sent-message" 2>&1) /// $(cat "$tmp/vale-in2" 2>&1)"; failed=$((failed + 1)); fi
if [ -z "$(ls -A "$tmp/scratch")" ] && [ -z "$(ls tmp.* 2>/dev/null)" ]; then echo "ok   the body temp file is removed when the merge stops"; pass=$((pass + 1)); else echo "FAIL body temp file left behind: $(ls -A "$tmp/scratch") $(ls tmp.* 2>/dev/null)"; failed=$((failed + 1)); fi
if grep -qx "Agent-Role: merger" "$tmp/sent-body"; then echo "ok   the sent body has the merger trailer"; pass=$((pass + 1)); else echo "FAIL sent body lacks the trailer"; failed=$((failed + 1)); fi

# VALE_COMMIT_CONFIG from the environment does not reach vale-commit
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" FAKE_VALE_ENV="$tmp/vale-env" VALE_COMMIT_CONFIG=/evil/config.ini scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)"
if [ "$(cat "$tmp/vale-env")" = "unset" ]; then echo "ok   VALE_COMMIT_CONFIG is removed before vale-commit runs"; pass=$((pass + 1)); else echo "FAIL VALE_COMMIT_CONFIG reached vale-commit: $(cat "$tmp/vale-env")"; failed=$((failed + 1)); fi

# vale-commit missing: refuse (fail closed)
mkdir "$tmp/empty"
rc=0
out="$(PATH="$tmp/empty" vale_gate "build: x" "$tmp/body.md" 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "vale-commit is not installed" <<<"$out"; then echo "ok   vale_gate refuses when vale-commit is missing"; pass=$((pass + 1)); else echo "FAIL vale_gate missing (rc=$rc): $out"; failed=$((failed + 1)); fi

stale="$(<"$tmp/pr.json")"
printf '%s\n' "${stale/@ abc1234/@ 1111111}" >"$tmp/pr.new"
mv -f "$tmp/pr.new" "$tmp/pr.json"
rc=0
MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then echo "ok   dry run refuses an approve for an old head"; pass=$((pass + 1)); else echo "FAIL dry run stale (rc=$rc)"; failed=$((failed + 1)); fi

# fast mode dry run: no check job, BEHIND
echo fast >"$tmp/mode"
nocheck="$(<"$tmp/pr.json")"
nocheck="${nocheck/@ 1111111/@ abc1234}"
nocheck="${nocheck/\"CLEAN\"/\"BEHIND\"}"
nocheck="${nocheck/\{\"name\":\"check\",\"status\":\"COMPLETED\",\"conclusion\":\"SUCCESS\"\},/}"
printf '%s\n' "$nocheck" >"$tmp/pr-fast.json"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-fast.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)"
if grep -q "merge mode: fast" <<<"$out" && grep -q "dry run: would merge" <<<"$out" && ! grep -q ACTION <<<"$out"; then echo "ok   dry run fast, BEHIND, no check job"; pass=$((pass + 1)); else echo "FAIL dry run fast: $out"; failed=$((failed + 1)); fi

# subject differs from the PR title: refuse
rc=0
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-fast.json" scripts/merge.sh 1 --subject "feat: y" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "must equal the PR title" <<<"$out" && grep -qF "gh pr edit 1 --title \"feat: y\"" <<<"$out" && grep -q "wait for pr-title" <<<"$out"; then echo "ok   dry run refuses a subject that is not the PR title"; pass=$((pass + 1)); else echo "FAIL subject check (rc=$rc): $out"; failed=$((failed + 1)); fi

# draft PR: dry run refuses
echo strict >"$tmp/mode"
draft="$(<"$tmp/pr.json")"
draft="${draft/@ 1111111/@ abc1234}"
printf '%s\n' "${draft/\"state\":\"OPEN\"/\"state\":\"OPEN\",\"isDraft\":true}" >"$tmp/pr-draft.json"
rc=0
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-draft.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "PR is a draft" <<<"$out"; then echo "ok   dry run refuses a draft PR"; pass=$((pass + 1)); else echo "FAIL dry run draft (rc=$rc): $out"; failed=$((failed + 1)); fi

# a decide() refusal does not hide the vale result: a draft PR with a clean and with an alerting message
rc=0
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-draft.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "PR is a draft" <<<"$out" && grep -q "vale-commit: squash message is clean" <<<"$out"; then echo "ok   a refused dry run also reports a clean vale result"; pass=$((pass + 1)); else echo "FAIL refused dry run vale line (rc=$rc): $out"; failed=$((failed + 1)); fi
rc=0
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_PR_JSON="$tmp/pr-draft.json" FAKE_VALE_ALERTS=1 scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "PR is a draft" <<<"$out" && grep -q "reported alerts" <<<"$out"; then echo "ok   a refused dry run reports both the refusal and the vale alerts"; pass=$((pass + 1)); else echo "FAIL refused dry run with alerts (rc=$rc): $out"; failed=$((failed + 1)); fi

# report_merge: oid from gh, optional bd note
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
if [ "$1 $2" = "pr view" ]; then echo "$FAKE_OID"; else exit 99; fi
FAKE
cat >"$tmp/bin/bd" <<'FAKE'
#!/usr/bin/env bash
echo "bd $*" >>"$BD_LOG"
FAKE
chmod +x "$tmp/bin/gh" "$tmp/bin/bd"
export BD_LOG="$tmp/bd.log"
: >"$BD_LOG"
out="$(PATH="$tmp/bin:$PATH" FAKE_OID=deadbeef report_merge 7 "")"
if [ "$out" = "merge commit: deadbeef" ] && [ ! -s "$BD_LOG" ]; then echo "ok   report_merge prints the oid, no bd"; pass=$((pass + 1)); else echo "FAIL report_merge: $out"; failed=$((failed + 1)); fi
out="$(PATH="$tmp/bin:$PATH" FAKE_OID=deadbeef report_merge 7 mtt-9)"
if grep -q "bd update mtt-9 --append-notes PR #7 merged as deadbeef" "$BD_LOG"; then echo "ok   report_merge adds a bd note"; pass=$((pass + 1)); else echo "FAIL report_merge bd: $(cat "$BD_LOG")"; failed=$((failed + 1)); fi
rc=0
(PATH="$tmp/bin:$PATH" FAKE_OID=null report_merge 7 "") >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then echo "ok   report_merge refuses a null oid"; pass=$((pass + 1)); else echo "FAIL report_merge null (rc=$rc)"; failed=$((failed + 1)); fi

# retries: state UNKNOWN then CLEAN; oid empty then set
export MTT_RETRY_SLEEP=0
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
n="$(cat "$FAKE_COUNT" 2>/dev/null || echo 0)"
echo $((n + 1)) >"$FAKE_COUNT"
if [ "$n" -lt "$FAKE_AFTER" ]; then cat "$FAKE_FIRST"; else cat "$FAKE_THEN"; fi
FAKE
chmod +x "$tmp/bin/gh"
sed 's/"mergeStateStatus":"CLEAN"/"mergeStateStatus":"UNKNOWN"/' "$tmp/pr-draft.json" | sed 's/"isDraft":true,//' >"$tmp/pr-unknown.json"
sed 's/"isDraft":true,//' "$tmp/pr-draft.json" >"$tmp/pr-clean.json"
echo strict >"$tmp/mode"
echo 0 >"$tmp/count"
out="$(MTT_MODE_FILE="$tmp/mode" PATH="$tmp/bin:$PATH" FAKE_COUNT="$tmp/count" FAKE_AFTER=2 FAKE_FIRST="$tmp/pr-unknown.json" FAKE_THEN="$tmp/pr-clean.json" scripts/merge.sh 1 --subject "build: x" --body-file "$tmp/body.md" --dry-run 2>&1)" || true
if grep -q "dry run: would merge" <<<"$out" && [ "$(cat "$tmp/count")" = 3 ]; then echo "ok   dry run re-reads UNKNOWN then CLEAN"; pass=$((pass + 1)); else echo "FAIL dry run UNKNOWN (reads=$(cat "$tmp/count")): $out"; failed=$((failed + 1)); fi
echo >"$tmp/oid-empty"
echo deadbeef >"$tmp/oid-set"
echo 0 >"$tmp/count"
out="$(PATH="$tmp/bin:$PATH" FAKE_COUNT="$tmp/count" FAKE_AFTER=2 FAKE_FIRST="$tmp/oid-empty" FAKE_THEN="$tmp/oid-set" report_merge 7 "" 2>&1)"
if [ "$out" = "merge commit: deadbeef" ] && [ "$(cat "$tmp/count")" = 3 ]; then echo "ok   report_merge retries an empty oid"; pass=$((pass + 1)); else echo "FAIL report_merge retry: $out"; failed=$((failed + 1)); fi
printf '#!/usr/bin/env bash\nexit 1\n' >"$tmp/bin/bd"
out="$(PATH="$tmp/bin:$PATH" FAKE_COUNT="$tmp/count" FAKE_AFTER=0 FAKE_FIRST="$tmp/oid-set" FAKE_THEN="$tmp/oid-set" report_merge 7 mtt-9 2>&1)" && rc=0 || rc=$?
if [ "$rc" = 0 ] && grep -q "warning: bd note failed" <<<"$out"; then echo "ok   report_merge warns when the bd note fails"; pass=$((pass + 1)); else echo "FAIL report_merge bd warn (rc=$rc): $out"; failed=$((failed + 1)); fi

# main_checkout_ff: fast-forward a clean main; skip when dirty or on another branch
git init -q --bare -b main "$tmp/ff-origin.git"
git clone -q "$tmp/ff-origin.git" "$tmp/ff-main" 2>/dev/null
git -C "$tmp/ff-main" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null commit -q --allow-empty -m one
git -C "$tmp/ff-main" branch -M main
git -C "$tmp/ff-main" push -q origin main
git clone -q "$tmp/ff-origin.git" "$tmp/ff-other"
git -C "$tmp/ff-other" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null commit -q --allow-empty -m two
git -C "$tmp/ff-other" push -q origin HEAD:main
ff_head() { git -C "$tmp/ff-main" rev-parse HEAD; }
before="$(ff_head)"
echo x >"$tmp/ff-main/dirty.txt"
out="$(MAIN="$tmp/ff-main" main_checkout_ff 2>&1)"
if grep -q "dirty; skipping" <<<"$out" && [ "$(ff_head)" = "$before" ]; then echo "ok   ff skips a dirty main checkout"; pass=$((pass + 1)); else echo "FAIL ff dirty: $out"; failed=$((failed + 1)); fi
rm -f "$tmp/ff-main/dirty.txt"
git -C "$tmp/ff-main" switch -q -c other
out="$(MAIN="$tmp/ff-main" main_checkout_ff 2>&1)"
if grep -q "on 'other', not main" <<<"$out" && [ "$(git -C "$tmp/ff-main" branch --show-current)" = other ]; then echo "ok   ff skips when not on main"; pass=$((pass + 1)); else echo "FAIL ff branch: $out"; failed=$((failed + 1)); fi
git -C "$tmp/ff-main" switch -q main
out="$(MAIN="$tmp/ff-main" main_checkout_ff 2>&1)"
if grep -q "by 1 commits (before)" <<<"$out" && grep -q "by 0 commits (after)" <<<"$out" && [ "$(ff_head)" != "$before" ]; then echo "ok   ff prints behind-count before and after"; pass=$((pass + 1)); else echo "FAIL ff clean: $out"; failed=$((failed + 1)); fi

# remove_pr_worktree: a refused removal is a warning (the merge is done), not a failure
git init -q -b main "$tmp/rw"
git -C "$tmp/rw" -c user.name=t -c user.email=t@t -c core.hooksPath=/dev/null commit -q --allow-empty -m one
git -C "$tmp/rw" worktree add -q "$tmp/rw/.worktrees/fix-b" -b fix/b
mkdir "$tmp/rw/scripts"
rw="$(cd "$tmp/rw" && pwd -P)"
printf '#!/usr/bin/env bash\necho "worktree: not removing (stub)" >&2\nexit 1\n' >"$tmp/rw/scripts/worktree.sh"
chmod +x "$tmp/rw/scripts/worktree.sh"
rc=0
out="$(MAIN="$rw" remove_pr_worktree fix/b 2>&1)" || rc=$?
if [ "$rc" = 0 ] && grep -q "warning: worktree fix-b stays" <<<"$out" && grep -q "not removing (stub)" <<<"$out"; then echo "ok   a refused worktree removal only warns"; pass=$((pass + 1)); else echo "FAIL remove_pr_worktree refusal (rc=$rc): $out"; failed=$((failed + 1)); fi
# shellcheck disable=SC2016  # $2 expands when the stub runs
printf '#!/usr/bin/env bash\necho "removed $2"\n' >"$tmp/rw/scripts/worktree.sh"
rc=0
out="$(MAIN="$rw" remove_pr_worktree fix/b 2>&1)" || rc=$?
if [ "$rc" = 0 ] && grep -q "removed fix-b" <<<"$out" && ! grep -q warning <<<"$out"; then echo "ok   a removed worktree prints no warning"; pass=$((pass + 1)); else echo "FAIL remove_pr_worktree ok (rc=$rc): $out"; failed=$((failed + 1)); fi

echo "$pass passed, $failed failed"
[ "$failed" = 0 ]
