#!/usr/bin/env bash
# Owner script, run once: make (or reuse) the Sparkle EdDSA update key in the login keychain,
# store its private half as the GitHub secret SPARKLE_ED_PRIVATE_KEY and print the public key.
# Agents run it only with --dry-run (and in tests, with stubs).
# The private key goes only into a mode-600 file in a private temp dir and from there into
# `gh secret set` on stdin. The script never prints it. Every exit path deletes the file.
# --rotate <account> makes a NEW key in the keychain account <account> and leaves the existing
# key (account "ed25519") alone. Every generate_keys call then gets `--account <account>`.
# Usage: scripts/setup-update-key.sh [--dry-run] [--rotate <account>] [--backup <file>] [--help]
# generate_keys flags (Sparkle docs, "Publishing an update", step 3 "EdDSA (ed25519) signatures",
# https://sparkle-project.org/documentation/; the tool's own --help and discussion text):
#   (no flag)  "find an existing public key and print its usage, or generate new keys"; an existing
#              key "will be used and not overridden"; a new key is stored in the login keychain.
#   -p         "Looks up and just prints the existing public key stored in the Keychain."
#              Fails with "No existing signing key found!" when there is none.
#   -x <file>  "Exports your private key from your login keychain and writes it to private-key-file."
#              It fails when the file already exists, so the file must be new.
#   --account <name>  selects another keychain account; the default account is "ed25519".
set -euo pipefail
umask 077
set +x

readonly REPO="helgeu/minimalttab"
readonly SECRET_NAME="SPARKLE_ED_PRIVATE_KEY"
readonly RELEASE_ENV="release"
readonly DEFAULT_ACCOUNT="ed25519"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
GENERATE_KEYS="${MTT_GENERATE_KEYS:-$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin/generate_keys}"

dry=0
backup=""
account=""
rotate=0
acct_args=()
work=""

usage() {
  cat <<'EOF2'
Usage: scripts/setup-update-key.sh [--dry-run] [--rotate <account>] [--backup <file>] [--help]

Uses Sparkle's generate_keys to make the EdDSA update key in your login keychain (or to
reuse the one that exists), sets the secret SPARKLE_ED_PRIVATE_KEY in the GitHub Environment
"release" (see docs/RELEASING.md), and prints the public key (the SUPublicEDKey value).
It never prints the private key. The keychain may ask you to allow generate_keys access. Allow it.

  --rotate <account>  make (or reuse) a NEW key in the keychain account <account>; the existing
                      key (account "ed25519") stays untouched. Use a new name (letters, digits, . _ -;
                      at most 64 characters), for example "minimalttab-release-2027". Works with --backup. See "Rotate the update key" in
                      docs/RELEASING.md.
  --backup <file>  do not set the secret; export the private key to <file> (mode 600, must not
                   exist) for your password manager. Delete the file after you saved it.
  --dry-run        print each step; change nothing, run no tool
  --help           show this text

generate_keys comes from the Sparkle package that scripts/build.sh resolves
(build/SourcePackages/artifacts/sparkle/Sparkle/bin). Run scripts/build.sh first if it is missing.
EOF2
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
      --backup)
        [ $# -ge 2 ] || die "--backup needs a file path"
        backup="$2"
        shift
        ;;
      --rotate)
        [ $# -ge 2 ] || die "--rotate needs an account name"
        account="$2"
        rotate=1
        shift
        ;;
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
  if [ "$rotate" -eq 1 ]; then
    [ "${#account}" -le 64 ] || die "bad account name: at most 64 characters"
    [[ "$account" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]] || die "bad account name '$account': use letters, digits, '.', '_' or '-', and start with a letter or digit"
    [ "$(printf '%s' "$account" | tr '[:upper:]' '[:lower:]')" != "$DEFAULT_ACCOUNT" ] || die "use a new account name; $DEFAULT_ACCOUNT is the existing key"
    acct_args=(--account "$account")
  fi
}

preflight() {
  info "Preflight"
  [ -x "$GENERATE_KEYS" ] || die "generate_keys not found at $GENERATE_KEYS. Run scripts/build.sh once: it resolves the Sparkle package there"
  if [ -z "$backup" ]; then
    command -v gh >/dev/null 2>&1 || die "gh is missing (install the GitHub CLI)"
  fi
  if [ -n "$backup" ] && [ -e "$backup" ]; then
    die "$backup already exists; generate_keys -x refuses to overwrite. Choose a new path"
  fi
  if [ "$dry" -eq 0 ] && [ -z "$backup" ]; then
    gh auth status >/dev/null 2>&1 || die "gh is not authenticated; run: gh auth login"
    gh api "repos/$REPO/environments/$RELEASE_ENV" >/dev/null 2>&1 || die "the GitHub Environment \"$RELEASE_ENV\" does not exist or gh cannot read it. Create it first (docs/RELEASING.md); nothing was changed"
  fi
}

# Print the public key; make the key first when none exists. Never prints the private key.
ensure_key() {
  local pub="" gen=""
  if pub="$("$GENERATE_KEYS" ${acct_args[@]+"${acct_args[@]}"} -p 2>/dev/null)" && [ -n "$pub" ]; then
    echo "An update key already exists in your keychain${account:+ (account $account)}; it is reused." >&2
  else
    info "No key yet: generating one in the login keychain${account:+ (account $account)}" >&2
    # Sparkle prints its errors on stdout ("User canceled ..."). Default mode prints only the public key.
    gen="$("$GENERATE_KEYS" ${acct_args[@]+"${acct_args[@]}"} 2>&1)" || die "generate_keys failed (allow keychain access when asked): $gen"
    pub="$("$GENERATE_KEYS" ${acct_args[@]+"${acct_args[@]}"} -p)" || die "generate_keys -p found no key after generation"
  fi
  printf '%s\n' "$pub"
}

# Export the private key to $1 (a new file). Output of generate_keys is shown only on failure.
export_key() {
  local file="$1" log rc=0
  log="$("$GENERATE_KEYS" ${acct_args[@]+"${acct_args[@]}"} -x "$file" 2>&1)" || rc=$?
  if [ "$rc" -ne 0 ]; then
    [ ! -e "$file" ] || rm -f "$file"
    die "generate_keys -x failed (exit $rc): $log"
  fi
  [ -f "$file" ] || die "generate_keys -x wrote no file"
  chmod 600 "$file"
}

main() {
  parse_args "$@"
  preflight

  if [ "$dry" -eq 1 ]; then
    local gk="$GENERATE_KEYS${account:+ --account $account}"
    if [ "$rotate" -eq 1 ]; then
      plan "rotate: use the new keychain account \"$account\"; the existing key (account $DEFAULT_ACCOUNT) is not touched"
    fi
    if [ -n "$backup" ]; then
      plan "$gk -p: reuse the key, else $gk to make it"
      plan "$gk -x $backup: export the private key; chmod 600"
      plan "print the public key and tell you to save $backup in your password manager, then delete it"
    else
      plan "make a private temp dir (mode 700); remove it on every exit (also on INT, TERM, HUP)"
      plan "$gk -p: reuse the key, else $gk to make it"
      plan "$gk -x <temp file>: export the private key; chmod 600"
      plan "gh secret set $SECRET_NAME --env $RELEASE_ENV -R $REPO < <temp file>"
      plan "print the public key and the next step"
    fi
    echo "Dry run done. Nothing changed."
    return 0
  fi

  trap cleanup EXIT
  trap 'exit 130' INT TERM HUP
  local pub
  pub="$(ensure_key)"

  if [ -n "$backup" ]; then
    info "Export the backup"
    export_key "$backup"
    echo "Private key saved to $backup (mode 600). Put it in your password manager, then delete the file."
  else
    work="$(mktemp -d "${TMPDIR:-/tmp}/setup-update-key.XXXXXX")"
    info "Set the GitHub secret $SECRET_NAME"
    export_key "$work/key"
    gh secret set "$SECRET_NAME" --env "$RELEASE_ENV" -R "$REPO" <"$work/key" || die "gh secret set $SECRET_NAME failed"
    cleanup
    work=""
  fi

  info "Public key (SUPublicEDKey)"
  echo "$pub"
  if [ -z "$backup" ]; then
    echo "Next: scripts/setup-update-key.sh${account:+ --rotate $account} --backup <new file> to save the private key."
  fi
  if [ "$rotate" -eq 1 ]; then
    echo "Then put this public key in project.yml (MTT_SU_PUBLIC_ED_KEY, line ~101) and merge that PR BEFORE the release run."
  else
    echo "Check that it equals MTT_SU_PUBLIC_ED_KEY in project.yml (line ~101)."
  fi
}

main "$@"
