#!/usr/bin/env bash
# Tests for merge-mode.sh with a fake gh. Changes nothing on GitHub.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

pass=0
failed=0
ok() { echo "ok   $1"; pass=$((pass + 1)); }
bad() { echo "FAIL $1"; failed=$((failed + 1)); }

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/bin" "$tmp/root/scripts" "$tmp/root/.github"
cp scripts/merge-mode.sh "$tmp/root/scripts/"
cat >"$tmp/bin/gh" <<'FAKE'
#!/usr/bin/env bash
# gh api [-X PATCH] <endpoint> [--input <file>]
if [ "$1" != api ]; then echo "fake gh: unexpected $*" >&2; exit 99; fi
if [ "${2:-}" = "-X" ] && [ "$3" = PATCH ]; then
  echo "$4" >"$FAKE_DIR/patch-endpoint"
  cp "$6" "$FAKE_DIR/patch-body"
  cp "$6" "$FAKE_DIR/protection"
else
  cat "$FAKE_DIR/protection"
fi
FAKE
chmod +x "$tmp/bin/gh"
export FAKE_DIR="$tmp" PATH="$tmp/bin:$PATH" MTT_REPO=o/r
run() { "$tmp/root/scripts/merge-mode.sh" "$@"; }

run strict >/dev/null
if [ "$(<"$tmp/root/.github/merge-mode")" = strict ] && [ "$(jq -c . "$tmp/patch-body")" = '{"strict":true,"contexts":["check","lint","pr-title"]}' ] \
  && [ "$(<"$tmp/patch-endpoint")" = "repos/o/r/branches/main/protection/required_status_checks" ]; then ok "strict writes file and protection"; else bad "strict"; fi
run fast >/dev/null
if [ "$(<"$tmp/root/.github/merge-mode")" = fast ] && [ "$(jq -c . "$tmp/patch-body")" = '{"strict":false,"contexts":["lint","pr-title"]}' ]; then ok "fast writes file and protection"; else bad "fast"; fi
out="$(run status)"
if grep -q "^OK" <<<"$out"; then ok "status match"; else bad "status match: $out"; fi
echo '{"strict":true,"contexts":["pr-title","lint","check"]}' >"$tmp/protection"
rc=0
out="$(run status 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "MISMATCH" <<<"$out"; then ok "status mismatch (file fast, protection strict)"; else bad "status mismatch: $out"; fi
echo '{"strict":false,"contexts":["lint"]}' >"$tmp/protection"
rc=0
out="$(run status 2>&1)" || rc=$?
if [ "$rc" = 1 ] && grep -q "custom" <<<"$out"; then ok "status custom protection"; else bad "status custom: $out"; fi
rc=0
run bogus >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then ok "unknown mode refused"; else bad "unknown mode"; fi

echo "merge-mode tests: $pass passed, $failed failed"
[ "$failed" = 0 ]
