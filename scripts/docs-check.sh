#!/usr/bin/env bash
# Check the prose that a change adds to README.md, AGENTS.md and docs/**/*.md.
# Usage: docs-check.sh [base-ref]      (default: origin/main)
#        docs-check.sh --all           (every line of every tracked Markdown file)
# Vale checks the changed files. Only alerts on added or changed lines count, so old
# text never blocks new work. Committed, staged, unstaged and new files are all seen.
# --all skips these tracked files: the vendored Vale package (.vale/styles), the files that
# "bd setup" generates (.beads/, .agents/skills/beads), CLAUDE.md (a symlink to AGENTS.md)
# and test fixtures (scripts/tests/fixtures). It prints a summary per file and per rule.
# Exit 0 when clean, 1 on alerts, 2 when the check cannot run.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONFIG="${DOCS_CHECK_CONFIG:-$HERE/../.vale/vale.ini}"
mode=changed
if [ "${1:-}" = "--all" ]; then mode=all; fi
base="${1:-origin/main}"
scope=(README.md AGENTS.md 'docs/*.md')

die() { echo "docs-check: $*" >&2; exit 2; }
command -v vale >/dev/null || die "vale is not installed (nix provides it; CI installs it)"
command -v node >/dev/null || die "node is not installed"
[ -f "$CONFIG" ] || die "no Vale config at $CONFIG"

cd "$(git rev-parse --show-toplevel)"

tmp="$(mktemp -d "${TMPDIR:-/tmp}/docs-check.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

if [ "$mode" = all ]; then
  files=()
  while IFS= read -r f; do
    [ -f "$f" ] && [ ! -L "$f" ] && files+=("$f")
  done < <(git ls-files '*.md' ':!:.vale/styles' ':!:.beads' ':!:.agents/skills/beads' ':!:scripts/tests/fixtures')
  [ "${#files[@]}" -gt 0 ] || { echo "docs-check: no Markdown files"; exit 0; }
  rc=0
  vale --config="$CONFIG" --output=JSON "${files[@]}" >"$tmp/vale.json" 2>"$tmp/vale.err" || rc=$?
  [ "$rc" -le 1 ] || { cat "$tmp/vale.err" >&2; die "vale failed"; }
  node "$HERE/docs-alerts.mjs" --all "$tmp/vale.json" && exit 0
  exit 1
fi

mb="$(git merge-base "$base" HEAD)" || die "no merge base with $base"

git diff -U0 -M --no-color --no-ext-diff "$mb" -- "${scope[@]}" >"$tmp/diff"
while IFS= read -r f; do
  git diff -U0 --no-color --no-ext-diff --no-index /dev/null "$f" >>"$tmp/diff" || true
done < <(git ls-files --others --exclude-standard -- "${scope[@]}")

files=()
while IFS= read -r f; do
  [ -f "$f" ] && files+=("$f")
done < <(sed -n 's|^+++ b/||p' "$tmp/diff" | sort -u)

if [ "${#files[@]}" -eq 0 ]; then
  echo "docs-check: no changed docs"
  exit 0
fi

rc=0
vale --config="$CONFIG" --output=JSON "${files[@]}" >"$tmp/vale.json" 2>"$tmp/vale.err" || rc=$?
[ "$rc" -le 1 ] || { cat "$tmp/vale.err" >&2; die "vale failed"; }

if ! node "$HERE/docs-alerts.mjs" "$tmp/diff" "$tmp/vale.json"; then
  exit 1
fi
echo "docs-check: ${#files[@]} changed file(s) clean"
