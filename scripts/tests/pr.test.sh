#!/usr/bin/env bash
# Tests for scripts/pr.sh: the Acceptance gate for gh pr create and gh pr edit.
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
echo "gh $*" >>"$FAKE_GH_LOG"
for a in "$@"; do
  if [ -f "$a" ]; then echo "file $a: $(cat "$a")" >>"$FAKE_GH_LOG"; fi
done
FAKE
chmod +x "$tmp/bin/gh"
export FAKE_GH_LOG="$tmp/gh.log"
PATH="$tmp/bin:$PATH"

pass=0
failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }

# body <name> <text>: write a body file
body() { printf '%s\n' "$2" >"$tmp/$1.md"; }

# check_case <name> <0|1> <text>
check_case() {
  local rc=0
  body "$1" "$3"
  scripts/pr.sh check "$tmp/$1.md" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$2" ]; then ok "check: $1"; else bad "check: $1 (rc=$rc, want $2)"; fi
}

check_case good-x 0 $'## Acceptance\n- [x] a'
check_case good-open 0 $'Intro\n\n## Acceptance\n\n- [ ] a\n\n## Notes\ntext'
check_case good-star-and-caps 0 $'## Acceptance  \n* [X] a'
check_case good-subheading 0 $'## Acceptance\n### Proof\n- [x] a'
check_case no-heading 1 $'- [x] a'
check_case heading-no-items 1 $'## Acceptance\nall fine'
check_case other-heading 1 $'## Acceptance criteria\n- [x] a'
check_case items-after-next-section 1 $'## Acceptance\ntext\n## Notes\n- [x] a'
check_case heading-in-fence 1 $'```\n## Acceptance\n- [x] a\n```'
check_case item-in-fence 1 $'## Acceptance\n```\n- [x] a\n```'
check_case tilde-fence-with-backticks 1 $'~~~\n```\n## Acceptance\n- [x] a\n~~~'
check_case heading-level-3 1 $'### Acceptance\n- [x] a'
check_case empty-body 1 ''
check_case crlf-good 0 $'## Acceptance\r\n- [x] a\r'
check_case crlf-no-items 1 $'## Acceptance\r\ntext\r'
check_case comment-before-real-section 0 $'<!-- note -->\n## Acceptance\n- [x] a'
check_case single-line-comment-with-item 1 $'## Acceptance\n<!-- - [x] a -->'
check_case multi-line-comment-with-section 1 $'<!--\n## Acceptance\n- [x] a\n-->'
check_case multi-line-comment-with-items-only 1 $'## Acceptance\n<!--\n- [x] a\n-->\ntext'
check_case comment-closes-then-real-item 0 $'## Acceptance\n<!--\nold\n-->\n- [x] a'
check_case comment-opens-on-item-line 0 $'## Acceptance\n- [x] a <!--\nstill a comment\n-->'
check_case item-after-comment-end-on-same-line 0 $'## Acceptance\n<!--\nold\n--> text\n- [x] a'
check_case item-hidden-behind-two-characters-in-a-comment 1 $'## Acceptance\n<!--\nxx- [x] a\n-->'
check_case item-before-a-single-line-comment 0 $'## Acceptance\n- [x] a <!-- c --> tail'
check_case indented-code-item 1 $'## Acceptance\n    - [x] a'
check_case three-space-item 0 $'## Acceptance\n   - [x] a'
check_case tab-indented-item 1 $'## Acceptance\n\t- [x] a'

gh_calls() { grep -c '^gh ' "$tmp/gh.log" || true; }

# refuse <name> <args...>: the script must fail and must not call gh
refuse() {
  local name="$1" rc=0
  shift
  : >"$tmp/gh.log"
  scripts/pr.sh "$@" >"$tmp/out" 2>&1 </dev/null || rc=$?
  if [ "$rc" = 1 ] && [ "$(gh_calls)" = 0 ]; then ok "$name"; else bad "$name (rc=$rc, gh calls $(gh_calls)): $(cat "$tmp/out")"; fi
}
# allow <name> <log-pattern> <args...>: the script must pass and gh must log the pattern
allow() {
  local name="$1" pat="$2" rc=0
  shift 2
  : >"$tmp/gh.log"
  scripts/pr.sh "$@" >"$tmp/out" 2>&1 <"${STDIN_FILE:-/dev/null}" || rc=$?
  if [ "$rc" = 0 ] && grep -q -- "$pat" "$tmp/gh.log"; then ok "$name"; else bad "$name (rc=$rc): $(cat "$tmp/out") / $(cat "$tmp/gh.log")"; fi
}

body good $'## Acceptance\n- [x] a'
body bad 'Just text'

refuse "create without a body flag" create --title "build: x"
refuse "create with a bad body file" create --title "build: x" --body-file "$tmp/bad.md"
refuse "create with a bad body file (short flag)" create --title "build: x" -F "$tmp/bad.md"
refuse "create with a bad body file (=)" create --title "build: x" --body-file="$tmp/bad.md"
refuse "create with a bad --body" create --title "build: x" --body "no section"
refuse "create with a bad -b" create --title "build: x" -b "no section"
refuse "create with --fill" create --fill
refuse "create with --web" create --web --body-file "$tmp/good.md"
refuse "create with a missing file" create --title "build: x" --body-file "$tmp/nope.md"
refuse "create with the body twice" create --title x --body-file "$tmp/good.md" --body "## Acceptance
- [x] a"
refuse "create with a flag and no value" create --title x --body-file
refuse "bad stdin body" create --title x --body-file -
refuse "edit with a bad body file" edit 5 --body-file "$tmp/bad.md"
refuse "edit with a bad --body" edit 5 --body "text"
refuse "edit with a bad attached -b value" edit 5 -bfoo
refuse "edit with a bad attached -F file" edit 5 "-F$tmp/bad.md"
refuse "edit with a missing attached -F file" edit 5 "-F$tmp/nope.md"
refuse "edit with a bad -b=value" edit 5 "-b=foo"
refuse "create with a bad attached -b value" create --title x -bfoo
refuse "edit with a flag cluster that hides -b" edit 5 -dbfoo
refuse "edit with a flag cluster that hides -F" edit 5 "-xF$tmp/good.md"
refuse "edit with the body given twice, attached and long" edit 5 "-F$tmp/good.md" --body-file "$tmp/good.md"
refuse "edit without a PR number" edit
refuse "unknown command" merge 5

allow "create with a good body file" "^gh pr create --title build: x --body-file $tmp/good.md" create --title "build: x" --body-file "$tmp/good.md"
allow "create with a good body file (=)" "^gh pr create --title build: x --body-file=$tmp/good.md" create --title "build: x" --body-file="$tmp/good.md"
allow "create with a good --body" "^gh pr create --title build: x --body ## Acceptance" create --title "build: x" --body "## Acceptance
- [ ] a"
allow "create keeps other flags" "^gh pr create --draft --title t --body-file" create --draft --title t --body-file "$tmp/good.md"
STDIN_FILE="$tmp/good.md" allow "create with a good body on stdin" "file .*: ## Acceptance" create --title t --body-file -
allow "edit with a good body file" "^gh pr edit 5 --body-file $tmp/good.md" edit 5 --body-file "$tmp/good.md"
allow "edit with a good attached -b value" "^gh pr edit 5 -b## Acceptance" edit 5 "-b## Acceptance
- [x] a"
allow "edit with a good -b=value" "^gh pr edit 5 -b=## Acceptance" edit 5 "-b=## Acceptance
- [x] a"
allow "edit with a good attached -F file" "^gh pr edit 5 -F$tmp/good.md" edit 5 "-F$tmp/good.md"
allow "edit with an attached title passes" "^gh pr edit 5 -tbuild: y" edit 5 "-tbuild: y"
allow "edit with an attached label passes" "^gh pr edit 5 -lbug" edit 5 -lbug
allow "create with a boolean flag before the body" "^gh pr create -d --title t --body-file" create -d --title t --body-file "$tmp/good.md"
allow "edit of the title only passes" "^gh pr edit 5 --title build: y" edit 5 --title "build: y"
allow "edit of labels only passes" "^gh pr edit 5 --add-label x" edit 5 --add-label x

# check reads stdin
rc=0
scripts/pr.sh check - <"$tmp/good.md" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 0 ]; then ok "check reads a good body from stdin"; else bad "check stdin good (rc=$rc)"; fi
rc=0
scripts/pr.sh check - <"$tmp/bad.md" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then ok "check refuses a bad body from stdin"; else bad "check stdin bad (rc=$rc)"; fi

echo "$pass passed, $failed failed"
[ "$failed" = 0 ]
