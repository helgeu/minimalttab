#!/usr/bin/env bash
# Owner script: make the Developer ID Application certificate, import it, save the
# notarytool profile and set the five GitHub secrets for the release workflow.
# The owner runs it once. Agents run it only with --dry-run (and in tests, with stubs).
# Usage: scripts/setup-signing.sh [--dry-run] [--cer <path>] [--skip-notary] [--skip-secrets] [--help]
# Apple docs: https://developer.apple.com/help/account/certificates/create-developer-id-certificates
#             https://developer.apple.com/help/account/certificates/create-a-certificate-signing-request
#             https://developer.apple.com/documentation/security/customizing-the-notarization-workflow
set -euo pipefail
umask 077

readonly PROFILE="minimalttab-notary"
readonly CERT_URL="https://developer.apple.com/account/resources/certificates/list"
readonly ACCOUNT_URL="https://account.apple.com"
readonly SECRET_NAMES="MACOS_CERT_P12_BASE64 MACOS_CERT_P12_PASSWORD APPLE_TEAM_ID APPLE_ID NOTARY_APP_PASSWORD"
COMMON_NAME="${MTT_SIGNING_CN:-MinimAltTab Developer ID}"
KEYCHAIN="${MTT_SIGNING_KEYCHAIN:-$HOME/Library/Keychains/login.keychain-db}"
WAIT_SECONDS="${MTT_SIGNING_WAIT_SECONDS:-900}"

dry=0
cer_arg=""
skip_notary=0
skip_secrets=0
work=""

usage() {
  cat <<'EOF'
Usage: scripts/setup-signing.sh [--dry-run] [--cer <path>] [--skip-notary] [--skip-secrets] [--help]

Makes the Developer ID Application certificate and a .p12, imports the identity
into the login keychain, saves the notarytool profile "minimalttab-notary" and
sets five GitHub secrets (names only: MACOS_CERT_P12_BASE64,
MACOS_CERT_P12_PASSWORD, APPLE_TEAM_ID, APPLE_ID, NOTARY_APP_PASSWORD).

  --dry-run       print each step; change nothing, use no network, read no input
  --cer <path>    use this downloaded .cer instead of waiting in ~/Downloads
  --skip-notary   do not save or test the notarytool profile
  --skip-secrets  do not set the GitHub secrets
  --help          show this text
EOF
}

die() {
  echo "ERROR: $*" >&2
  exit 1
}
info() { echo "==> $*"; }
plan() { echo "[dry-run] $*"; }

cleanup() {
  if [ -n "$work" ] && [ -d "$work" ]; then
    rm -rf "$work"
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
}

preflight() {
  info "Preflight"
  [ "$(uname -s)" = "Darwin" ] || die "this script needs macOS"
  command -v openssl >/dev/null 2>&1 || die "openssl is missing"
  command -v security >/dev/null 2>&1 || die "security is missing (macOS tool)"
  command -v gh >/dev/null 2>&1 || die "gh is missing (install the GitHub CLI)"
  command -v xcrun >/dev/null 2>&1 || die "xcrun is missing (install the Xcode command line tools)"
  if [ "$dry" -eq 1 ]; then
    plan "check gh authentication and xcrun notarytool (skipped in a dry run)"
    return
  fi
  gh auth status >/dev/null 2>&1 || die "gh is not authenticated; run: gh auth login"
  gh repo view --json nameWithOwner >/dev/null 2>&1 || die "gh cannot see this repository; run it inside the repo folder"
  xcrun --find notarytool >/dev/null 2>&1 || die "xcrun notarytool is missing (install Xcode)"
}

# macOS "security import" cannot read the default PKCS#12 encryption of OpenSSL 3 and later.
openssl_legacy_flag() {
  if openssl version 2>/dev/null | grep -Eq '^OpenSSL [3-9]|^OpenSSL [1-9][0-9]'; then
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

find_cer() {
  local marker="$1" f best=""
  for f in "$HOME"/Downloads/developerID_application*.cer; do
    [ -f "$f" ] || continue
    [ "$f" -nt "$marker" ] || continue
    if [ -z "$best" ] || [ "$f" -nt "$best" ]; then best="$f"; fi
  done
  echo "$best"
}

wait_for_cer() {
  local marker="$1" waited=0 found=""
  while [ "$waited" -lt "$WAIT_SECONDS" ]; do
    found="$(find_cer "$marker")"
    if [ -n "$found" ]; then
      echo "$found"
      return 0
    fi
    sleep 2
    waited=$((waited + 2))
  done
  return 1
}

main() {
  parse_args "$@"
  preflight

  if [ "$dry" -eq 1 ]; then
    plan "make a private temp dir (mode 700) and remove it on exit"
    plan "ask for your email; make an RSA 2048 key and a CSR in the temp dir"
    plan "open $CERT_URL"
    plan "tell you: + > Developer ID > Developer ID Application > upload the CSR > Download"
    plan "wait for the newest ~/Downloads/developerID_application*.cer (or use --cer)"
    plan "check that the certificate matches the private key; read the Team ID from the subject"
    plan "make a random password; build the .p12 (with -legacy on OpenSSL 3 and later)"
    plan "import key and certificate into $KEYCHAIN with -T /usr/bin/codesign"
    plan "verify: security find-identity -v -p codesigning"
    if [ "$skip_notary" -eq 0 ]; then
      plan "open $ACCOUNT_URL; ask for the Apple ID and the app-specific password (hidden)"
      plan "xcrun notarytool store-credentials $PROFILE (notarytool asks for the password itself)"
      plan "xcrun notarytool history --keychain-profile $PROFILE"
    fi
    if [ "$skip_secrets" -eq 0 ]; then
      for n in $SECRET_NAMES; do plan "gh secret set $n (value on stdin)"; done
    fi
    plan "delete key, CSR, .cer copy and .p12; offer to delete the downloaded .cer"
    plan "print a summary (names only)"
    echo "Dry run done. Nothing changed."
    return 0
  fi

  work="$(mktemp -d "${TMPDIR:-/tmp}/setup-signing.XXXXXX")"
  trap cleanup EXIT
  trap 'exit 130' INT TERM
  local marker="$work/start.marker"
  : >"$marker"
  local key="$work/key.pem" csr="$work/request.csr" pem="$work/cert.pem" p12="$work/cert.p12"

  info "Make the private key and the CSR"
  local email
  printf 'Your email for the certificate request: '
  read -r email || die "no email given"
  [ -n "$email" ] || die "no email given"
  openssl genrsa -out "$key" 2048 >/dev/null 2>&1 || die "openssl could not make the private key"
  openssl req -new -key "$key" -out "$csr" -subj "/emailAddress=$email/CN=$COMMON_NAME" || die "openssl could not make the CSR"
  echo "CSR: $csr"
  open "$CERT_URL"
  cat <<EOF

Do this in the browser (sign in as the Account Holder):
  1. Click + (add).
  2. Under Software choose "Developer ID", Continue, then "Developer ID Application".
  3. Choose File: $csr
  4. Continue, then Download.
EOF

  local cer
  if [ -n "$cer_arg" ]; then
    cer="$cer_arg"
    [ -f "$cer" ] || die "no such file: $cer"
  else
    info "Waiting for developerID_application*.cer in ~/Downloads (up to ${WAIT_SECONDS}s)"
    cer="$(wait_for_cer "$marker")" || die "no downloaded .cer found; run again with --cer <path>"
  fi
  echo "Certificate file: $cer"

  info "Check the certificate"
  openssl x509 -inform DER -in "$cer" -out "$pem" 2>/dev/null || openssl x509 -in "$cer" -out "$pem" || die "cannot read the certificate"
  local pub_cert pub_key
  pub_cert="$(openssl x509 -in "$pem" -noout -pubkey)"
  pub_key="$(openssl pkey -in "$key" -pubout)"
  [ "$pub_cert" = "$pub_key" ] || die "the certificate does not match the private key (use the .cer for this CSR)"
  local subject team
  subject="$(openssl x509 -in "$pem" -noout -subject -nameopt RFC2253)"
  team="$(team_id_from_subject "$subject")" || die "no Team ID (OU) in the certificate subject"
  echo "Team ID: $team"

  info "Build the .p12 and import the identity"
  local p12pw legacy
  p12pw="$(openssl rand -base64 24 | tr -d '/+=\n')"
  [ "${#p12pw}" -ge 16 ] || die "could not make a strong password"
  legacy="$(openssl_legacy_flag)"
  # shellcheck disable=SC2086
  openssl pkcs12 -export $legacy -inkey "$key" -in "$pem" -name "Developer ID Application" \
    -out "$p12" -passout fd:3 3< <(printf '%s' "$p12pw") || die "openssl could not build the .p12"
  # Import key and certificate separately: "security import -P" would put the password in argv.
  security import "$key" -k "$KEYCHAIN" -t priv -f openssl -T /usr/bin/codesign >/dev/null || die "keychain import of the key failed"
  security import "$pem" -k "$KEYCHAIN" -t cert -f openssl >/dev/null || die "keychain import of the certificate failed"
  local ids
  ids="$(security find-identity -v -p codesigning)"
  [[ "$ids" == *"Developer ID Application:"*"($team)"* ]] || die "identity 'Developer ID Application: ... ($team)' not found in the keychain"
  echo "Identity found in the keychain."

  local apple_id="" app_pw=""
  if [ "$skip_notary" -eq 0 ] || [ "$skip_secrets" -eq 0 ]; then
    open "$ACCOUNT_URL"
    cat <<EOF

Create an app-specific password (browser):
  1. Sign in with the Apple ID of your developer membership.
  2. Sign-In and Security > App-Specific Passwords > Generate.
  3. Label: minimalttab-notary. Copy the password.
EOF
    printf 'Apple ID email [%s]: ' "$email"
    read -r apple_id || true
    apple_id="${apple_id:-$email}"
    printf 'App-specific password (hidden): '
    read -r -s app_pw || true
    echo
    [ -n "$app_pw" ] || die "no app-specific password given"
  fi

  if [ "$skip_notary" -eq 0 ]; then
    info "Save and test the notarytool profile $PROFILE"
    echo "notarytool asks for the password itself: paste it again."
    xcrun notarytool store-credentials "$PROFILE" --apple-id "$apple_id" --team-id "$team" || die "notarytool store-credentials failed"
    xcrun notarytool history --keychain-profile "$PROFILE" >/dev/null || die "notarytool history failed"
    echo "Profile $PROFILE works."
  fi

  if [ "$skip_secrets" -eq 0 ]; then
    info "Set the GitHub secrets"
    openssl base64 -A -in "$p12" | gh secret set MACOS_CERT_P12_BASE64 || die "gh secret set MACOS_CERT_P12_BASE64 failed"
    printf '%s' "$p12pw" | gh secret set MACOS_CERT_P12_PASSWORD || die "gh secret set MACOS_CERT_P12_PASSWORD failed"
    printf '%s' "$team" | gh secret set APPLE_TEAM_ID || die "gh secret set APPLE_TEAM_ID failed"
    printf '%s' "$apple_id" | gh secret set APPLE_ID || die "gh secret set APPLE_ID failed"
    printf '%s' "$app_pw" | gh secret set NOTARY_APP_PASSWORD || die "gh secret set NOTARY_APP_PASSWORD failed"
  fi

  info "Clean up"
  cleanup
  work=""
  local answer=""
  printf 'Delete the downloaded certificate %s? [y/N] ' "$cer"
  read -r answer || true
  case "$answer" in
    y | Y | yes) rm -f "$cer" && echo "Deleted $cer" ;;
    *) echo "Kept $cer" ;;
  esac

  info "Summary (names only)"
  echo "Team ID: $team"
  echo "Keychain identity: Developer ID Application ($team)"
  if [ "$skip_notary" -eq 0 ]; then echo "notarytool profile: $PROFILE"; fi
  if [ "$skip_secrets" -eq 0 ]; then echo "GitHub secrets set: $SECRET_NAMES"; fi
  echo "Temporary key, CSR and .p12 are deleted."
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
