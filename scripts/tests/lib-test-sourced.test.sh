#!/usr/bin/env bash
# Meta-test: every test that runs "git init" must source lib-test.sh.
# Run: scripts/tests/lib-test-sourced.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
fails=0
for f in "$HERE"/*.test.sh; do
  [ "$f" = "$HERE/lib-test-sourced.test.sh" ] && continue
  if grep -q 'git init' "$f" && ! grep -q 'lib-test\.sh' "$f"; then
    echo "FAIL: $(basename "$f") runs git init without sourcing lib-test.sh" >&2
    fails=$((fails + 1))
  fi
done
[ "$fails" -eq 0 ] || exit 1
echo "lib-test-sourced: ok"
