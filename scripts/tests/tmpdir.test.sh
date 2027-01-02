#!/usr/bin/env bash
# Tests for the per-agent TMPDIR rules: the shared lock folder, and check results that
# never come from a temp folder.
# Run: scripts/tests/tmpdir.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPTS="$HERE/.."
# Outside any agent folder: the test builds its own "shared" folder below.
base="${TMPDIR:-/tmp/}"
TMP="$(mktemp -d "${base%%opencode-agents/*}tmpdir-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
check() { if [ "$1" = "$2" ]; then ok "$3"; else bad "$3 (got '$1', want '$2')"; fi; }

# lib.sh: agents share the lock, whatever their own TMPDIR is.
lock_of() { (TMPDIR="$1" bash -c 'source "$1/lib.sh"; echo "$RUN_LOCK_DIR|$INSTANCE_LEASE"' _ "$SCRIPTS"); }
shared="$TMP/T/"
check "$(lock_of "$shared")" "$shared/minimalttab-run.lock|$shared/minimalttab-instance.lease" "plain TMPDIR holds the lock"
a="$(lock_of "${shared}opencode-agents/ses_a/")"
b="$(lock_of "${shared}opencode-agents/ses_b/")"
check "$a" "$shared/minimalttab-run.lock|$shared/minimalttab-instance.lease" "agent A uses the shared lock folder"
check "$a" "$b" "agent A and agent B use the same lock"

# The cut is anchored at a "/opencode-agents/" path segment.
check "$(lock_of "/x/my-opencode-agents/tmp/")" "/x/my-opencode-agents/tmp//minimalttab-run.lock|/x/my-opencode-agents/tmp//minimalttab-instance.lease" "a name that only ends in opencode-agents is not cut"
check "$(lock_of "/x/T/opencode-agents/ses_a/opencode-agents/ses_b/")" "/x/T//minimalttab-run.lock|/x/T//minimalttab-instance.lease" "the first segment cuts"

# fixture.sh text_file: the same path in two agent shells and in a plain shell.
text_file_of() {
  (TMPDIR="$1" bash -c 'source "$1/lib.sh"; eval "$(sed -n "/^text_file()/,/^}/p" "$1/fixture.sh")"; text_file' _ "$SCRIPTS")
}
tf_plain="$(text_file_of "$shared")"
check "$(text_file_of "${shared}opencode-agents/ses_a/")" "$tf_plain" "fixture text file is the same for agent A and a plain shell"
check "$(text_file_of "${shared}opencode-agents/ses_b/")" "$tf_plain" "fixture text file is the same for agent B"
case "$tf_plain" in "${shared}"mttFixture-text-*.txt) ok "fixture text file sits in the shared folder" ;; *) bad "fixture text file path: $tf_plain" ;; esac

# A copy inside the shared folder is refused, also for an agent with its own TMPDIR.
mkdir -p "$TMP/T/copy/.git" "$TMP/T/opencode-agents/ses_a"
out="$(TMPDIR="$TMP/T/opencode-agents/ses_a/" bash -c 'source "$1/lib.sh"; checkout_root_problem "$2"' _ "$SCRIPTS" "$TMP/T/copy")"
case "$out" in *"scratch folder"*) ok "copy in the shared folder is refused for an agent" ;; *) bad "copy check: $out" ;; esac

# review-post.sh takes the check result from the git dir only.
mkdir "$TMP/bin"
cat >"$TMP/bin/gh" <<'GH'
#!/usr/bin/env bash
case "$1 $2" in
  "pr view") jq -n --arg h "$FAKE_HEAD" '{headRefOid: $h, statusCheckRollup: [{"name":"lint","status":"COMPLETED","conclusion":"SUCCESS"},{"name":"pr-title","status":"COMPLETED","conclusion":"SUCCESS"}]}' ;;
  "pr comment") echo "https://github.com/x/y/pull/1#issuecomment-1" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH" FAKE_HEAD="abc1234def5678abc1234def5678abc1234def56"
git init -q "$TMP/repo"
mkdir "$TMP/repo/.github"
echo fast >"$TMP/repo/.github/merge-mode"
git -C "$TMP/repo" add .github
git -C "$TMP/repo" -c user.name=t -c user.email=t@t commit -qm init
git -C "$TMP/repo" update-ref refs/remotes/origin/main HEAD
printf '### Acceptance\n- [x] done - evidence\n' >"$TMP/good.md"
scratch="$TMP/scratch"
mkdir "$scratch"
for f in check-result check.out; do echo "CHECK: PASS abc1234" >"$scratch/$f"; done
echo "CHECK: FAIL build abc1234" >"$TMP/repo/.git/check-result"
if (cd "$TMP/repo" && TMPDIR="$scratch" "$SCRIPTS/review-post.sh" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" >/dev/null 2>&1); then
  bad "APPROVE ignores a PASS file in TMPDIR"
else
  ok "APPROVE ignores a PASS file in TMPDIR"
fi
echo "CHECK: PASS abc1234" >"$TMP/repo/.git/check-result"
rm -f "$scratch/check-result" "$scratch/check.out"
if (cd "$TMP/repo" && TMPDIR="$scratch" "$SCRIPTS/review-post.sh" 7 APPROVE --name mtt-1 --body-file "$TMP/good.md" >/dev/null 2>&1); then
  ok "APPROVE reads the git dir result"
else
  bad "APPROVE reads the git dir result"
fi

# No script reads a check result from a temp folder.
hits="$(grep -nE 'check\.out|TMPDIR[^ ]*check-result' "$SCRIPTS/check.sh" "$SCRIPTS/review-post.sh" "$SCRIPTS/merge.sh" "$SCRIPTS/resume.sh" || true)"
check "$hits" "" "check.sh, review-post.sh, merge.sh, resume.sh name no check file in TMPDIR"

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
