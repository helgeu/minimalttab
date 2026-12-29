#!/usr/bin/env bash
# Meta-test: every test that runs "git init" must source lib-test.sh.
# Run: scripts/tests/lib-test-sourced.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
INIT_RE='git( .*)? init( |$)'
SOURCE_RE='^[[:space:]]*(source|\.)[[:space:]].*lib-test\.sh'

# Print the name of each test in $1 that runs git init without a real source line.
offenders() {
  local f
  for f in "$1"/*.test.sh; do
    [ "$f" = "$HERE/lib-test-sourced.test.sh" ] && continue
    if grep -Eq "$INIT_RE" "$f" && ! grep -Eq "$SOURCE_RE" "$f"; then
      basename "$f"
    fi
  done
}

fails=0
while read -r name; do
  echo "FAIL: $name runs git init without sourcing lib-test.sh" >&2
  fails=$((fails + 1))
done < <(offenders "$HERE")

# Prove the check: a comment that names lib-test.sh must not count as a source line.
fx="$(mktemp -d "${TMPDIR:-/tmp}/lib-test-meta.XXXXXX")"
trap 'rm -rf "$fx"' EXIT
# shellcheck disable=SC2016
printf '# shellcheck source=scripts/tests/lib-test.sh\ngit -C "$d" init -q\n' > "$fx/bad.test.sh"
# shellcheck disable=SC2016
printf 'source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"\ngit init -q\n' > "$fx/good.test.sh"
[ "$(offenders "$fx")" = "bad.test.sh" ] || { echo "FAIL: meta-test fixture check" >&2; fails=$((fails + 1)); }

[ "$fails" -eq 0 ] || exit 1
echo "lib-test-sourced: ok"
