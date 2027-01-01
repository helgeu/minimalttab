#!/usr/bin/env bash
# Tests that the tree scan finds a fake key stub, and skips ignored files (mtt-zp3.149).
# Run: scripts/tests/gitleaks-tree.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/gitleaks-tree-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }
if ! command -v gitleaks >/dev/null 2>&1; then echo "skip: gitleaks not installed"; exit 0; fi

# Build the markers in parts so this file holds no key stub itself.
BEGIN="-----BEGIN ""PRIVATE KEY-----"
END="-----END ""PRIVATE KEY-----"
R="$TMP/repo"
mkdir -p "$R"
cp "$HERE/../../.gitleaks.toml" "$R/"
echo "ignored/" >"$R/.gitignore"
G=(git -C "$R" -c user.name=t -c user.email=t@t)
"${G[@]}" init -q
"${G[@]}" add -A
"${G[@]}" commit -q -m init

if "$HERE/../gitleaks-tree.sh" "$R" >/dev/null 2>&1; then ok "clean tree passes"; else bad "clean tree passes"; fi

{
  echo "$BEGIN"
  printf 'A%.0s' {1..80}
  echo
  echo "$END"
} >"$R/stub.txt"
if "$HERE/../gitleaks-tree.sh" "$R" >/dev/null 2>&1; then bad "key stub fails"; else ok "key stub fails"; fi

rm "$R/stub.txt"
mkdir "$R/ignored"
{
  echo "$BEGIN"
  printf 'A%.0s' {1..80}
  echo
  echo "$END"
} >"$R/ignored/stub.txt"
if "$HERE/../gitleaks-tree.sh" "$R" >/dev/null 2>&1; then ok "ignored file skipped"; else bad "ignored file skipped"; fi

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
