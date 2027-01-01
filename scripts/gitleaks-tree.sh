#!/usr/bin/env bash
# Scan the working tree (tracked and new, not ignored files) with gitleaks in dir mode.
# Why: git mode scans the added lines of each commit. A squash commit adds a file as one run,
# so a rule can match there that no branch commit matched (mtt-zp3.149).
# Usage: scripts/gitleaks-tree.sh [repo-dir]
set -euo pipefail
repo="$(cd "${1:-$(dirname "${BASH_SOURCE[0]}")/..}" && pwd)"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/gitleaks-tree.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/tree"
cd "$repo"
while IFS= read -r -d '' f; do
  [ -f "$f" ] || continue
  mkdir -p "$tmp/tree/$(dirname "$f")"
  cp -p "$f" "$tmp/tree/$f"
done < <(git ls-files -z --cached --others --exclude-standard)
gitleaks dir --no-banner --redact -c "$repo/.gitleaks.toml" "$tmp/tree"
