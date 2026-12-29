#!/usr/bin/env bash
# Tests for scripts/setup-signing.sh with stubs for openssl, security, gh, xcrun, open and uname on PATH.
# The script never touches Apple or GitHub here. Run: scripts/tests/setup-signing.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../setup-signing.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/setup-signing-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

fail() {
  echo "FAIL: $*" >&2
  fails=$((fails + 1))
}

APP_PW="APPPW-SECRET-123"
STUB_P12_PW="STUBPASSWORDabcdefghijKLMN"

# Core tools the script needs; everything else comes from the stubs.
make_bin() {
  local bin="$1"
  shift
  mkdir -p "$bin"
  local t
  for t in bash env cat grep tr head find mktemp rm sleep dirname basename ls mkdir sed; do
    ln -sf "$(command -v "$t")" "$bin/$t"
  done
  local name
  for name in "$@"; do
    case "$name" in
      uname) cat >"$bin/uname" <<'EOF'
#!/usr/bin/env bash
echo "${STUB_UNAME:-Darwin}"
EOF
        ;;
      openssl) cat >"$bin/openssl" <<'EOF'
#!/usr/bin/env bash
echo "openssl $*" >>"$STUB_LOG/argv.log"
sub="${1:-}"
out=""
inp=""
prev=""
for a in "$@"; do
  [ "$prev" = "-out" ] && out="$a"
  [ "$prev" = "-in" ] && inp="$a"
  prev="$a"
done
case "$sub" in
  version) echo "OpenSSL 3.2.0 23 Nov 2023" ;;
  genrsa) echo "PRIVATE-KEY-A" >"$out" ;;
  req) echo "CSR" >"$out" ;;
  x509)
    case " $* " in
      *" -pubkey "*) cat "$inp" ;;
      *" -subject "*) echo "subject=UID=TEAM123456,CN=Developer ID Application: Test Person (TEAM123456),OU=TEAM123456,O=Test Person,C=NO" ;;
      *) cat "$inp" >"$out" ;;
    esac
    ;;
  pkey) echo "PUB-A" ;;
  rand) echo "STUBPASSWORD/abc+defghij=KLMN" ;;
  pkcs12) echo "P12" >"$out" ;;
  base64) echo "B64DATA" ;;
esac
EOF
        ;;
      security) cat >"$bin/security" <<'EOF'
#!/usr/bin/env bash
echo "security $*" >>"$STUB_LOG/argv.log"
if [ "$1" = "find-identity" ]; then
  echo '  1) ABCDEF "Developer ID Application: Test Person (TEAM123456)"'
fi
EOF
        ;;
      gh) cat >"$bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG/argv.log"
if [ "${1:-}" = "secret" ] && [ "${2:-}" = "set" ]; then
  cat >"$STUB_LOG/secret.$3"
  [ "${STUB_GH_FAIL:-}" = "$3" ] && exit 1
fi
exit 0
EOF
        ;;
      xcrun) cat >"$bin/xcrun" <<'EOF'
#!/usr/bin/env bash
echo "xcrun $*" >>"$STUB_LOG/argv.log"
exit 0
EOF
        ;;
      open) cat >"$bin/open" <<'EOF'
#!/usr/bin/env bash
echo "open $*" >>"$STUB_LOG/argv.log"
EOF
        ;;
    esac
    chmod +x "$bin/$name"
  done
}

ALL="uname openssl security gh xcrun open"
# shellcheck disable=SC2086
make_bin "$TMP/bin" $ALL

# run <name> <stdin-text> <args...>: sets rc, out, and fresh $LOG / $WORK dirs.
run() {
  local name="$1" input="$2"
  shift 2
  LOG="$TMP/$name/log"
  WORK="$TMP/$name/tmp"
  HOMEDIR="$TMP/$name/home"
  mkdir -p "$LOG" "$WORK" "$HOMEDIR/Downloads"
  rc=0
  printf '%b' "$input" | env PATH="${RUN_PATH:-$TMP/bin}" TMPDIR="$WORK" HOME="$HOMEDIR" STUB_LOG="$LOG" \
    MTT_SIGNING_KEYCHAIN="$HOMEDIR/login.keychain-db" "$SCRIPT" "$@" >"$TMP/$name/out" 2>&1 || rc=$?
  out="$(cat "$TMP/$name/out")"
}

expect_rc() {
  local want="$1" name="$2"
  [ "$rc" -eq "$want" ] || fail "$name (exit $rc, want $want): $out"
}
expect_out() {
  [[ "$out" == *"$1"* ]] || fail "$2: output lacks '$1'"
}
expect_no_tmp() {
  local left
  left="$(find "$WORK" -mindepth 1 | head -n 1)"
  [ -z "$left" ] || fail "$1: temp dir left behind: $left"
}

input="me@example.com\n\n$APP_PW\nn\n"

# ---- preflight failures ----
for missing in openssl security gh xcrun; do
  others=""
  for t in $ALL; do [ "$t" = "$missing" ] || others="$others $t"; done
  # shellcheck disable=SC2086
  make_bin "$TMP/bin-no-$missing" $others
  RUN_PATH="$TMP/bin-no-$missing" run "pre-$missing" "" --dry-run
  expect_rc 1 "missing $missing"
  expect_out "$missing is missing" "missing $missing"
done
STUB_UNAME=Linux run pre-linux "" --dry-run
expect_rc 1 "not macOS"
expect_out "needs macOS" "not macOS"

# ---- dry run changes nothing ----
run dry "" --dry-run
expect_rc 0 "dry run"
expect_out "Nothing changed" "dry run"
[ ! -e "$LOG/argv.log" ] || fail "dry run called a tool: $(cat "$LOG/argv.log")"
expect_no_tmp "dry run"

# ---- full run: secrets through stdin only ----
printf 'PUB-A\n' >"$TMP/good.cer"
run ok "$input" --cer "$TMP/good.cer"
expect_rc 0 "full run"
for n in MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID APPLE_ID NOTARY_APP_PASSWORD; do
  [ -f "$LOG/secret.$n" ] || fail "secret $n not set"
done
[ "$(cat "$LOG/secret.NOTARY_APP_PASSWORD")" = "$APP_PW" ] || fail "NOTARY_APP_PASSWORD value wrong"
[ "$(cat "$LOG/secret.APPLE_TEAM_ID")" = "TEAM123456" ] || fail "APPLE_TEAM_ID value wrong"
[ "$(cat "$LOG/secret.APPLE_ID")" = "me@example.com" ] || fail "APPLE_ID default wrong"
[ "$(cat "$LOG/secret.MACOS_CERT_P12_PASSWORD")" = "STUBPASSWORDabcdefghijKLMN" ] || fail "p12 password not stripped/passed: $(cat "$LOG/secret.MACOS_CERT_P12_PASSWORD")"
for secret in "$APP_PW" "$STUB_P12_PW" "B64DATA"; do
  if grep -qF "$secret" "$LOG/argv.log"; then fail "secret value in argv: $secret"; fi
  if grep -qF "$secret" "$TMP/ok/out"; then fail "secret value in output: $secret"; fi
done
grep -q 'gh secret set MACOS_CERT_P12_BASE64$' "$LOG/argv.log" || fail "gh argv shape"
grep -q -- '-legacy' "$LOG/argv.log" || fail "OpenSSL 3 needs -legacy for pkcs12"
grep -q 'security import .* -T /usr/bin/codesign' "$LOG/argv.log" || fail "key import without -T codesign"
grep -q -- '-P ' "$LOG/argv.log" && fail "security import used -P"
grep -q 'notarytool history --keychain-profile minimalttab-notary' "$LOG/argv.log" || fail "notary profile not tested"
expect_no_tmp "success"
[ -f "$TMP/good.cer" ] || fail "answer n must keep the downloaded cer"

# ---- answer y deletes the downloaded cer ----
printf 'PUB-A\n' >"$TMP/del.cer"
run del "me@example.com\n\n$APP_PW\ny\n" --cer "$TMP/del.cer"
expect_rc 0 "delete cer"
[ ! -e "$TMP/del.cer" ] || fail "answer y must delete the cer"

# ---- skip flags ----
run skip "me@example.com\nn\n" --cer "$TMP/good.cer" --skip-notary --skip-secrets
expect_rc 0 "skip flags"
grep -q 'xcrun notarytool' "$LOG/argv.log" && fail "--skip-notary ran notarytool"
[ -z "$(find "$LOG" -name 'secret.*')" ] || fail "--skip-secrets set a secret"
expect_no_tmp "skip flags"

# ---- failure still removes the temp dir ----
STUB_GH_FAIL=APPLE_ID run fail "$input" --cer "$TMP/good.cer"
expect_rc 1 "gh failure"
expect_out "gh secret set APPLE_ID failed" "gh failure"
expect_no_tmp "failure"

# ---- cert and key mismatch ----
printf 'PUB-B\n' >"$TMP/bad.cer"
run mismatch "$input" --cer "$TMP/bad.cer"
expect_rc 1 "mismatch"
expect_out "does not match the private key" "mismatch"
grep -q '^security import' "$LOG/argv.log" && fail "mismatch still imported into the keychain"
[ -z "$(find "$LOG" -name 'secret.*')" ] || fail "mismatch set a secret"
expect_no_tmp "mismatch"

# ---- Team ID from a fixture subject ----
subject='UID=ABCDE12345,CN=Developer ID Application: Test Person (ABCDE12345),OU=ABCDE12345,O=Test Person,C=NO'
team="$(
  # shellcheck source=scripts/setup-signing.sh
  source "$SCRIPT"
  team_id_from_subject "$subject"
)"
[ "$team" = "ABCDE12345" ] || fail "team id parsed as '$team'"
if (
  # shellcheck source=scripts/setup-signing.sh
  source "$SCRIPT"
  team_id_from_subject "CN=No Team,O=X"
); then fail "subject without OU must fail"; fi

# ---- unknown flag ----
run badflag "" --bogus
expect_rc 1 "unknown flag"

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "setup-signing tests ok"
