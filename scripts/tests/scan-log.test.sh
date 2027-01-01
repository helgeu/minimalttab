#!/usr/bin/env bash
# Tests for scripts/scan-log.sh with a fake identity: every form is found, the output holds counts only.
# Run: scripts/tests/scan-log.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCAN="$HERE/../scan-log.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/scan-log-test.XXXXXX")"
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

scan() { # <log text>; sets RC and OUT
  printf '%s\n' "$1" >"$TMP/log"
  RC=0
  OUT="$(env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" "$TMP/log" 2>&1)" || RC=$?
}
# hit <name> <log text> <label line that must show a count of 1 or more>
hit() {
  scan "$2"
  if [ "$RC" != 1 ]; then fail "$1: exit $RC, want 1"; fi
  if ! grep -qE "^$3: [1-9][0-9]*$" <<<"$OUT"; then fail "$1: no hit on '$3'"; fi
}

scan "nothing to see here: build succeeded"
[ "$RC" = 0 ] || fail "a clean log must exit 0 (got $RC)"
grep -q "0 matching lines" <<<"$OUT" || fail "a clean log must report 0 matching lines"

hit "plain" "signing with $NAME now" "identity 1, plain"
hit "quoted" "CODE_SIGN_IDENTITY=\"$NAME\"" "identity 1, quoted"
hit "shell-escaped" 'EXPANDED=Developer\ ID\ Application:\ Jane\ Doe\ (ABCDE12345)' "identity 1, shell-escaped"
hit "shell-escaped with parentheses" 'EXPANDED=Developer\ ID\ Application:\ Jane\ Doe\ \(ABCDE12345\)' "identity 1, shell-escaped with parentheses"
hit "name without team, plain" "by Developer ID Application: Jane Doe only" "name 1 without team ID, plain"
hit "name without team, escaped" 'x=Developer\ ID\ Application:\ Jane\ Doe y' "name 1 without team ID, shell-escaped"
hit "name after type, plain" "signed by Jane Doe today" "name 1 after the certificate type, plain"
hit "name after type, escaped" 'signed=Jane\ Doe' "name 1 after the certificate type, shell-escaped"
hit "first name part" "hello Jane" "name 1 part 1"
hit "last name part" "hello Doe" "name 1 part 2"
hit "team ID" "team ABCDE12345 here" "team ID 1"
hit "hash as listed" "cert $HASH used" "certificate hash 1, as listed"
hit "hash lower case" "cert $(printf '%s' "$HASH" | tr 'A-F' 'a-f') used" "certificate hash 1, lower case"
hit "team ID in lower case" "team abcde12345 here" "team ID 1"
hit "hash in mixed case" "cert 0123456789AbCdEf0123456789aBcDeF01234567 used" "certificate hash 1, as listed"
hit "name in lower case" "signed by jane doe today" "name 1 after the certificate type, plain"
hit "EXPANDED_CODE_SIGN_IDENTITY_NAME in lower case" "expanded_code_sign_identity_name = x" "EXPANDED_CODE_SIGN_IDENTITY_NAME"
hit "EXPANDED_CODE_SIGN_IDENTITY_NAME" "EXPANDED_CODE_SIGN_IDENTITY_NAME = x" "EXPANDED_CODE_SIGN_IDENTITY_NAME"

# A name part matches in the exact case only.
scan "hello jane, bye"
[ "$RC" = 0 ] || fail "a name part in another case must not count (got $RC)"

# A count is a number of lines.
scan "$(printf '%s\n%s\n%s' "team ABCDE12345" "x" "again ABCDE12345")"
grep -qE "^team ID 1: 2$" <<<"$OUT" || fail "two lines must count 2"

# The output holds counts only: no value of the identity.
scan "a $NAME b
Developer\\ ID\\ Application:\\ Jane\\ Doe\\ \\(ABCDE12345\\)
$HASH
EXPANDED_CODE_SIGN_IDENTITY_NAME"
for value in Jane Doe ABCDE12345 "$HASH" "Developer ID"; do
  if grep -qF -- "$value" <<<"$OUT"; then fail "the output holds a value ('${value:0:4}...')"; fi
done

# stdin
RC=0
OUT="$(printf 'team ABCDE12345\n' | env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" - 2>&1)" || RC=$?
[ "$RC" = 1 ] || fail "stdin with a hit must exit 1 (got $RC)"
RC=0
OUT="$(printf 'clean\n' | env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" - 2>&1)" || RC=$?
[ "$RC" = 0 ] || fail "clean stdin must exit 0 (got $RC)"

# usage and failures
RC=0
env PATH="$TMP/bin:$PATH" "$SCAN" >/dev/null 2>&1 || RC=$?
[ "$RC" = 2 ] || fail "no argument must exit 2 (got $RC)"
RC=0
env PATH="$TMP/bin:$PATH" "$SCAN" "$TMP/missing.log" >/dev/null 2>&1 || RC=$?
[ "$RC" = 2 ] || fail "a missing log must exit 2 (got $RC)"
RC=0
env PATH="$TMP/bin:$PATH" "$SCAN" --bogus >/dev/null 2>&1 || RC=$?
[ "$RC" = 2 ] || fail "an unknown option must exit 2 (got $RC)"

# --keychain goes to security
: >"$TMP/security.args"
printf 'clean\n' >"$TMP/log"
env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" --keychain "$TMP/k.keychain-db" "$TMP/log" >/dev/null 2>&1 || true
grep -qF "$TMP/k.keychain-db" "$TMP/security.args" || fail "--keychain must reach security"

# A name part shorter than 3 characters is no form (it would match too much text).
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
printf '  1) 0123456789ABCDEF0123456789ABCDEF01234567 "Developer ID Application: Jo Smith (QRSTU67890)"\n'
FAKE
scan "hello Jo, bye"
[ "$RC" = 0 ] || fail "a 2-character name part must not count (got $RC)"
scan "hello Smith, bye"
[ "$RC" = 1 ] || fail "a longer name part must count (got $RC)"

# No identity known: fail closed. APPLE_TEAM_ID alone is enough to scan.
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
echo "0 valid identities found"
FAKE
printf 'team ZZZZZ99999\n' >"$TMP/log"
RC=0
env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" "$TMP/log" >/dev/null 2>&1 || RC=$?
[ "$RC" = 2 ] || fail "no identity must exit 2 (got $RC)"
RC=0
OUT="$(env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID=ZZZZZ99999 "$SCAN" "$TMP/log" 2>&1)" || RC=$?
[ "$RC" = 1 ] || fail "a team ID from APPLE_TEAM_ID must be found (got $RC)"
grep -qF "ZZZZZ99999" <<<"$OUT" && fail "the output holds the team ID"

if [ "$fails" -eq 0 ]; then echo "scan-log tests ok"; fi
exit "$fails"
