#!/usr/bin/env bash
# Tests for scripts/review-post.sh with a fake gh. Checks that merge.sh accepts the header.
# Run: scripts/tests/review-post.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/review-post-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"
HEAD="abc1234def5678abc1234def5678abc1234def56"
cat >"$TMP/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") echo "$FAKE_HEAD" ;;
  "pr comment")
    while [ $# -gt 0 ]; do
      [ "$1" = "--body-file" ] && cp "$2" "$FAKE_POSTED"
      shift
    done
    echo "https://github.com/x/y/pull/1#issuecomment-1" ;;
  "pr checks") cat "$FAKE_CHECKS" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH" FAKE_HEAD="$HEAD" FAKE_POSTED="$TMP/posted"
RP="$HERE/../review-post.sh"
git init -q "$TMP/repo"
cd "$TMP/repo"
mkdir .github
echo fast >.github/merge-mode
git add .github
git -c user.name=t -c user.email=t@t commit -qm init
git update-ref refs/remotes/origin/main HEAD
export FAKE_CHECKS="$TMP/checks.json"
echo '[{"name":"lint","bucket":"pass"},{"name":"pr-title","bucket":"pass"}]' >"$FAKE_CHECKS"
echo "CHECK: PASS abc1234" >"$TMP/repo/.git/check-result"
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

printf '### Acceptance\n- [x] done — evidence\n' >"$TMP/good.md"
printf -- '- [ ] open item\n' >"$TMP/open.md"

url="$("$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md")"
if [ "$url" = "https://github.com/x/y/pull/1#issuecomment-1" ]; then ok "prints the comment URL"; else bad "prints the comment URL: $url"; fi
if [ "$(head -n 1 "$TMP/posted")" = "## Review: mtt-1 @ abc1234 — APPROVE" ]; then ok "APPROVE header"; else bad "APPROVE header"; fi
if grep -q 'done — evidence' "$TMP/posted"; then ok "body kept"; else bad "body kept"; fi

"$RP" 7 CHANGES_REQUESTED --name mtt-1 --body-file "$TMP/good.md" >/dev/null
if [ "$(head -n 1 "$TMP/posted")" = "## Review: mtt-1 @ abc1234 — CHANGES REQUESTED" ]; then ok "CHANGES REQUESTED header"; else bad "CHANGES REQUESTED header"; fi

rm -f "$TMP/posted"
if "$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/open.md" 2>/dev/null; then bad "refuses [ ]"; else ok "refuses [ ]"; fi
if [ ! -e "$TMP/posted" ]; then ok "posts nothing on refusal"; else bad "posts nothing on refusal"; fi
if "$RP" 7 MAYBE --name mtt-1 --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses bad verdict"; else ok "refuses bad verdict"; fi
if "$RP" 7 APPROVE --name "PR 7" --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses name with space"; else ok "refuses name with space"; fi

# APPROVE needs a matching local PASS
echo "CHECK: FAIL build abc1234" >"$TMP/repo/.git/check-result"
rm -f "$TMP/posted"
if "$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses APPROVE after FAIL"; else ok "refuses APPROVE after FAIL"; fi
echo "CHECK: PASS abc1234-dirty" >"$TMP/repo/.git/check-result"
if "$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses dirty PASS"; else ok "refuses dirty PASS"; fi
echo "CHECK: PASS 0000000" >"$TMP/repo/.git/check-result"
if "$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses APPROVE for other sha"; else ok "refuses APPROVE for other sha"; fi
if [ ! -e "$TMP/posted" ]; then ok "posts nothing without PASS"; else bad "posts nothing without PASS"; fi
if "$RP" 7 CHANGES_REQUESTED --name mtt-1 --body-file "$TMP/good.md" >/dev/null; then ok "CHANGES_REQUESTED needs no check"; else bad "CHANGES_REQUESTED needs no check"; fi
"$RP" 7 APPROVE --name mtt-1 --no-local-check --body-file "$TMP/good.md" >/dev/null
if grep -q 'Local check skipped' "$TMP/posted"; then ok "--no-local-check says so"; else bad "--no-local-check says so"; fi
echo "CHECK: PASS abc1234" >"$TMP/repo/.git/check-result"

# APPROVE needs the required CI checks green
rm -f "$TMP/posted"
echo '[{"name":"lint","bucket":"fail"},{"name":"pr-title","bucket":"pass"}]' >"$FAKE_CHECKS"
if err="$("$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>&1)"; then bad "refuses APPROVE with failing lint"; elif grep -q 'not green: lint' <<<"$err"; then ok "refuses APPROVE with failing lint"; else bad "wrong message: $err"; fi
echo '[{"name":"lint","bucket":"pending"},{"name":"pr-title","bucket":"pass"}]' >"$FAKE_CHECKS"
if "$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses pending lint"; else ok "refuses pending lint"; fi
echo '[]' >"$FAKE_CHECKS"
if "$RP" 7 APPROVE --name mtt-1 --no-local-check --body-file "$TMP/good.md" 2>/dev/null; then bad "refuses missing checks"; else ok "refuses missing checks"; fi
if [ ! -e "$TMP/posted" ]; then ok "posts nothing without green CI"; else bad "posts nothing without green CI"; fi
if "$RP" 7 CHANGES_REQUESTED --name mtt-1 --body-file "$TMP/good.md" >/dev/null; then ok "CHANGES_REQUESTED needs no CI"; else bad "CHANGES_REQUESTED needs no CI"; fi
echo '[{"name":"lint","bucket":"pass"},{"name":"pr-title","bucket":"pass"}]' >"$FAKE_CHECKS"
echo strict >"$TMP/repo/.github/merge-mode"
git add .github && git -c user.name=t -c user.email=t@t commit -qm strict && git update-ref refs/remotes/origin/main HEAD
if err="$("$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" 2>&1)"; then bad "strict needs check"; elif grep -q 'not green: check' <<<"$err"; then ok "strict mode needs check"; else bad "strict msg: $err"; fi
echo fast >"$TMP/repo/.github/merge-mode"
git add .github && git -c user.name=t -c user.email=t@t commit -qm fast && git update-ref refs/remotes/origin/main HEAD

# merge.sh must accept the produced APPROVE header
"$RP" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" >/dev/null
# shellcheck source=scripts/merge.sh disable=SC1091
source "$HERE/../merge.sh"
CHECKS='[{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"}]'
state="$(jq -n --rawfile rb "$TMP/posted" --arg oid "$HEAD" --argjson ch "$CHECKS" '{
  state: "OPEN", mergeStateStatus: "CLEAN", body: "- [x] a", headRefOid: $oid,
  comments: [{body: $rb, createdAt: "2026-12-29T11:00:00Z"}], checks: $ch}')"
if out="$(decide fast <<<"$state")" && grep -qx OK <<<"$out"; then ok "merge.sh accepts the APPROVE header"; else bad "merge.sh accepts the APPROVE header: $out"; fi

"$RP" 7 CHANGES_REQUESTED --name mtt-1 --body-file "$TMP/good.md" >/dev/null
state="$(jq -n --rawfile rb "$TMP/posted" --arg oid "$HEAD" --argjson ch "$CHECKS" '{
  state: "OPEN", mergeStateStatus: "CLEAN", body: "- [x] a", headRefOid: $oid,
  comments: [{body: $rb, createdAt: "2026-12-29T11:00:00Z"}], checks: $ch}')"
if out="$(decide fast <<<"$state")"; then bad "merge.sh refuses CHANGES REQUESTED"; elif grep -q 'not an exact APPROVE' <<<"$out"; then ok "merge.sh refuses CHANGES REQUESTED as a verdict"; else bad "merge.sh refuses for the wrong reason: $out"; fi

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
