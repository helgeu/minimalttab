#!/usr/bin/env bash
# Tests for scripts/redact.sh with a fake identity: every form becomes a placeholder.
# Run: scripts/tests/redact.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REDACT="$HERE/../redact.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/redact-test.XXXXXX")"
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

# redact: stdin -> stdout. It runs in a subshell when used in a pipe, so it writes the exit code to $TMP/rc; read it with rc.
redact() {
  local r=0
  env PATH="$TMP/bin:$PATH" TMPDIR="$TMP" APPLE_TEAM_ID="" "$REDACT" "$@" 2>"$TMP/err" || r=$?
  echo "$r" >"$TMP/rc"
}
rc() { RC="$(<"$TMP/rc")"; }
# want <name> <input> <expected output>
want() {
  local got
  got="$(printf '%s\n' "$2" | redact)"
  rc
  if [ "$RC" != 0 ]; then fail "$1: exit $RC"; fi
  if [ "$got" != "$3" ]; then fail "$1: got '$got', want '$3'"; fi
}

want "plain" "signing with $NAME now" "signing with <signing identity> now"
want "quoted" "CODE_SIGN_IDENTITY=\"$NAME\"" 'CODE_SIGN_IDENTITY=<signing identity>'
want "shell-escaped" 'E=Developer\ ID\ Application:\ Jane\ Doe\ (ABCDE12345)' "E=<signing identity>"
want "shell-escaped with parentheses" 'E=Developer\ ID\ Application:\ Jane\ Doe\ \(ABCDE12345\)' "E=<signing identity>"
want "name without team" "by Developer ID Application: Jane Doe only" "by <signing identity name> only"
want "name without team, escaped" 'x=Developer\ ID\ Application:\ Jane\ Doe y' "x=<signing identity name> y"
want "name after the type" "signed by Jane Doe today" "signed by <signing identity name> today"
want "name after the type, escaped" 'signed=Jane\ Doe' "signed=<signing identity name>"
want "one name part" "hello Jane and Doe" "hello <name part> and <name part>"
want "team ID" "team ABCDE12345 here" "team <team ID> here"
want "hash" "cert $HASH used" "cert <certificate hash> used"
want "hash in lower case" "cert $(printf '%s' "$HASH" | tr 'A-F' 'a-f') used" "cert <certificate hash> used"
want "team ID in lower case" "team abcde12345 here" "team <team ID> here"
want "hash in mixed case" "cert 0123456789AbCdEf0123456789aBcDeF01234567 used" "cert <certificate hash> used"
want "name in lower case" "signed by jane doe today" "signed by <signing identity name> today"
want "name in upper case" "signed by JANE DOE today" "signed by <signing identity name> today"
want "full identity in lower case" "x developer id application: jane doe (abcde12345) y" "x <signing identity> y"
want "a name part in another case is left alone" "hello jane and JANE" "hello jane and JANE"
want "two values on one line" "$HASH and ABCDE12345 and $HASH" "<certificate hash> and <team ID> and <certificate hash>"
want "one value twice on a line" "ABCDE12345 and ABCDE12345" "<team ID> and <team ID>"
want "text without values is unchanged" "  indented line, a/b (c) \$x  " "  indented line, a/b (c) \$x  "

# Blank lines and a missing final newline stay as they are.
got="$(printf 'a\n\nABCDE12345' | redact; printf '.')"
if [ "$got" != $'a\n\n<team ID>\n.' ]; then fail "blank lines and the last line: got '$got'"; fi

# No value of the identity is left in a mixed input.
out="$(printf '%s\n' "$NAME" 'x\ Jane\ Doe' "$HASH" 'ABCDE12345' 'Jane Doe' | redact)"
for value in Jane Doe ABCDE12345 "$HASH" "Developer ID"; do
  if grep -qF -- "$value" <<<"$out"; then fail "a value is left in the output ('${value:0:4}...')"; fi
done

# --keychain goes to security
: >"$TMP/security.args"
printf 'x\n' | redact --keychain "$TMP/k.keychain-db" >/dev/null
grep -qF "$TMP/k.keychain-db" "$TMP/security.args" || fail "--keychain must reach security"

# No identity known: exit 2 and nothing on stdout. APPLE_TEAM_ID alone is enough.
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
echo "0 valid identities found"
FAKE
out="$(printf 'team ZZZZZ99999\n' | redact)"
rc
if [ "$RC" != 2 ] || [ -n "$out" ]; then fail "no identity must exit 2 with no output (rc=$RC, out='$out')"; fi
out="$(printf 'team ZZZZZ99999\n' | env PATH="$TMP/bin:$PATH" APPLE_TEAM_ID=ZZZZZ99999 "$REDACT")"
if [ "$out" != "team <team ID>" ]; then fail "APPLE_TEAM_ID must be redacted (got '$out')"; fi

# An identity with an empty name makes empty needles; they must do no harm.
cat >"$TMP/bin/security" <<'FAKE'
#!/usr/bin/env bash
printf '  1) 0123456789ABCDEF0123456789ABCDEF01234567 ""\n'
FAKE
out="$(printf 'abc\n' | redact)"
rc
if [ "$RC" != 0 ] || [ "$out" != "abc" ]; then fail "empty identity name: rc=$RC out='$out'"; fi

# usage
redact --bogus </dev/null >/dev/null
rc
[ "$RC" = 2 ] || fail "an unknown option must exit 2 (got $RC)"

# The needle file is gone after the run.
if ls "$TMP"/redact.* >/dev/null 2>&1; then fail "the temp dir of redact.sh was left behind"; fi

if [ "$fails" -eq 0 ]; then echo "redact tests ok"; fi
exit "$fails"
