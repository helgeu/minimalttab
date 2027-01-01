#!/usr/bin/env bash
# Tests for scripts/mask-identity.sh with a fake identity: the ::add-mask:: lines hold every form that release.yml masks.
# Run: scripts/tests/mask-identity.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MASK="$HERE/../mask-identity.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/mask-identity-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

NAME="Developer ID Application: Jane Doe (ABCDE12345)"
HASH="0123456789ABCDEF0123456789ABCDEF01234567"
mkdir "$TMP/bin"
cat >"$TMP/bin/security" <<FAKE
#!/usr/bin/env bash
echo "\$*" >>"$TMP/security.args"
printf '  1) %s "%s"\n     1 valid identities found\n' "$HASH" "$NAME"
FAKE
chmod +x "$TMP/bin/security"

RC=0
OUT="$(env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$MASK" --keychain "$TMP/k.keychain-db" 2>&1)" || RC=$?
[ "$RC" = 0 ] || fail "a known identity must exit 0 (got $RC)"
grep -qF "$TMP/k.keychain-db" "$TMP/security.args" || fail "--keychain must reach security"

# Every line is a mask command; the values are exactly the ones the workflow masked before.
expected="$(cat <<'WANT'
::add-mask::Developer ID Application: Jane Doe (ABCDE12345)
::add-mask::"Developer ID Application: Jane Doe (ABCDE12345)"
::add-mask::Jane Doe (ABCDE12345)
::add-mask::Jane Doe
::add-mask::Developer\ ID\ Application:\ Jane\ Doe\ (ABCDE12345)
::add-mask::Developer\ ID\ Application:\ Jane\ Doe\ \(ABCDE12345\)
::add-mask::Jane\ Doe\ (ABCDE12345)
::add-mask::Jane\ Doe
::add-mask::0123456789ABCDEF0123456789ABCDEF01234567
WANT
)"
[ "$OUT" = "$expected" ] || fail "the mask lines differ from the expected list"

# APPLE_TEAM_ID adds a value.
OUT="$(env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID=ZZZZZ99999 "$MASK" --keychain "$TMP/k.keychain-db" 2>&1)"
[ "$(tail -n 1 <<<"$OUT")" = "::add-mask::ZZZZZ99999" ] || fail "APPLE_TEAM_ID must be masked"

# Bad usage and no identity: exit 2, nothing on stdout.
for args in "" "--keychain" "--bogus x" "--keychain a b"; do
  RC=0
  # shellcheck disable=SC2086 # the words are separate arguments
  OUT="$(env PATH="$TMP/bin:$PATH" "$MASK" $args 2>/dev/null)" || RC=$?
  [ "$RC" = 2 ] || fail "usage '$args' must exit 2 (got $RC)"
  [ -z "$OUT" ] || fail "usage '$args' must print nothing on stdout"
done
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
echo "0 valid identities found"
FAKE
RC=0
OUT="$(env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID=ZZZZZ99999 "$MASK" --keychain "$TMP/k.keychain-db" 2>/dev/null)" || RC=$?
[ "$RC" = 2 ] || fail "no identity must exit 2 (got $RC)"
[ -z "$OUT" ] || fail "no identity must print nothing on stdout"

if [ "$fails" -eq 0 ]; then echo "mask-identity tests ok"; fi
exit "$fails"
