#!/usr/bin/env bash
# Tests for scripts/docs-check.sh: the changed-lines gate, each rule, the vale off markers,
# the vendored checksums, and mutation proofs.
# Run: scripts/tests/docs-check.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REAL="$(cd "$HERE/../.." && pwd)"

(cd "$REAL/.vale/styles/Microsoft" && shasum -a 256 -c ../../SHA256SUMS >/dev/null) || {
  echo "FAIL: vendored Vale files do not match .vale/SHA256SUMS" >&2
  exit 1
}

if ! command -v vale >/dev/null 2>&1; then
  echo "SKIP: vale is not installed"
  exit 0
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/docs-check-test.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
fails=0

bad='The file is written by the script; we read it.'
good='The script writes the file.'

repo="$tmp/repo"
mkdir -p "$repo/docs" "$repo/scripts"
git init -q -b main "$repo"
cp -R "$REAL/.vale" "$repo/.vale"
cp "$REAL/scripts/docs-check.sh" "$REAL/scripts/docs-alerts.mjs" "$repo/scripts/"
printf '%s\n%s\n' "$good" "$bad" >"$repo/docs/old.md"
git -C "$repo" add -A
git -C "$repo" -c commit.gpgsign=false commit -q -m init
git -C "$repo" update-ref refs/remotes/origin/main HEAD
git -C "$repo" switch -q -c topic

run() { (cd "$repo" && scripts/docs-check.sh origin/main) >"$tmp/out" 2>&1; }
expect() {
  local want="$1" name="$2" rc=0
  run || rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "FAIL: $name (exit $rc, want $want)" >&2
    sed 's/^/  | /' "$tmp/out" >&2
    fails=$((fails + 1))
  fi
}

expect 0 "no changed docs passes"
grep -q "no changed docs" "$tmp/out" || { echo "FAIL: no message for no changed docs" >&2; fails=$((fails + 1)); }

printf 'Unrelated clean line.\n' >>"$repo/docs/old.md"
expect 0 "bad sentence on an unchanged line passes"

printf '%s\n' "$bad" >"$repo/docs/new.md"
expect 1 "bad sentence in a new untracked file fails"
grep -q 'docs/new.md:1: \[Microsoft.Passive\]' "$tmp/out" || { echo "FAIL: output lacks file:line and rule" >&2; fails=$((fails + 1)); }
grep -q 'fix:' "$tmp/out" || { echo "FAIL: output lacks a fix hint" >&2; fails=$((fails + 1)); }

git -C "$repo" add -A
git -C "$repo" -c commit.gpgsign=false commit -q -m topic
expect 1 "bad sentence on a committed added line fails"

printf '<!-- vale off -->\n%s\n<!-- vale on -->\n' "$bad" >"$repo/docs/new.md"
expect 0 "text between vale off and vale on passes"

printf '<!-- vale off -->\n%s\n<!-- vale on -->\n%s\n' "$bad" "$bad" >"$repo/docs/new.md"
expect 1 "text after vale on is checked again"

printf '%s\n' "$good" >"$repo/docs/new.md"
git -C "$repo" mv docs/new.md docs/renamed.md
expect 0 "a renamed clean file passes"

git -C "$repo" rm -q -f docs/renamed.md
expect 0 "a deleted file passes"

# Each rule group: a sentence that breaks one rule must fail, and must pass without that rule file.
rule_case() {
  local rule="$1" text="$2" rc=0
  git -C "$repo" reset -q --hard origin/main
  git -C "$repo" clean -fdq
  printf '%s\n' "$text" >"$repo/docs/rule.md"
  run || rc=$?
  if [ "$rc" -ne 1 ] || ! grep -q "\[Microsoft.$rule\]" "$tmp/out"; then
    echo "FAIL: rule $rule did not fire on: $text" >&2
    fails=$((fails + 1))
    return
  fi
  mv "$repo/.vale/styles/Microsoft/$rule.yml" "$tmp/$rule.yml"
  rc=0
  run || rc=$?
  mv "$tmp/$rule.yml" "$repo/.vale/styles/Microsoft/$rule.yml"
  if grep -q "\[Microsoft.$rule\]" "$tmp/out"; then
    echo "FAIL: mutation survived for rule $rule (still fires without its file)" >&2
    fails=$((fails + 1))
  fi
}
rule_case Passive 'The file is written by the script.'
rule_case We 'Next, we write the file.'
rule_case Semicolon 'The script writes the file; the app reads it.'
rule_case SentenceLength 'The script writes the file and then the app reads the file and then the panel shows the list of windows that the user can pick from with the keyboard.'
rule_case Wordiness 'The script runs in order to write the file.'
rule_case Adverbs 'The script really writes the file.'
rule_case Hyphens 'The script writes a highly-rated file.'
rule_case Jargon 'The script can leverage the file.'
rule_case Foreign 'The script writes a file, i.e. the log.'
rule_case Plurals 'The script writes the file(s).'
rule_case Slashes 'The script writes the log/report now.'
rule_case FirstPerson 'I write the file.'
rule_case ExclamationPoints 'The script writes the file!'
rule_case Uppercase 'The script writes THE FILE NOW.'

# Mutation proof for the changed-lines filter: without it the unchanged bad line fails the check.
git -C "$repo" reset -q --hard origin/main
  git -C "$repo" clean -fdq
printf 'Unrelated clean line.\n' >>"$repo/docs/old.md"
expect 0 "control: unchanged bad line passes before the mutation"
cp "$repo/scripts/docs-alerts.mjs" "$tmp/alerts.orig"
grep -v 'if (lines && !lines.has(a.Line)) continue;' "$tmp/alerts.orig" >"$repo/scripts/docs-alerts.mjs"
if cmp -s "$tmp/alerts.orig" "$repo/scripts/docs-alerts.mjs"; then
  echo "FAIL: the mutation did not change docs-alerts.mjs" >&2
  fails=$((fails + 1))
fi
expect 1 "mutation: without the line filter the unchanged bad line fails"
cp "$tmp/alerts.orig" "$repo/scripts/docs-alerts.mjs"

# --all mode: every line counts, excluded files stay out, markers work, summaries print.
all="$tmp/all"
mkdir -p "$all/docs" "$all/scripts" "$all/scripts/tests/fixtures"
git init -q -b main "$all"
cp -R "$REAL/.vale" "$all/.vale"
cp "$REAL/scripts/docs-check.sh" "$REAL/scripts/docs-alerts.mjs" "$all/scripts/"
printf '%s\n%s\n' "$good" "$bad" >"$all/docs/x.md"
printf '<!-- vale off -->\n%s\n<!-- vale on -->\n%s\n' "$bad" "$good" >"$all/docs/y.md"
printf '%s\n' "$bad" >"$all/scripts/tests/fixtures/f.md"
printf '%s\n' "$bad" >"$all/.vale/README.md"
git -C "$all" add -A
git -C "$all" -c commit.gpgsign=false commit -q -m init
rc=0
(cd "$all" && scripts/docs-check.sh --all) >"$tmp/out" 2>&1 || rc=$?
[ "$rc" -eq 1 ] || { echo "FAIL: --all on an old bad line should exit 1 (got $rc)" >&2; fails=$((fails + 1)); }
grep -q 'docs/x.md:2: \[Microsoft.Passive\]' "$tmp/out" || { echo "FAIL: --all misses the old bad line" >&2; fails=$((fails + 1)); }
for want in 'Alerts per file:' 'Alerts per rule:' '^Total: '; do
  grep -q "$want" "$tmp/out" || { echo "FAIL: --all prints no '$want'" >&2; fails=$((fails + 1)); }
done
if grep -q 'docs/y.md\|fixtures/f.md' "$tmp/out"; then
  echo "FAIL: --all reports a vale-off region or an excluded file" >&2
  fails=$((fails + 1))
fi

[ "$fails" -eq 0 ] && echo "docs-check tests passed"
exit "$fails"
