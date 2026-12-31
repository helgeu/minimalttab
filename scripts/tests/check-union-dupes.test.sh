#!/usr/bin/env bash
# shellcheck disable=SC2016
# Test scripts/check-union-dupes.sh. Run: scripts/tests/check-union-dupes.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../check-union-dupes.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/union-dupes.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

"$SCRIPT" >/dev/null || fail "real repo has duplicates"

mkdir -p "$tmp/scripts" "$tmp/docs"
reset() {
  printf '| Script | Purpose |\n|---|---|\n| `a.sh` | A. |\n' > "$tmp/scripts/README.md"
  printf '# Gotchas\n- one\n- two\n' > "$tmp/docs/GOTCHAS.md"
  printf '## Decisions\n\n| Area | Decision |\n|---|---|\n| Hotkey | X. |\n| Order | Y. |\n\n## Next\n\n| Area | Decision |\n|---|---|\n| Hotkey | other table. |\n' > "$tmp/docs/PLAN.md"
  printf '## Commands\n\n```bash\nscripts/e2e.sh smoke  # a\nscripts/e2e.sh mru  # b\n```\n' > "$tmp/docs/TESTING.md"
}

reset
"$SCRIPT" "$tmp" >/dev/null || fail "clean fixture failed"

reset
sed -i.bak 's/^| Order | Y. |$/| Order | Y. |\n| Hotkey | Edited. |/' "$tmp/docs/PLAN.md"
"$SCRIPT" "$tmp" >/dev/null 2>&1 && fail "duplicate Decisions key passed"
out="$("$SCRIPT" "$tmp" 2>&1 || true)"
grep -q "duplicate Decisions keys" <<<"$out" || fail "Decisions key not named"

reset
sed -i.bak 's/^| Order | Y. |$/| Order | Y. |\n| Order | Y. |/' "$tmp/docs/PLAN.md"
out="$("$SCRIPT" "$tmp" 2>&1 || true)"
grep -q "docs/PLAN.md: duplicate rows" <<<"$out" || fail "duplicate PLAN row passed"

reset
printf '| `a.sh` | A. |\n' >> "$tmp/scripts/README.md"
out="$("$SCRIPT" "$tmp" 2>&1 || true)"
grep -q "scripts/README.md: duplicate rows" <<<"$out" || fail "duplicate README row passed"

reset
printf -- '- one\n' >> "$tmp/docs/GOTCHAS.md"
out="$("$SCRIPT" "$tmp" 2>&1 || true)"
grep -q "docs/GOTCHAS.md: duplicate rows" <<<"$out" || fail "duplicate GOTCHAS bullet passed"

reset
sed -i.bak 's/^scripts\/e2e.sh mru  # b$/scripts\/e2e.sh mru  # b\nscripts\/e2e.sh smoke  # edited/' "$tmp/docs/TESTING.md"
out="$("$SCRIPT" "$tmp" 2>&1 || true)"
grep -q "duplicate e2e scenarios" <<<"$out" || fail "duplicate e2e scenario passed"
echo "check-union-dupes test ok"
