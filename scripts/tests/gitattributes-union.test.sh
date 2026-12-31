#!/usr/bin/env bash
# Test that two branches which each add a row to scripts/README.md merge with no conflict. Run: scripts/tests/gitattributes-union.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ATTRS="$HERE/../../.gitattributes"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/gitattributes-union.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t

fails=0
fail() { echo "FAIL: $*" >&2; fails=$((fails + 1)); }

git init -q -b main "$tmp/repo"
cd "$tmp/repo"
mkdir scripts docs
cp "$ATTRS" .gitattributes

check_file() {
  local file="$1" head="$2" row_a="$3" row_b="$4"
  printf '%s\n' "$head" "$5" > "$file"
  git add -A && git commit -q -m base
  local base
  base="$(git rev-parse HEAD)"
  git switch -q -c "a-$file" && printf '%s\n' "$head" "$row_a" "$5" > "$file" && git commit -qam a
  git switch -q main && git switch -q -c "b-$file" "$base" && printf '%s\n' "$head" "$row_b" "$5" > "$file" && git commit -qam b
  if ! git merge -q --no-edit "a-$file" >/dev/null 2>&1; then
    fail "$file: merge conflicted"
    git merge --abort || true
  else
    grep -qF -- "$row_a" "$file" || fail "$file: row A is missing after merge"
    grep -qF -- "$row_b" "$file" || fail "$file: row B is missing after merge"
    grep -q "^<<<<<<<" "$file" && fail "$file: conflict markers left"
  fi
  git switch -q main && git reset -q --hard "$base"
}

# shellcheck disable=SC2016
check_file scripts/README.md '| Script | Purpose |' '| `a.sh` | A. |' '| `b.sh` | B. |' '| `z.sh` | Z. |'
check_file docs/GOTCHAS.md '# Gotchas' '- Gotcha from A.' '- Gotcha from B.' ''
check_file docs/PLAN.md '| Area | Decision |' '| Alpha | A. |' '| Beta | B. |' '| Zed | Z. |'
check_file docs/TESTING.md '## Commands' 'scripts/e2e.sh alpha  # A' 'scripts/e2e.sh beta  # B' 'scripts/e2e.sh zed  # Z'

# Both sides edit the same row: union keeps both versions, so the readme test must catch the duplicate.
# shellcheck disable=SC2016
printf '%s\n' '| Script | Purpose |' '| `a.sh` | Old. |' > scripts/README.md
git add -A && git commit -q -m same-base
base="$(git rev-parse HEAD)"
# shellcheck disable=SC2016
git switch -q -c same-a && printf '%s\n' '| Script | Purpose |' '| `a.sh` | New A. |' > scripts/README.md && git commit -qam same-a
# shellcheck disable=SC2016
git switch -q main && git switch -q -c same-b "$base" && printf '%s\n' '| Script | Purpose |' '| `a.sh` | New B. |' > scripts/README.md && git commit -qam same-b
if git merge -q --no-edit same-a >/dev/null 2>&1; then
  if "$HERE/readme-sorted.test.sh" scripts/README.md >/dev/null 2>&1; then
    fail "same-row edit: duplicate a.sh rows passed the readme test"
  fi
else
  fail "same-row edit: merge conflicted"
  git merge --abort || true
fi
git switch -q main

[ "$fails" -eq 0 ] || exit 1
echo "union merge ok"
