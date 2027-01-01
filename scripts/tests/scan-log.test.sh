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
hit "EXPANDED_CODE_SIGN_IDENTITY_NAME in lower case" "expanded_code_sign_identity_name = x" "Xcode environment dump marker"
hit "EXPANDED_CODE_SIGN_IDENTITY_NAME" "EXPANDED_CODE_SIGN_IDENTITY_NAME = x" "Xcode environment dump marker"

# The scanner never prints the marker text: its own output, found in a public run log, is clean.
scan "EXPANDED_CODE_SIGN_IDENTITY_NAME = x
signed by $NAME"
if grep -qi "EXPANDED_CODE_SIGN_IDENTITY_NAME" <<<"$OUT"; then fail "the output holds the marker text"; fi
cp "$TMP/log" "$TMP/log.keep"
printf '%s\n' "$OUT" >"$TMP/log"
RC=0
env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" "$TMP/log" >/dev/null 2>&1 || RC=$?
[ "$RC" = 0 ] || fail "a scan of the scanner's own output must exit 0 (got $RC)"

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

# --skip-masked: values that release.yml masks are replaced in a private copy first.
# The fake identity has the forms below; the masks hold the plain, quoted, escaped and partial names and the hash.
TEAM=ABCDE12345
mscan() { # <log text> [APPLE_TEAM_ID]; sets RC and OUT
  printf '%s\n' "$1" >"$TMP/log"
  RC=0
  OUT="$(env PATH="$TMP/bin:$PATH" TMPDIR="$TMP/scratch" APPLE_TEAM_ID="${2-}" "$SCAN" --skip-masked "$TMP/log" 2>&1)" || RC=$?
}
mkdir "$TMP/scratch"
masked_ok() { # <name> <log text>: the masks cover every form in the text
  mscan "$2" "$TEAM"
  [ "$RC" = 0 ] || fail "$1: a masked form must exit 0 with --skip-masked (got $RC)"
  scan "$2"
  [ "$RC" = 1 ] || fail "$1: the form must be a hit without --skip-masked (got $RC)"
}
masked_ok "plain" "Signing Identity: $NAME"
masked_ok "plain in a codesign line" "codesign --sign $NAME --timestamp app"
masked_ok "quoted" "CODE_SIGN_IDENTITY=\"$NAME\""
masked_ok "name after the type" "Signing Identity: Jane Doe (ABCDE12345)"
masked_ok "name without team ID" "signed by Developer ID Application: Jane Doe only"
masked_ok "escaped" 'x=Developer\ ID\ Application:\ Jane\ Doe\ (ABCDE12345)'
masked_ok "escaped with parentheses" 'x=Developer\ ID\ Application:\ Jane\ Doe\ \(ABCDE12345\)'
masked_ok "escaped name without type" 'x=Jane\ Doe\ (ABCDE12345) y'
masked_ok "escaped name without team ID" 'x=Jane\ Doe y'
masked_ok "hash" "cert $HASH used"
masked_ok "team ID" "team $TEAM here"
masked_ok "all forms in one line" "$NAME $HASH $TEAM"
mscan "$(printf 'Signing Identity: %s\ncodesign --sign %s\nteam %s' "$NAME" "$HASH" "$TEAM")" "$TEAM"
grep -qE "^scan-log: --skip-masked replaced [1-9][0-9]* occurrences of [1-9][0-9]* mask values" <<<"$OUT" || fail "--skip-masked must report the counts"
grep -q "0 matching lines" <<<"$OUT" || fail "a fully masked log must report 0 matching lines"

# --skip-masked still finds every form that the masks do not cover.
unmasked() { # <name> <log text> <label>
  mscan "$2" "$TEAM"
  [ "$RC" = 1 ] || fail "$1: a form the masks miss must exit 1 (got $RC)"
  grep -qE "^$3: [1-9][0-9]*$" <<<"$OUT" || fail "$1: no hit on '$3'"
}
unmasked "a name part alone" "hello Jane" "name 1 part 1"
unmasked "the last name part alone" "hello Doe" "name 1 part 2"
unmasked "a name in lower case" "signed by jane doe today" "name 1 after the certificate type, plain"
unmasked "a hash in lower case" "cert $(printf '%s' "$HASH" | tr 'A-F' 'a-f') used" "certificate hash 1, lower case"
unmasked "the type and a name part" "Developer ID Application: Jane" "name 1 part 1"
unmasked "the marker next to a masked value" "EXPANDED_CODE_SIGN_IDENTITY_NAME = $NAME" "Xcode environment dump marker"
unmasked "an escaped name in lower case" 'x=jane\ doe y' "name 1 after the certificate type, shell-escaped"
# The plain name with the closing parenthesis cut off: the longer masks miss it, the shorter one leaves the team ID.
mscan "Developer ID Application: Jane Doe (ABCDE12345" ""
[ "$RC" = 1 ] || fail "a cut name without a team ID mask must exit 1 (got $RC)"
grep -qE "^team ID 1: [1-9]" <<<"$OUT" || fail "a cut name must leave the team ID as a hit"
# A team ID that is masked only when APPLE_TEAM_ID names it.
mscan 'x=Jane\ Doe\ \(ABCDE12345\) y' ""
[ "$RC" = 1 ] || fail "a team ID without the APPLE_TEAM_ID mask must exit 1 (got $RC)"
# Masked text next to a form that is not masked: only the second counts.
mscan "$(printf 'signed with %s\nthen hello Jane' "$NAME")" "$TEAM"
grep -qE "^name 1 part 1: 1$" <<<"$OUT" || fail "one masked and one open line must count 1"
grep -qE "^identity 1, plain: 0$" <<<"$OUT" || fail "the masked identity must count 0"
# No value in the output, and no copy of the log is left behind.
for value in Jane Doe ABCDE12345 "$HASH" "Developer ID"; do
  if grep -qF -- "$value" <<<"$OUT"; then fail "the --skip-masked output holds a value ('${value:0:4}...')"; fi
done
[ -z "$(ls -A "$TMP/scratch")" ] || fail "--skip-masked must delete its private copy"
# stdin works with --skip-masked.
RC=0
OUT="$(printf 'cert %s\n' "$HASH" | env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID="" "$SCAN" --skip-masked - 2>&1)" || RC=$?
[ "$RC" = 0 ] || fail "a masked hash on stdin must exit 0 (got $RC)"
# Masks match a literal string: text with regex characters and backslashes is not a pattern.
mscan "x=Jane.Doe and Jane+Doe" "$TEAM"
[ "$RC" = 1 ] || fail "similar text must not be masked (got $RC)"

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

# --skip-masked replaces the longest mask value first. Two placeholder identities: the name of the
# first is a prefix of the name of the second. Without the sort, the short value leaves "Corp" behind.
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
printf '  1) 1111111111111111111111111111111111111111 "Developer ID Application: Acme (T1AAAAAAAA)"\n'
printf '  2) 2222222222222222222222222222222222222222 "Developer ID Application: Acme Corp (T2BBBBBBBB)"\n'
FAKE
mscan "signed by Acme Corp today" ""
[ "$RC" = 0 ] || fail "the longer name must be masked before the shorter one (got $RC)"
mscan "signed by Acme Corp (T2BBBBBBBB) and Acme (T1AAAAAAAA)" ""
grep -q "name 2 part 2: 0" <<<"$OUT" || fail "no name part of the longer name must remain"
scan "signed by Acme Corp today"
[ "$RC" = 1 ] || fail "the same line must be a hit without --skip-masked (got $RC)"

if [ "$fails" -eq 0 ]; then echo "scan-log tests ok"; fi
exit "$fails"
