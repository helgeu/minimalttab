#!/usr/bin/env bash
# Owner script: make the Developer ID Application certificate, import it, save the
# notarytool profile and set the five secrets of the GitHub Environment "release".
# The owner runs it once. Agents run it only with --dry-run (and in tests, with stubs).
# Apple allows at most 5 Developer ID Application certificates, so the script never
# wastes one: the key goes into the login keychain before the CSR is uploaded, the
# certificate secrets are set right after the import, and every later step can be
# repeated with --skip-cert or --cer.
# Usage: scripts/setup-signing.sh [--dry-run] [--cer <path>] [--skip-cert] [--skip-notary] [--skip-secrets] [--help]
# Apple docs: https://developer.apple.com/help/account/certificates/create-developer-id-certificates
#             https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request
#             https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
#             https://www.apple.com/certificateauthority/ (Developer ID - G2 intermediate)
set -euo pipefail
umask 077

readonly PROFILE="minimalttab-notary"
readonly RELEASE_ENV="release"
readonly CERT_URL="https://developer.apple.com/account/resources/certificates/list"
readonly ACCOUNT_URL="https://account.apple.com"
readonly CA_URL="https://www.apple.com/certificateauthority/"
COMMON_NAME="${MTT_SIGNING_CN:-MinimAltTab Developer ID}"
KEYCHAIN="${MTT_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
WAIT_SECONDS="${MTT_SIGNING_WAIT_SECONDS:-900}"
POLL_SECONDS="${MTT_SIGNING_POLL_SECONDS:-2}"

dry=0
cer_arg=""
skip_cert=0
skip_notary=0
skip_secrets=0
work=""
OPENSSL=""
FOUND_CER=""
after_cert=0
key_in_keychain=0
key_label=""

usage() {
  cat <<'EOF'
Usage: scripts/setup-signing.sh [--dry-run] [--cer <path>] [--skip-cert] [--skip-notary] [--skip-secrets] [--help]

Makes the Developer ID Application certificate and a .p12, imports the identity
into the login keychain, sets the secrets MACOS_CERT_P12_BASE64,
MACOS_CERT_P12_PASSWORD and APPLE_TEAM_ID in the GitHub Environment "release", saves the notarytool profile
"minimalttab-notary" and sets APPLE_ID and NOTARY_APP_PASSWORD (names only).

Apple allows 5 Developer ID Application certificates. To keep from wasting one:
the private key goes into your login keychain before you upload the CSR, and the
certificate secrets are set before the notary steps. If a run stops, repeat it:
  --cer <path>   pair a downloaded .cer with the key already in your keychain
  --skip-cert    reuse a Developer ID Application identity that is already there
(the script also offers to reuse an existing identity).

  --dry-run       print each step; change nothing, use no network, read no input
  --cer <path>    use this downloaded .cer; make no new key or CSR
  --skip-cert     reuse an existing identity: export it and set the secrets
  --skip-notary   do not save or test the notarytool profile
  --skip-secrets  do not set the GitHub secrets

The secrets go to the Environment "release" (gh secret set --env release), not to the repository.
The Environment must exist and allow only main (see docs/RELEASING.md).
  --help          show this text
EOF
}

die() {
  local msg="$*"
  if [ "$after_cert" -eq 1 ] && [ "$skip_cert" -eq 0 ] && [[ "$msg" != *--skip-cert* ]]; then
    msg="$msg. Your certificate is safe in the keychain; run again with --skip-cert"
  fi
  echo "ERROR: $msg" >&2
  exit 1
}
info() { echo "==> $*"; }
plan() { echo "[dry-run] $*"; }

cleanup() {
  local rc=$?
  if [ -n "$work" ] && [ -d "$work" ]; then
    rm -rf "$work"
  fi
  if [ "$rc" -ne 0 ] && [ "$key_in_keychain" -eq 1 ] && [ "$after_cert" -eq 0 ]; then
    echo "NOTE: the script added a private key to your login keychain (\"Imported Private Key\", Application Label ${key_label:-unknown}) and no certificate was paired with it." >&2
    echo "It is kept so that --cer <downloaded .cer> can finish the run. If you will not continue, delete that key in Keychain Access" >&2
    echo "(login keychain > Keys > \"Imported Private Key\", 'Application Label' = the SHA-1 above). The security tool has no command to delete a lone key." >&2
  fi
}

parse_args() {
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry=1 ;;
      --cer)
        [ $# -ge 2 ] || die "--cer needs a path"
        cer_arg="$2"
        shift
        ;;
      --skip-cert) skip_cert=1 ;;
      --skip-notary) skip_notary=1 ;;
      --skip-secrets) skip_secrets=1 ;;
      --help | -h)
        usage
        exit 0
        ;;
      *)
        usage >&2
        die "unknown argument: $1"
        ;;
    esac
    shift
  done
  if [ -n "$cer_arg" ] && [ "$skip_cert" -eq 1 ]; then
    die "use --cer or --skip-cert, not both"
  fi
}

preflight() {
  info "Preflight"
  [ "$(uname -s)" = "Darwin" ] || die "this script needs macOS"
  OPENSSL="$(command -v openssl 2>/dev/null || true)"
  [ -n "$OPENSSL" ] || die "openssl is missing"
  command -v security >/dev/null 2>&1 || die "security is missing (macOS tool)"
  command -v gh >/dev/null 2>&1 || die "gh is missing (install the GitHub CLI)"
  command -v xcrun >/dev/null 2>&1 || die "xcrun is missing (install the Xcode command line tools)"
  command -v expect >/dev/null 2>&1 || die "expect is missing (macOS ships /usr/bin/expect)"
  if [ "$dry" -eq 1 ]; then
    echo "openssl: $OPENSSL"
    plan "check gh authentication, the GitHub Environment $RELEASE_ENV and xcrun notarytool (skipped in a dry run)"
    return
  fi
  gh auth status >/dev/null 2>&1 || die "gh is not authenticated; run: gh auth login"
  gh repo view --json nameWithOwner >/dev/null 2>&1 || die "gh cannot see this repository; run it inside the repo folder"
  if [ "$skip_secrets" -eq 0 ]; then
    gh api "repos/{owner}/{repo}/environments/$RELEASE_ENV" >/dev/null 2>&1 || die "the GitHub Environment \"$RELEASE_ENV\" does not exist or gh cannot read it. Create it first (docs/RELEASING.md); nothing was changed"
  fi
  xcrun --find notarytool >/dev/null 2>&1 || die "xcrun notarytool is missing (install Xcode)"
  echo "openssl: $OPENSSL ($("$OPENSSL" version 2>/dev/null || echo unknown))"
}

# macOS "security import" cannot read the default PKCS#12 encryption of OpenSSL 3 and later.
openssl_legacy_flag() {
  if "$OPENSSL" version 2>/dev/null | grep -Eq '^OpenSSL [3-9]|^OpenSSL [1-9][0-9]'; then
    echo "-legacy"
  fi
}

# Read the Team ID (OU) from an RFC 2253 subject line.
team_id_from_subject() {
  local subject="$1"
  if [[ "$subject" =~ (^|,|[[:space:]])OU=([A-Z0-9]+) ]]; then
    echo "${BASH_REMATCH[2]}"
  else
    return 1
  fi
}

# SHA-1 fingerprint of a PEM certificate as 40 upper-case hex digits (the form "security find-identity" prints).
cert_fingerprint() {
  local line
  line="$("$OPENSSL" x509 -in "$1" -noout -fingerprint -sha1)" || return 1
  line="${line#*=}"
  line="${line//:/}"
  echo "$line" | tr 'a-f' 'A-F'
}

# Print "HASH" for each valid Developer ID Application identity.
developer_id_hashes() {
  local line ids
  ids="$(security find-identity -v -p codesigning || true)"
  while IFS= read -r line; do
    if [[ "$line" == *'Developer ID Application:'* ]] && [[ "$line" =~ \)[[:space:]]+([0-9A-Fa-f]{40})[[:space:]] ]]; then
      echo "${BASH_REMATCH[1]}" | tr 'a-f' 'A-F'
    fi
  done <<<"$ids"
}

# Turn a .cer (DER or PEM) into a PEM file.
cer_to_pem() {
  "$OPENSSL" x509 -inform DER -in "$1" -out "$2" 2>/dev/null || "$OPENSSL" x509 -in "$1" -out "$2" 2>/dev/null
}

# SHA-1 of the PKCS#1 RSAPublicKey DER: the "Application Label" of an RSA key in the keychain.
key_label_of() {
  "$OPENSSL" rsa -in "$1" -RSAPublicKey_out -outform DER 2>/dev/null | "$OPENSSL" dgst -sha1 -r 2>/dev/null | cut -d' ' -f1 | tr 'a-f' 'A-F' || true
}

pubkey_of_cert() { "$OPENSSL" x509 -in "$1" -noout -pubkey; }
pubkey_of_key() { "$OPENSSL" pkey -in "$1" -pubout; }

# Print the .cer files in ~/Downloads that are newer than the marker.
new_cers() {
  find "$HOME/Downloads" -maxdepth 1 -name '*.cer' -newer "$1" 2>/dev/null || true
}

# Print the first new .cer whose public key matches the key; $1 marker, $2 key.
find_matching_cer() {
  local marker="$1" key="$2" f tmp pub want
  want="$(pubkey_of_key "$key")"
  tmp="$work/probe.pem"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    if cer_to_pem "$f" "$tmp"; then
      pub="$(pubkey_of_cert "$tmp" 2>/dev/null || true)"
      if [ "$pub" = "$want" ]; then
        echo "$f"
        return 0
      fi
    fi
  done < <(new_cers "$marker")
  return 1
}

# Runs in the main shell (no command substitution) so a signal runs the cleanup trap at once.
# Sets FOUND_CER.
wait_for_cer() {
  local marker="$1" key="$2" end
  end=$((SECONDS + WAIT_SECONDS))
  while [ "$SECONDS" -lt "$end" ]; do
    if FOUND_CER="$(find_matching_cer "$marker" "$key")"; then
      return 0
    fi
    sleep "$POLL_SECONDS"
  done
  return 1
}

# Split a PEM bundle into one file per block: <prefix>.NNN
split_pem() {
  awk -v d="$2" '/-----BEGIN /{n++; f=sprintf("%s.%03d",d,n)} f{print > f} /-----END /{close(f); f=""}' "$1"
}

confirm_export() {
  cat <<'EOF'
WARNING: "security export -t identities" exports EVERY identity in your login keychain, not only the new one.
There is no documented single-identity export. Expect one keychain dialog per private key; all keys sit unencrypted
in a private temp file for a short time (0700 dir, removed at once). The export fails if one key is not exportable.
The script keeps only the matching certificate and key and deletes the rest.
EOF
  printf 'Continue with the export? [y/N] '
  local answer=""
  read -r answer || true
  case "$answer" in y | Y | yes) return 0 ;; *) die "export declined; nothing was changed and no secret was set. Your certificate stays in the keychain; run again with --skip-cert when you accept the export" ;; esac
}

# Export the identity with SHA-1 $1 from the keychain to $work/key.pem and $work/cert.pem.
# "security export" needs the password in argv, so it uses a throwaway one for a file
# that lives some milliseconds; the secret .p12 gets its own password through a file descriptor.
export_identity() {
  local hash="$1" tmp_pw legacy f fp
  confirm_export
  legacy="$(openssl_legacy_flag)"
  tmp_pw="$("$OPENSSL" rand -hex 16)"
  security export -k "$KEYCHAIN" -t identities -f pkcs12 -P "$tmp_pw" -o "$work/export.p12" >/dev/null 2>&1 || die "security export failed (allow access in the keychain dialog and run again)"
  # shellcheck disable=SC2086
  "$OPENSSL" pkcs12 $legacy -in "$work/export.p12" -nodes -passin fd:3 -out "$work/bundle.pem" 3< <(printf '%s' "$tmp_pw") >/dev/null 2>&1 || die "openssl could not read the exported identity"
  rm -f "$work/export.p12"
  split_pem "$work/bundle.pem" "$work/blk"
  rm -f "$work/bundle.pem"
  rm -f "$work/cert.pem" "$work/key.pem"
  for f in "$work"/blk.*; do
    [ -f "$f" ] || continue
    if grep -q 'BEGIN CERTIFICATE' "$f"; then
      fp="$(cert_fingerprint "$f" || true)"
      if [ "$fp" = "$hash" ]; then cp "$f" "$work/cert.pem"; fi
    fi
  done
  [ -f "$work/cert.pem" ] || die "the exported identities have no certificate with fingerprint $hash"
  for f in "$work"/blk.*; do
    [ -f "$f" ] || continue
    if grep -q 'PRIVATE KEY' "$f" && [ "$(pubkey_of_key "$f" 2>/dev/null || true)" = "$(pubkey_of_cert "$work/cert.pem")" ]; then
      cp "$f" "$work/key.pem"
    fi
  done
  rm -f "$work"/blk.*
  [ -f "$work/key.pem" ] || die "no private key in the keychain matches the certificate"
}

# Fail with a clear text when identity $1 (SHA-1) is not valid in the keychain.
verify_identity() {
  local hash="$1" valid all
  valid="$(developer_id_hashes)"
  if [[ $'\n'"$valid"$'\n' == *$'\n'"$hash"$'\n'* ]]; then
    echo "Identity with fingerprint $hash is valid in the keychain."
    return 0
  fi
  all="$(security find-identity -p codesigning || true)"
  if [[ "$all" == *"$hash"* ]]; then
    die "the identity $hash is in the keychain but not valid. The Developer ID intermediate certificate (Developer ID - G2) may be missing. Download it from $CA_URL, double-click it, and run: scripts/setup-signing.sh --skip-cert"
  fi
  die "identity $hash not found in the keychain (no matching private key?). Run again with --cer <the downloaded .cer> to pair it with the key in your keychain"
}

prompt_yes_default() {
  local answer=""
  printf '%s [Y/n] ' "$1"
  read -r answer || true
  case "$answer" in n | N | no) return 1 ;; *) return 0 ;; esac
}

# Tcl script for expect: read the password from stdin, spawn notarytool without --password,
# answer its hidden prompt through the pseudo-terminal. Apple ID, Team ID and profile come from
# the environment (not secret). The password is never in argv or in the environment.
read -r -d '' EXPECT_STORE_SCRIPT <<'TCL' || true
set timeout $env(MTT_EXPECT_TIMEOUT)
gets stdin pw
# expect(1): stty_init holds stty arguments applied to the new pty at spawn, so echo is off before
# notarytool prints its prompt.
set stty_init -echo
spawn xcrun notarytool store-credentials $env(MTT_PROFILE) --apple-id $env(MTT_APPLE_ID) --team-id $env(MTT_TEAM_ID)
expect {
  -nocase -re "password" { send -- "$pw\r" }
  timeout { puts "\nsetup-signing: notarytool showed no password prompt in $env(MTT_EXPECT_TIMEOUT) seconds"; exit 3 }
  eof { puts "\nsetup-signing: notarytool ended before it asked for the password"; exit 4 }
}
set pw ""
set timeout 120
expect {
  -nocase -re "app-specific password for" { puts "\nsetup-signing: Apple rejected the app-specific password"; exit 5 }
  timeout { puts "\nsetup-signing: notarytool did not finish in 120 seconds"; exit 3 }
  eof
}
lassign [wait] pid spawnid os_error status
exit $status
TCL

# Run store-credentials with validation on, feeding the hidden prompt. Password: $4 (stdin of expect only).
store_notary_profile() {
  local rc=0
  printf '%s\n' "$4" | MTT_PROFILE="$1" MTT_APPLE_ID="$2" MTT_TEAM_ID="$3" MTT_EXPECT_TIMEOUT="${MTT_SIGNING_EXPECT_TIMEOUT:-60}" expect -c "$EXPECT_STORE_SCRIPT" || rc=$?
  case "$rc" in
    0) return 0 ;;
    5) die "Apple rejected the app-specific password (notarytool asked for it a second time). Create a new one at $ACCOUNT_URL and make sure it belongs to this Apple ID. The certificate secrets are set; run again with --skip-cert" ;;
    3 | 4) die "notarytool gave no usable password prompt (exit $rc); see the text above. The certificate secrets are set; run again with --skip-cert" ;;
    *) die "notarytool rejected the credentials or failed (exit $rc). Check the Apple ID, the Team ID and the app-specific password (it must be a new one for this Apple ID). The certificate secrets are set; run again with --skip-cert" ;;
  esac
}

set_secret() {
  local name="$1" value="$2"
  printf '%s' "$value" | gh secret set "$name" --env "$RELEASE_ENV" || die "gh secret set $name failed. Run again with --skip-cert to retry"
}

main() {
  parse_args "$@"
  preflight

  if [ "$dry" -eq 1 ]; then
    plan "make a private temp dir (mode 700) and remove it on every exit (also on INT, TERM, HUP)"
    plan "list Developer ID Application identities; offer to reuse one (never waste a certificate)"
    if [ "$skip_cert" -eq 1 ]; then
      plan "--skip-cert: take the identity from the keychain and export it to the temp dir"
      plan "export: warn that all identities of the login keychain are exported; ask to continue"
    elif [ -n "$cer_arg" ]; then
      plan "--cer: import $cer_arg, check it against the key in the keychain, export the identity"
      plan "export: warn that all identities of the login keychain are exported; ask to continue"
    else
      plan "if you accept to reuse the existing identity: export it (export: warn that all identities of the login keychain are exported; ask to continue), then skip the key, CSR and certificate steps below"
      plan "otherwise: ask for your email; make an RSA 2048 key and a CSR in the temp dir"
      plan "import the private key into $KEYCHAIN (-T /usr/bin/codesign) BEFORE the CSR upload"
      plan "open $CERT_URL"
      plan "tell you: + > Developer ID > Developer ID Application > upload the CSR > Download"
      plan "wait for any new ~/Downloads/*.cer whose public key matches the key; on timeout ask for the path"
      plan "read the Team ID (OU) from the certificate subject"
      plan "import the certificate; check the identity by SHA-1 fingerprint (hint for the G2 intermediate)"
    fi
    plan "make a random password; build the .p12 (with -legacy on OpenSSL 3 and later)"
    if [ "$skip_secrets" -eq 0 ]; then
      for n in MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID; do plan "gh secret set $n --env $RELEASE_ENV (value on stdin)"; done
    fi
    if [ "$skip_notary" -eq 0 ]; then
      plan "open $ACCOUNT_URL; ask for the Apple ID and the app-specific password (hidden)"
      plan "xcrun notarytool store-credentials $PROFILE (through expect on stdin: no password in argv; validated value = secret value)"
      plan "xcrun notarytool history --keychain-profile $PROFILE"
      if [ "$skip_secrets" -eq 0 ]; then
        for n in APPLE_ID NOTARY_APP_PASSWORD; do plan "gh secret set $n --env $RELEASE_ENV (value on stdin)"; done
      fi
    fi
    plan "delete key, CSR, .cer copy and .p12; offer to delete the downloaded .cer"
    plan "print a summary (names only)"
    echo "Dry run done. Nothing changed."
    return 0
  fi

  work="$(mktemp -d "${TMPDIR:-/tmp}/setup-signing.XXXXXX")"
  trap cleanup EXIT
  trap 'exit 130' INT TERM HUP
  local marker="$work/start.marker"
  : >"$marker"
  local key="$work/key.pem" csr="$work/request.csr" pem="$work/cert.pem" p12="$work/cert.p12"
  local email="" cer="" hash="" team="" subject="" all_ids=""

  if [ "$skip_cert" -eq 0 ] && [ -z "$cer_arg" ]; then
    local existing
    all_ids="$(developer_id_hashes)"
    existing="${all_ids%%$'\n'*}"
    if [ -n "$existing" ]; then
      echo "A Developer ID Application identity already exists in your keychain: $existing"
      echo "Apple allows only 5 such certificates. Reusing it wastes none."
      if prompt_yes_default "Reuse it?"; then skip_cert=1; fi
    fi
  fi

  if [ "$skip_cert" -eq 1 ]; then
    info "Reuse the existing identity"
    all_ids="$(developer_id_hashes)"
    hash="${all_ids%%$'\n'*}"
    [ -n "$hash" ] || die "no Developer ID Application identity in the keychain; run without --skip-cert"
    export_identity "$hash"
  elif [ -n "$cer_arg" ]; then
    info "Pair $cer_arg with the key in the keychain"
    [ -f "$cer_arg" ] || die "no such file: $cer_arg"
    cer_to_pem "$cer_arg" "$pem" || die "cannot read the certificate $cer_arg"
    hash="$(cert_fingerprint "$pem")" || die "cannot read the certificate $cer_arg"
    security import "$pem" -k "$KEYCHAIN" -t cert >/dev/null || die "keychain import of the certificate failed"
    verify_identity "$hash"
    after_cert=1
    export_identity "$hash"
  else
    info "Make the private key and the CSR"
    printf 'Your email for the certificate request: '
    read -r email || die "no email given"
    [ -n "$email" ] || die "no email given"
    "$OPENSSL" genrsa -out "$key" 2048 >/dev/null 2>&1 || die "openssl could not make the private key"
    "$OPENSSL" req -new -key "$key" -out "$csr" -subj "/emailAddress=$email/CN=$COMMON_NAME" || die "openssl could not make the CSR"
    # No -f: OpenSSL 3 and later write PKCS#8, which "-f openssl" rejects. security detects the format.
    security import "$key" -k "$KEYCHAIN" -t priv -T /usr/bin/codesign >/dev/null || die "keychain import of the private key failed"
    key_in_keychain=1
    key_label="$(key_label_of "$key")"
    echo "The private key is now in your login keychain. If this run stops, run it again with --cer <the downloaded .cer>."
    echo "CSR: $csr"
    open "$CERT_URL"
    cat <<EOF

Do this in the browser (sign in as the Account Holder):
  1. Click + (add).
  2. Under Software choose "Developer ID", Continue, then "Developer ID Application".
  3. Choose File: $csr
  4. Continue, then Download.
EOF
    info "Waiting for a new .cer in ~/Downloads (up to ${WAIT_SECONDS}s)"
    local typed=""
    while :; do
      if wait_for_cer "$marker" "$key"; then
        cer="$FOUND_CER"
        break
      fi
      echo "No new .cer matching the key in ~/Downloads."
      printf 'Type the path of the downloaded .cer, or press Enter to keep waiting: '
      if ! read -r typed; then
        die "no certificate found. Your key is safe in the keychain. After you download the .cer, run: scripts/setup-signing.sh --cer <path-to-the-.cer>"
      fi
      if [ -n "$typed" ]; then
        if [ -f "$typed" ]; then cer="$typed"; break; fi
        echo "No such file: $typed"
      fi
    done
    echo "Certificate file: $cer"
    cer_to_pem "$cer" "$pem" || die "cannot read the certificate $cer"
    [ "$(pubkey_of_cert "$pem")" = "$(pubkey_of_key "$key")" ] || die "the certificate does not match the private key (use the .cer for this CSR)"
    hash="$(cert_fingerprint "$pem")" || die "cannot read the certificate fingerprint"
    security import "$pem" -k "$KEYCHAIN" -t cert >/dev/null || die "keychain import of the certificate failed"
    verify_identity "$hash"
    after_cert=1
  fi

  subject="$("$OPENSSL" x509 -in "$pem" -noout -subject -nameopt RFC2253)"
  team="$(team_id_from_subject "$subject")" || die "no Team ID (OU) in the certificate subject"
  echo "Team ID: $team"

  info "Build the .p12"
  local p12pw legacy
  p12pw="$("$OPENSSL" rand -base64 24 | tr -d '/+=\n')"
  [ "${#p12pw}" -ge 16 ] || die "could not make a strong password"
  legacy="$(openssl_legacy_flag)"
  # shellcheck disable=SC2086
  "$OPENSSL" pkcs12 -export $legacy -inkey "$key" -in "$pem" -name "Developer ID Application" \
    -out "$p12" -passout fd:3 3< <(printf '%s' "$p12pw") || die "openssl could not build the .p12"

  if [ "$skip_secrets" -eq 0 ]; then
    info "Set the certificate secrets"
    "$OPENSSL" base64 -A -in "$p12" | gh secret set MACOS_CERT_P12_BASE64 --env "$RELEASE_ENV" || die "gh secret set MACOS_CERT_P12_BASE64 failed. Run again with --skip-cert to retry"
    set_secret MACOS_CERT_P12_PASSWORD "$p12pw"
    set_secret APPLE_TEAM_ID "$team"
  fi

  local apple_id="" app_pw=""
  if [ "$skip_notary" -eq 0 ]; then
    open "$ACCOUNT_URL"
    cat <<EOF

Create an app-specific password (browser):
  1. Sign in with the Apple ID of your developer membership.
  2. Sign-In and Security > App-Specific Passwords > Generate.
  3. Label: minimalttab-notary. Copy the password.
EOF
    local default_id="$email"
    printf 'Apple ID email%s: ' "${default_id:+ [$default_id]}"
    read -r apple_id || true
    apple_id="${apple_id:-$default_id}"
    [ -n "$apple_id" ] || die "no Apple ID given. The certificate secrets are set; run again with --skip-cert"
    printf 'App-specific password (hidden): '
    read -r -s app_pw || true
    echo
    [ -n "$app_pw" ] || die "no app-specific password given. The certificate secrets are set; run again with --skip-cert"
    info "Save and test the notarytool profile $PROFILE"
    # The value that notarytool validates is the value that goes to the secret. It reaches
    # notarytool through expect on stdin, never through argv or the environment.
    store_notary_profile "$PROFILE" "$apple_id" "$team" "$app_pw"
    xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null || die "notarytool history failed. Run again with --skip-cert"
    echo "Profile $PROFILE works."
    if [ "$skip_secrets" -eq 0 ]; then
      set_secret APPLE_ID "$apple_id"
      set_secret NOTARY_APP_PASSWORD "$app_pw"
    fi
  fi

  info "Clean up"
  cleanup
  work=""
  if [ -n "$cer" ] || [ -n "$cer_arg" ]; then
    local shown="${cer:-$cer_arg}" answer=""
    printf 'Delete the downloaded certificate %s? [y/N] ' "$shown"
    read -r answer || true
    case "$answer" in
      y | Y | yes) rm -f "$shown" && echo "Deleted $shown" ;;
      *) echo "Kept $shown" ;;
    esac
  fi

  info "Summary (names only)"
  echo "Team ID: $team"
  echo "Keychain identity: Developer ID Application ($team), fingerprint $hash"
  if [ "$skip_notary" -eq 0 ]; then echo "notarytool profile: $PROFILE"; fi
  if [ "$skip_secrets" -eq 0 ]; then
    echo "Secrets set in the GitHub Environment $RELEASE_ENV: MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID$([ "$skip_notary" -eq 0 ] && echo ' APPLE_ID NOTARY_APP_PASSWORD')"
  fi
  echo "Temporary key copies, CSR and .p12 are deleted."
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
