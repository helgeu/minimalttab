#!/usr/bin/env bash
# Test that two branches which each add a row to scripts/README.md merge with no conflict. Run: scripts/tests/gitattributes-union.test.sh
set -euo pipefail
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

[ "$fails" -eq 0 ] || exit 1
echo "union merge ok"
