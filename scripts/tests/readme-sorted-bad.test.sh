#!/usr/bin/env bash
# Prove that readme-sorted.test.sh fails on an unsorted README. Run: scripts/tests/readme-sorted-bad.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

rc=0
"$HERE/readme-sorted.test.sh" "$HERE/fixtures/readme-unsorted.md" >/dev/null 2>&1 || rc=$?
if [ "$rc" != 1 ]; then
  echo "FAIL: readme-sorted.test.sh did not fail on the unsorted fixture (rc=$rc)" >&2
  exit 1
fi
echo "readme sort test fails on the bad fixture"
