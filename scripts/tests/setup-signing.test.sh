#!/usr/bin/env bash
# Tests for scripts/setup-signing.sh with stubs for openssl, security, gh, xcrun, open and uname on PATH (the real expect drives a stub notarytool prompt in a pty).
# The script never touches Apple or GitHub here. Run: scripts/tests/setup-signing.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../setup-signing.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/setup-signing-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
EXPECT_BIN="$(command -v expect || true)"
if [ -z "$EXPECT_BIN" ]; then
  echo "SKIP: expect tests (expect not found)"
  exit 0
fi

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
  for t in bash env cat grep tr head find mktemp rm sleep dirname basename ls mkdir sed awk cp touch cut; do
    ln -sf "$(command -v "$t")" "$bin/$t"
  done
  local name
  for name in "$@"; do
    case "$name" in
      expect) ln -sf "$EXPECT_BIN" "$bin/expect" ;;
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
body() { grep -v -- '-----' "$1" | tr -d '\n'; }
case "$sub" in
  version) echo "OpenSSL 3.2.0 23 Nov 2023" ;;
  genrsa) printf -- '-----BEGIN %s KEY-----\nPRIVATE-KEY-A\n-----END %s KEY-----\n' PRIVATE PRIVATE >"$out" ;;
  req) echo "CSR" >"$out" ;;
  x509)
    if grep -q GARBAGE "$inp" 2>/dev/null; then exit 1; fi
    case " $* " in
      *" -pubkey "*) body "$inp"; echo ;;
      *" -fingerprint "*) echo "sha1 Fingerprint=${STUB_FP:-AA:BB:CC:DD:EE:FF:00:11:22:33:44:55:66:77:88:99:AA:BB:CC:DD}" ;;
      *" -subject "*) echo "subject=UID=TEAM123456,CN=Developer ID Application: Test Person (TEAM123456),OU=TEAM123456,O=Test Person,C=NO" ;;
      *) cat "$inp" >"$out" ;;
    esac
    ;;
  pkey) p="$(body "$inp")"; echo "PUB-${p#PRIVATE-KEY-}" ;;
  rand) echo "STUBPASSWORD/abc+defghij=KLMN" ;;
  pkcs12)
    case " $* " in
      *" -export "*)
        [ -z "${STUB_P12_FAIL:-}" ] || exit 1
        echo "P12" >"$out"
        ;;
      *) printf -- '-----BEGIN CERTIFICATE-----\nPUB-A\n-----END CERTIFICATE-----\n-----BEGIN %s KEY-----\nPRIVATE-KEY-A\n-----END %s KEY-----\n' PRIVATE PRIVATE >"$out" ;;
    esac
    ;;
  rsa) ;;
  base64) echo "B64DATA" ;;
  dgst) echo "abcdef0123456789abcdef0123456789abcdef01 *stdin" ;;
esac
EOF
        ;;
      security) cat >"$bin/security" <<'EOF'
#!/usr/bin/env bash
echo "security $*" >>"$STUB_LOG/argv.log"
hash="${STUB_HASH:-AABBCCDDEEFF00112233445566778899AABBCCDD}"
case "$1" in
  import)
    case " $* " in
      *" -t cert "*) touch "$STUB_LOG/cert.imported" ;;
      *" -f openssl "*)
        if grep -q 'BEGIN PRIVATE KEY' "$2"; then echo "SecKeychainItemImport: Unknown format in import." >&2; exit 1; fi
        ;;
    esac
    ;;
  export)
    prev=""
    for a in "$@"; do
      [ "$prev" = "-o" ] && echo "P12EXPORT" >"$a"
      prev="$a"
    done
    ;;
  find-identity)
    [ -z "${STUB_NOID:-}" ] || exit 0
    if [ -f "$STUB_LOG/cert.imported" ] || [ -n "${STUB_PREEXISTING:-}" ]; then
      if [ -n "${STUB_INVALID:-}" ] && [[ " $* " == *" -v "* ]]; then exit 0; fi
      echo "  1) $hash \"Developer ID Application: Test Person (TEAM123456)\""
    fi
    ;;
esac
EOF
        ;;
      gh) cat >"$bin/gh" <<'EOF'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG/argv.log"
if [ "${1:-}" = "api" ] && [ -n "${STUB_NO_ENV:-}" ]; then exit 1; fi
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
if [[ " $* " == *" store-credentials "* ]]; then
  case "${STUB_PROMPT:-ask}" in
    none) exit 0 ;;
    hang) sleep 5; exit 0 ;;
    reprompt) ;;
  esac
  printf 'App-specific password for me@example.com: '
  IFS= read -r -s pw </dev/tty
  printf '%s\n' "$pw" >"$STUB_LOG/notarytool.pw"
  echo
  [ -z "${STUB_STORE_ERR:-}" ] || echo "$STUB_STORE_ERR"
  if [ "${STUB_PROMPT:-}" = "reprompt" ]; then
    printf 'App-specific password for me@example.com: '
    sleep 5
    exit 0
  fi
  exit "${STUB_STORE_RC:-0}"
fi
exit 0
EOF
        ;;
      open) cat >"$bin/open" <<'EOF'
#!/usr/bin/env bash
echo "open $*" >>"$STUB_LOG/argv.log"
echo "$PPID" >"$STUB_LOG/script.pid"
if [ -n "${STUB_DROP_CER:-}" ] && [[ "$1" == *developer.apple.com* ]]; then
  if [ -n "${STUB_DROP_EXTRA:-}" ]; then printf '%s\n' "$STUB_DROP_EXTRA" >"$HOME/Downloads/aaa-other.cer"; fi
  printf '%s\n' "${STUB_DROP_CONTENT:-PUB-A}" >"$HOME/Downloads/$STUB_DROP_CER"
fi
EOF
        ;;
    esac
    if [ "$name" != "expect" ]; then chmod +x "$bin/$name"; fi
  done
}

ALL="uname openssl security gh xcrun open expect"
# shellcheck disable=SC2086
make_bin "$TMP/bin" $ALL

# prepare <name>: fresh $LOG, $WORK and $HOMEDIR.
prepare() {
  LOG="$TMP/$1/log"
  WORK="$TMP/$1/tmp"
  HOMEDIR="$TMP/$1/home"
  mkdir -p "$LOG" "$WORK" "$HOMEDIR/Downloads"
}

script_env() {
  env PATH="${RUN_PATH:-$TMP/bin}" TMPDIR="$WORK" HOME="$HOMEDIR" STUB_LOG="$LOG" \
    MTT_SIGNING_KEYCHAIN="$HOMEDIR/login.keychain-db" \
    MTT_SIGNING_WAIT_SECONDS="${W:-2}" MTT_SIGNING_POLL_SECONDS=0.2 "$@"
}

# run <name> <stdin-text> <args...>: sets rc, out; script is $RUN_SCRIPT (default the real one).
run() {
  local name="$1" input="$2"
  shift 2
  prepare "$name"
  rc=0
  printf '%b' "$input" | script_env "${RUN_SCRIPT:-$SCRIPT}" "$@" >"$TMP/$name/out" 2>&1 || rc=$?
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
expect_no_secrets() {
  [ -z "$(find "$LOG" -name 'secret.*')" ] || fail "$1: a secret was set"
}
line_of() { grep -n -- "$1" "$LOG/argv.log" | head -n 1 | cut -d: -f1; }

input="me@example.com\n\n$APP_PW\nn\n"

# ---- preflight failures ----
for missing in openssl security gh xcrun expect; do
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

# ---- the release environment must exist before any change ----
STUB_NO_ENV=1 run noenv ""
expect_rc 1 "missing environment"
expect_out "Environment \"release\" does not exist" "missing environment"
expect_no_secrets "missing environment"
[ -z "$(grep -E 'security (import|export)|genrsa' "$LOG/argv.log" || true)" ] || fail "missing environment: a change ran before the check"

# ---- help and flags ----
run help "" --help
expect_rc 0 "help"
expect_out "Usage: scripts/setup-signing.sh" "help"
expect_out "--skip-cert" "help"
run badflag "" --bogus
expect_rc 1 "unknown flag"
expect_out "unknown argument: --bogus" "unknown flag"
run both "" --cer x --skip-cert
expect_rc 1 "cer and skip-cert"
expect_out "not both" "cer and skip-cert"

# ---- dry run changes nothing ----
for flags in "" "--skip-cert" "--cer /x.cer"; do
  # shellcheck disable=SC2086
  run dry "" --dry-run $flags
  expect_rc 0 "dry run $flags"
  expect_out "Nothing changed" "dry run $flags"
  [ ! -e "$LOG/argv.log" ] || fail "dry run called a tool: $(cat "$LOG/argv.log")"
  expect_no_tmp "dry run"
  case "$flags" in
    "")
      expect_out "if you accept to reuse the existing identity: export it (export: warn" "default dry run shows the export step of the reuse path"
      [[ "$out" != *"--skip-cert:"* && "$out" != *"--cer:"* ]] || fail "default dry run must not show the flag steps"
      ;;
    *) expect_out "export: warn" "dry run $flags shows the export step" ;;
  esac
done

# ---- full run: key first, certificate secrets before notary, stdin only ----
STUB_DROP_CER=whatever-name.cer STUB_DROP_EXTRA=PUB-B run ok "$input"
expect_rc 0 "full run"
expect_out "whatever-name.cer" "any .cer name, matched by public key"
for n in MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID APPLE_ID NOTARY_APP_PASSWORD; do
  [ -f "$LOG/secret.$n" ] || fail "secret $n not set"
done
[ "$(cat "$LOG/secret.NOTARY_APP_PASSWORD")" = "$APP_PW" ] || fail "NOTARY_APP_PASSWORD value wrong"
[ "$(cat "$LOG/secret.APPLE_TEAM_ID")" = "TEAM123456" ] || fail "APPLE_TEAM_ID value wrong"
[ "$(cat "$LOG/secret.APPLE_ID")" = "me@example.com" ] || fail "APPLE_ID default wrong"
[ "$(cat "$LOG/secret.MACOS_CERT_P12_PASSWORD")" = "$STUB_P12_PW" ] || fail "p12 password wrong: $(cat "$LOG/secret.MACOS_CERT_P12_PASSWORD")"
if grep -qF -- "$APP_PW" "$LOG/argv.log"; then fail "app-specific password in argv"; fi
[ "$(cat "$LOG/notarytool.pw")" = "$APP_PW" ] || fail "notarytool prompt did not get the password through expect"
[ "$(cat "$LOG/secret.NOTARY_APP_PASSWORD")" = "$(cat "$LOG/notarytool.pw")" ] || fail "validated value must be the secret value"
grep -q 'xcrun notarytool store-credentials minimalttab-notary --apple-id me@example.com --team-id TEAM123456$' "$LOG/argv.log" || fail "store-credentials must run without --password"
for secret in "$STUB_P12_PW" "B64DATA"; do
  if grep -qF "$secret" "$LOG/argv.log"; then fail "secret value in argv: $secret"; fi
  if grep -qF "$secret" "$TMP/ok/out"; then fail "secret value in output: $secret"; fi
done
if grep -qF "$APP_PW" "$TMP/ok/out"; then fail "app-specific password in output"; fi
if grep -q '^NOTE: the script added a private key' "$TMP/ok/out"; then fail "no key note on success"; fi
grep -q 'gh secret set MACOS_CERT_P12_BASE64 --env release$' "$LOG/argv.log" || fail "gh argv shape"
for n in MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID APPLE_ID NOTARY_APP_PASSWORD; do
  grep -q "gh secret set $n --env release\$" "$LOG/argv.log" || fail "$n is not set in the release environment"
done
[ "$(grep -c 'gh secret set' "$LOG/argv.log")" = "$(grep -c 'gh secret set .* --env release$' "$LOG/argv.log")" ] || fail "a secret was set outside the release environment"
grep -q 'gh api repos/{owner}/{repo}/environments/release' "$LOG/argv.log" || fail "preflight did not check the environment"
grep -q -- '-legacy' "$LOG/argv.log" || fail "OpenSSL 3 needs -legacy for pkcs12"
if grep -Eq 'security import.* -P ' "$LOG/argv.log"; then fail "security import used -P"; fi
if grep -Eq 'security import.* -f openssl' "$LOG/argv.log"; then fail "key import used -f openssl"; fi
grep -q 'security import .* -t priv .*-T /usr/bin/codesign' "$LOG/argv.log" || fail "key import without -T codesign"
[ "$(line_of 'security import .* -t priv')" -lt "$(line_of 'open https://developer.apple.com')" ] || fail "key must be imported before the CSR upload"
[ "$(line_of 'gh secret set APPLE_TEAM_ID')" -lt "$(line_of 'notarytool store-credentials')" ] || fail "certificate secrets must be set before the notary steps"
grep -q 'notarytool history --keychain-profile minimalttab-notary' "$LOG/argv.log" || fail "notary profile not tested"
expect_no_tmp "success"
[ -f "$HOMEDIR/Downloads/whatever-name.cer" ] || fail "answer n must keep the downloaded cer"

# ---- the old key import (-f openssl) fails against a PKCS#8 key ----
sed 's/-t priv -T/-t priv -f openssl -T/' "$SCRIPT" >"$TMP/old-setup-signing.sh"
chmod +x "$TMP/old-setup-signing.sh"
RUN_SCRIPT="$TMP/old-setup-signing.sh" STUB_DROP_CER=a.cer run old "$input"
expect_rc 1 "old behaviour"
expect_out "keychain import of the private key failed" "old behaviour"

# ---- answer y deletes the downloaded cer ----
STUB_DROP_CER=del.cer run del "me@example.com\n\n$APP_PW\ny\n"
expect_rc 0 "delete cer"
[ ! -e "$HOMEDIR/Downloads/del.cer" ] || fail "answer y must delete the cer"

# ---- Downloads wait: an older file is ignored, timeout names a working command ----
prepare old-file
printf 'PUB-A\n' >"$HOMEDIR/Downloads/old.cer"
touch -t 202001010000 "$HOMEDIR/Downloads/old.cer"
rc=0
printf 'me@example.com\n' | W=1 script_env "$SCRIPT" >"$TMP/old-file/out" 2>&1 || rc=$?
out="$(cat "$TMP/old-file/out")"
expect_rc 1 "older file ignored"
expect_out "scripts/setup-signing.sh --cer <path-to-the-.cer>" "timeout message"
expect_out "safe in the keychain" "timeout message"
expect_out "Application Label ABCDEF0123456789ABCDEF0123456789ABCDEF01" "abort note names the key"
expect_out "delete that key in Keychain Access" "abort note"
expect_out '"Imported Private Key"' "abort note names the key"
grep -q 'openssl rsa -in .* -RSAPublicKey_out -outform DER' "$LOG/argv.log" || fail "label must hash the PKCS#1 RSAPublicKey"
if grep -q 'pkey .*-outform DER' "$LOG/argv.log"; then fail "label must not hash the SubjectPublicKeyInfo"; fi
grep -q 'security import .* -t priv' "$LOG/argv.log" || fail "key must be in the keychain after a timeout"
expect_no_secrets "timeout"
expect_no_tmp "timeout"

# ---- timeout, then the owner types the path ----
printf 'PUB-A\n' >"$TMP/typed.cer"
W=1 run typed "me@example.com\n$TMP/typed.cer\n\n$APP_PW\nn\n"
expect_rc 0 "typed path"
expect_out "typed.cer" "typed path"

# ---- cert and key mismatch ----
printf 'PUB-B\n' >"$TMP/bad.cer"
W=1 run mismatch "me@example.com\n$TMP/bad.cer\n"
expect_rc 1 "mismatch"
expect_out "does not match the private key" "mismatch"
expect_no_secrets "mismatch"
expect_no_tmp "mismatch"

# ---- unreadable .cer ----
printf 'GARBAGE\n' >"$TMP/garbage.cer"
run garbage "" --cer "$TMP/garbage.cer"
expect_rc 1 "unreadable cer"
expect_out "cannot read the certificate" "unreadable cer"
expect_no_tmp "unreadable cer"

# ---- --cer pairs a downloaded cer with the key in the keychain (resume) ----
run resume "me@example.com\n$APP_PW\nn\n" --cer "$TMP/good.cer"
expect_rc 1 "missing cer file"
expect_out "no such file" "missing cer file"
printf 'PUB-A\n' >"$TMP/good.cer"
run resume "y\nme@example.com\n$APP_PW\nn\n" --cer "$TMP/good.cer"
expect_rc 0 "resume with --cer"
if grep -q 'genrsa' "$LOG/argv.log"; then fail "--cer made a new key"; fi
grep -q 'security export' "$LOG/argv.log" || fail "--cer must export the identity"
[ "$(cat "$LOG/secret.APPLE_TEAM_ID")" = "TEAM123456" ] || fail "resume: team secret"
if grep -Eq 'security import.* -P ' "$LOG/argv.log"; then fail "resume: security import used -P"; fi
expect_no_tmp "resume"

# ---- --skip-cert and the reuse offer ----
STUB_PREEXISTING=1 run skipcert "y\nme@example.com\n$APP_PW\n" --skip-cert
expect_rc 0 "--skip-cert"
if grep -q 'genrsa' "$LOG/argv.log"; then fail "--skip-cert made a new key"; fi
[ "$(cat "$LOG/secret.MACOS_CERT_P12_PASSWORD")" = "$STUB_P12_PW" ] || fail "--skip-cert: p12 secret"
STUB_PREEXISTING=1 run reuse "\ny\nme@example.com\n$APP_PW\n"
expect_rc 0 "reuse offer"
expect_out "Reusing it wastes none" "reuse offer"
if grep -q 'genrsa' "$LOG/argv.log"; then fail "reuse made a new key"; fi
STUB_PREEXISTING=1 STUB_DROP_CER=new.cer run reuse-no "n\nme@example.com\n\n$APP_PW\nn\n"
expect_rc 0 "decline reuse"
grep -q 'genrsa' "$LOG/argv.log" || fail "declining reuse must make a new key"
STUB_NOID=1 run skipcert-none "" --skip-cert
expect_rc 1 "--skip-cert without identity"
expect_out "no Developer ID Application identity" "--skip-cert without identity"

# ---- export warning: declined, and failures after the certificate name --skip-cert ----
run exportno "n\n" --cer "$TMP/good.cer"
expect_rc 1 "export declined"
expect_out "EVERY identity" "export warning"
expect_out "export declined" "export declined"
expect_no_secrets "export declined"
if grep -q 'security export' "$LOG/argv.log"; then fail "declined export still ran"; fi
STUB_P12_FAIL=1 STUB_DROP_CER=a.cer run p12fail "$input"
expect_rc 1 "p12 failure"
expect_out "run again with --skip-cert" "failure after the certificate names --skip-cert"
expect_no_tmp "p12 failure"

# ---- identity checks ----
STUB_NOID=1 STUB_DROP_CER=a.cer run noid "$input"
expect_rc 1 "missing identity"
expect_out "not found in the keychain" "missing identity"
expect_no_secrets "missing identity"
expect_no_tmp "missing identity"
STUB_INVALID=1 STUB_DROP_CER=a.cer run invalid "$input"
expect_rc 1 "invalid identity"
expect_out "Developer ID - G2" "invalid identity"
expect_out "https://www.apple.com/certificateauthority/" "invalid identity"
STUB_HASH=FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF STUB_DROP_CER=a.cer run otherhash "$input"
expect_rc 1 "other fingerprint"
expect_out "not found in the keychain" "other fingerprint"
expect_no_secrets "other fingerprint"

# ---- failures after the certificate secrets keep the certificate usable ----
STUB_STORE_RC=1 STUB_DROP_CER=a.cer run notaryfail "$input"
expect_rc 1 "notary failure"
expect_out "notarytool rejected the credentials" "wrong password message"
expect_out "run again with --skip-cert" "notary failure"
if grep -qF -- "$APP_PW" "$LOG/argv.log"; then fail "password in argv on a failing run"; fi
STUB_STORE_RC=1 STUB_STORE_ERR="Error: HTTP status code: 401. Invalid credentials." STUB_DROP_CER=a.cer run notaryerr "$input"
expect_rc 1 "notary error text"
expect_out "HTTP status code: 401" "notarytool error line must reach the output"
if grep -qF -- "$APP_PW" "$TMP/notaryerr/out"; then fail "password in output on a failing run"; fi
STUB_PROMPT=none STUB_DROP_CER=a.cer run noprompt "$input"
expect_rc 1 "no prompt"
expect_out "no usable password prompt (exit 4)" "no prompt"
MTT_SIGNING_EXPECT_TIMEOUT=30 STUB_PROMPT=reprompt STUB_DROP_CER=a.cer run reprompt "$input"
expect_rc 1 "second prompt"
expect_out "Apple rejected the app-specific password" "second prompt"
expect_out "run again with --skip-cert" "second prompt"
expect_no_tmp "second prompt"
MTT_SIGNING_EXPECT_TIMEOUT=1 STUB_PROMPT=hang STUB_DROP_CER=a.cer run hangprompt "$input"
expect_rc 1 "prompt timeout"
expect_out "no usable password prompt (exit 3)" "prompt timeout"
expect_out "showed no password prompt in 1 seconds" "prompt timeout"
expect_no_tmp "prompt timeout"
[ -f "$LOG/secret.MACOS_CERT_P12_BASE64" ] && [ -f "$LOG/secret.APPLE_TEAM_ID" ] || fail "cert secrets must be set before the notary step"
[ ! -f "$LOG/secret.APPLE_ID" ] || fail "APPLE_ID must wait for a working profile"
expect_no_tmp "notary failure"
STUB_GH_FAIL=APPLE_ID STUB_DROP_CER=a.cer run ghfail "$input"
expect_rc 1 "gh failure"
expect_out "gh secret set APPLE_ID failed" "gh failure"
expect_no_tmp "gh failure"

# ---- skip flags ----
STUB_DROP_CER=a.cer run skip "me@example.com\nn\n" --skip-notary --skip-secrets
expect_rc 0 "skip flags"
if grep -q 'xcrun notarytool' "$LOG/argv.log"; then fail "--skip-notary ran notarytool"; fi
expect_no_secrets "--skip-secrets"
expect_no_tmp "skip flags"

# ---- a signal removes the temp dir ----
# check-guards.sh allows only terminate_pid (SIGTERM); INT and HUP share the same trap line.
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"
sig=TERM
{
  prepare "sig-$sig"
  printf 'me@example.com\n' >"$TMP/sig-$sig/in"
  W=60 script_env "$SCRIPT" <"$TMP/sig-$sig/in" >"$TMP/sig-$sig/out" 2>&1 &
  bg=$!
  tries=0
  until [ -f "$LOG/script.pid" ] || [ "$tries" -ge 50 ]; do
    sleep 0.2
    tries=$((tries + 1))
  done
  [ -f "$LOG/script.pid" ] || fail "signal $sig: script did not reach the wait"
  sleep 0.5
  terminate_pid "$(cat "$LOG/script.pid")"
  rc=0
  wait "$bg" || rc=$?
  [ "$rc" -ne 0 ] || fail "signal $sig: script exited 0"
  expect_no_tmp "signal $sig"
}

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

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "setup-signing tests ok"
