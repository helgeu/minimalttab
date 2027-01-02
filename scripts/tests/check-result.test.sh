#!/usr/bin/env bash
# Tests that check.sh ends with one CHECK line and writes it to the git dir.
# Run: scripts/tests/check-result.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/check-result-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
ok() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fails=$((fails + 1)); }

R="$TMP/repo"
mkdir -p "$R/scripts" "$R/.opencode/plugins/guards"
cp "$HERE/../check.sh" "$HERE/../lib.sh" "$R/scripts/"
for s in gen format build build-harness test warning-gate check-guards check-union-dupes gitleaks-tree docs-check; do
  printf '#!/usr/bin/env bash\nexit 0\n' >"$R/scripts/$s.sh"
done
mkdir "$TMP/bin"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/bin/gitleaks"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/bin/shellcheck"
printf '#!/usr/bin/env bash\nexit 0\n' >"$TMP/bin/node"
chmod +x "$R"/scripts/*.sh "$TMP"/bin/*
echo "build/" >"$R/.gitignore"
export PATH="$TMP/bin:$PATH"
git -C "$R" init -q
git -C "$R" -c user.name=t -c user.email=t@t add -A
git -C "$R" -c user.name=t -c user.email=t@t commit -q -m init
sha="$(git -C "$R" rev-parse --short=7 HEAD)"

out="$("$R/scripts/check.sh" 2>&1)" && rc=0 || rc=$?
if [ "$rc" -eq 0 ]; then ok "pass exits 0"; else bad "pass exits 0"; fi
if [ "$(tail -n 1 <<<"$out")" = "CHECK: PASS $sha" ]; then ok "pass prints PASS line last"; else bad "pass line: $(tail -n 1 <<<"$out")"; fi
if [ "$(cat "$R/.git/check-result")" = "CHECK: PASS $sha" ]; then ok "pass file matches"; else bad "pass file"; fi

printf '#!/usr/bin/env bash\nexit 1\n' >"$R/scripts/build.sh"
git -C "$R" -c user.name=t -c user.email=t@t commit -q -am failing-build
sha="$(git -C "$R" rev-parse --short=7 HEAD)"
out="$("$R/scripts/check.sh" 2>&1)" && rc=0 || rc=$?
if [ "$rc" -eq 1 ]; then ok "fail exits 1"; else bad "fail exits 1 (got $rc)"; fi
if [ "$(tail -n 1 <<<"$out")" = "CHECK: FAIL build $sha" ]; then ok "fail prints FAIL with step"; else bad "fail line: $(tail -n 1 <<<"$out")"; fi
if [ "$(grep -c '^CHECK: ' <<<"$out")" -eq 1 ]; then ok "exactly one CHECK line"; else bad "one CHECK line"; fi
if [ "$(cat "$R/.git/check-result")" = "CHECK: FAIL build $sha" ]; then ok "fail file matches"; else bad "fail file"; fi

printf '#!/usr/bin/env bash\nexit 0\n' >"$R/scripts/build.sh"
git -C "$R" -c user.name=t -c user.email=t@t commit -q -am passing-build
sha="$(git -C "$R" rev-parse --short=7 HEAD)"
echo stray >"$R/untracked.txt"
out="$("$R/scripts/check.sh" 2>&1)" || true
if [ "$(tail -n 1 <<<"$out")" = "CHECK: PASS $sha-dirty" ]; then ok "dirty tree adds -dirty"; else bad "dirty line: $(tail -n 1 <<<"$out")"; fi
if [ "$(cat "$R/.git/check-result")" = "CHECK: PASS $sha-dirty" ]; then ok "dirty file matches"; else bad "dirty file"; fi

[ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
echo "all passed"
