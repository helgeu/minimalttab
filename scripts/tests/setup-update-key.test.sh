#!/usr/bin/env bash
# Tests for scripts/setup-update-key.sh with stub generate_keys and gh on PATH.
# The script never touches the keychain or GitHub here. Run: scripts/tests/setup-update-key.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../setup-update-key.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/setup-update-key-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

# GNU stat first (Linux CI), BSD stat second (macOS). GNU "stat -f" is "filesystem status" and
# prints text on stdout even for a bad format, so BSD must not go first.
mode_of() { stat -Lc %a "$1" 2>/dev/null || stat -f %Lp "$1"; }

fail() {
  echo "FAIL: $*" >&2
  fails=$((fails + 1))
}

PRIV="STUB-PRIVATE-SEED-s3cr3tXYZ"
PUB="STUBPUBLICKEYabc123="

mkdir -p "$TMP/bin"
for t in bash env cat grep tr head find mktemp rm dirname basename ls mkdir chmod stat touch sleep; do
  ln -sf "$(command -v "$t")" "$TMP/bin/$t"
done
cat >"$TMP/generate_keys" <<'EOF2'
#!/usr/bin/env bash
echo "generate_keys $*" >>"$STUB_LOG/argv.log"
if [ "${1:-}" = "--account" ]; then
  echo "$2" >>"$STUB_LOG/account.log"
  shift 2
fi
case "${1:-}" in
  -p)
    [ -f "$STUB_LOG/keychain" ] || { echo "ERROR: No existing signing key found!"; exit 1; }
    echo "$STUB_PUB"
    ;;
  -x)
    [ -z "${STUB_X_FAIL:-}" ] || { echo "ERROR: Failed to write exported file"; exit 1; }
    [ ! -e "$2" ] || { echo "ERROR: private-key-file already exists: $2"; exit 1; }
    printf '%s' "$STUB_PRIV" >"$2"
    echo "$2" >"$STUB_LOG/exported.path"
    ;;
  "")
    [ -z "${STUB_GEN_FAIL:-}" ] || { echo "ERROR: User canceled the authorization request"; exit 1; }
    touch "$STUB_LOG/keychain"
    echo "A key has been generated and saved in your keychain. <string>$STUB_PUB</string>"
    ;;
esac
EOF2
cat >"$TMP/bin/gh" <<'EOF2'
#!/usr/bin/env bash
echo "gh $*" >>"$STUB_LOG/argv.log"
if [ "${1:-}" = "api" ] && [ -n "${STUB_NO_ENV:-}" ]; then exit 1; fi
if [ "${1:-}" = "secret" ] && [ "${2:-}" = "set" ]; then
  # The exported key file is the stdin of this stub; generate_keys -x logged its path.
  p="$(cat "$STUB_LOG/exported.path")"
  { stat -Lc %a "$p" 2>/dev/null || stat -f %Lp "$p"; } >"$STUB_LOG/secret.mode"
  echo $PPID >"$STUB_LOG/script.pid"
  [ -z "${STUB_GH_SLEEP:-}" ] || sleep "$STUB_GH_SLEEP"
  cat >"$STUB_LOG/secret.$3"
  [ -z "${STUB_GH_FAIL:-}" ] || { echo "gh: boom" >&2; exit 1; }
fi
[ "${1:-}" != "auth" ] || [ -z "${STUB_NOAUTH:-}" ] || exit 1
exit 0
EOF2
chmod +x "$TMP/generate_keys" "$TMP/bin/gh"

prepare_keychain() { mkdir -p "$TMP/$1/log" && touch "$TMP/$1/log/keychain"; }

# run <name> <args...>: sets rc, out; $WORK is the TMPDIR of the script.
run() {
  local name="$1"
  shift
  LOG="$TMP/$name/log"
  WORK="$TMP/$name/tmp"
  mkdir -p "$LOG" "$WORK"
  rc=0
  env PATH="${RUN_PATH:-$TMP/bin}" TMPDIR="$WORK" STUB_LOG="$LOG" STUB_PUB="$PUB" STUB_PRIV="$PRIV" \
    MTT_GENERATE_KEYS="${GK:-$TMP/generate_keys}" "$SCRIPT" "$@" >"$TMP/$name/out" 2>&1 </dev/null || rc=$?
  out="$(cat "$TMP/$name/out")"
}
expect_rc() { [ "$rc" -eq "$1" ] || fail "$2 (exit $rc, want $1): $out"; }
expect_out() { [[ "$out" == *"$1"* ]] || fail "$2: output lacks '$1'"; }
expect_no_private() {
  [[ "$out" != *"$PRIV"* ]] || fail "$1: private key in output"
  if grep -qF -- "$PRIV" "$LOG/argv.log" 2>/dev/null; then fail "$1: private key in argv"; fi
}
expect_no_tmp() {
  local left
  left="$(find "$WORK" -mindepth 1 | head -n 1)"
  [ -z "$left" ] || fail "$1: temp file left behind: $left"
}

# ---- help and flags ----
run help --help
expect_rc 0 help
expect_out "Usage: scripts/setup-update-key.sh" help
run badflag --bogus
expect_rc 1 badflag
expect_out "unknown argument: --bogus" badflag
run nobackuparg --backup
expect_rc 1 nobackuparg
expect_out "--backup needs a file path" nobackuparg

# ---- --rotate: name checks ----
run rotate-noname --rotate
expect_rc 1 "rotate without a name"
expect_out "--rotate needs an account name" "rotate without a name"
run rotate-default --rotate ed25519
expect_rc 1 "rotate to the existing account"
expect_out "use a new account name; ed25519 is the existing key" "rotate to the existing account"
long65="$(printf '%065d' 0)"
# shellcheck disable=SC2016
for bad in "" "-x" "--help" "a b" "../k" ".hidden" 'a;b' '$(x)' "$long65" "ED25519" "Ed25519"; do
  run rotate-bad --rotate "$bad"
  expect_rc 1 "rotate bad name '$bad'"
  [[ "$out" == *"bad account name"* || "$out" == *"ed25519 is the existing key"* ]] || fail "rotate bad name '$bad': wrong error: $out"
  [[ "$out" != *"Usage:"* || "$bad" != "--help" ]] || fail "rotate bad name --help printed the usage"
  [ ! -e "$LOG/argv.log" ] || fail "rotate bad name '$bad' called a tool"
done

run rotate-64 --dry-run --rotate "$(printf '%064d' 0)"
expect_rc 0 "rotate with a 64-character name"
run rotate-empty-dry --dry-run --rotate ""
expect_rc 1 "rotate with an empty name, dry run"
run rotate-empty-back --rotate "" --backup "$TMP/empty.key"
expect_rc 1 "rotate with an empty name and backup"
[ ! -e "$TMP/empty.key" ] || fail "empty rotate name wrote a backup"

# ---- dry run changes nothing and runs no tool ----
for flags in "" "--backup $TMP/b.key"; do
  # shellcheck disable=SC2086
  run dry --dry-run $flags
  expect_rc 0 "dry run $flags"
  expect_out "Nothing changed" "dry run $flags"
  [ ! -e "$LOG/argv.log" ] || fail "dry run called a tool: $(cat "$LOG/argv.log")"
  expect_no_tmp "dry run"
done
[ ! -e "$TMP/b.key" ] || fail "dry run wrote the backup"
run dry-rotate --dry-run --rotate minimalttab-release-2027
expect_rc 0 "dry run rotate"
expect_out "--account minimalttab-release-2027" "dry run rotate plan"
expect_out "Nothing changed" "dry run rotate"
[ ! -e "$LOG/argv.log" ] || fail "dry run rotate called a tool: $(cat "$LOG/argv.log")"

# ---- missing tools ----
GK="$TMP/nope" run nogk
expect_rc 1 "missing generate_keys"
expect_out "generate_keys not found" "missing generate_keys"
expect_out "scripts/build.sh" "missing generate_keys names the fix"
mkdir -p "$TMP/bin-nogh"
for t in "$TMP"/bin/*; do [ "$(basename "$t")" = gh ] || ln -sf "$(readlink "$t" || echo "$t")" "$TMP/bin-nogh/$(basename "$t")"; done
RUN_PATH="$TMP/bin-nogh" run nogh
expect_rc 1 "missing gh"
expect_out "gh is missing" "missing gh"
STUB_NO_ENV=1 run noenv
expect_rc 1 "missing environment"
expect_out "Environment \"release\" does not exist" "missing environment"
[ ! -e "$LOG/exported.path" ] || fail "missing environment: the key was exported"
STUB_NOAUTH=1 run noauth
expect_rc 1 "gh not authenticated"
expect_out "gh is not authenticated" "gh not authenticated"

# ---- new key: generated, secret set from the file, only the public key shown ----
run fresh
expect_rc 0 "fresh run"
grep -q '^generate_keys $' "$LOG/argv.log" || fail "fresh run must generate a key"
[ "$(cat "$LOG/secret.SPARKLE_ED_PRIVATE_KEY")" = "$PRIV" ] || fail "secret value wrong"
grep -q 'gh secret set SPARKLE_ED_PRIVATE_KEY --env release -R helgeu/minimalttab$' "$LOG/argv.log" || fail "gh argv shape"
grep -q 'gh api repos/helgeu/minimalttab/environments/release' "$LOG/argv.log" || fail "preflight did not check the environment"
[ "$(cat "$LOG/secret.mode")" = "600" ] || fail "key file mode is '$(cat "$LOG/secret.mode")', want 600"
expect_no_private fresh
expect_no_tmp fresh
[ ! -e "$(cat "$LOG/exported.path")" ] || fail "exported file still exists"
expect_out "$PUB" "public key shown"
expect_out "Check that it equals MTT_SU_PUBLIC_ED_KEY" "fresh run: check line"
[ "$(grep -c -F "$PUB" "$TMP/fresh/out")" -ge 1 ] || fail "public key missing"

# ---- without --rotate: argv has no --account ----
if grep -q -- '--account' "$LOG/argv.log"; then fail "fresh run passed --account"; fi
[ ! -e "$LOG/account.log" ] || fail "fresh run passed an account to generate_keys"

# ---- generate_keys failure text reaches the owner ----
STUB_GEN_FAIL=1 run genfail
expect_rc 1 "generate_keys failure"
expect_out "User canceled the authorization request" "generate_keys error text"
expect_no_tmp genfail

# ---- signals: exit 130 and no temp dir ----
# check-guards.sh allows only terminate_pid (SIGTERM). INT and HUP share one trap line, so a
# static check covers them.
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"
prepare_keychain sig
LOG="$TMP/sig/log"
WORK="$TMP/sig/tmp"
mkdir -p "$WORK"
env PATH="$TMP/bin" TMPDIR="$WORK" STUB_LOG="$LOG" STUB_PUB="$PUB" STUB_PRIV="$PRIV" STUB_GH_SLEEP=2 \
  MTT_GENERATE_KEYS="$TMP/generate_keys" "$SCRIPT" >"$TMP/sig/out" 2>&1 </dev/null &
bg=$!
tries=0
until [ -f "$LOG/script.pid" ] || [ "$tries" -ge 50 ]; do
  sleep 0.1
  tries=$((tries + 1))
done
[ -f "$LOG/script.pid" ] || fail "signal: script did not reach gh"
terminate_pid "$(cat "$LOG/script.pid")" || true
rc=0
wait "$bg" || rc=$?
[ "$rc" -eq 130 ] || fail "signal: exit $rc, want 130"
expect_no_tmp "signal"
grep -q "^  trap 'exit 130' INT TERM HUP$" "$SCRIPT" || fail "trap line must name INT TERM HUP"

# ---- existing key: reused, never regenerated ----
prepare_keychain reuse
run reuse
expect_rc 0 "reuse run"
if grep -q '^generate_keys $' "$LOG/argv.log"; then fail "reuse regenerated the key"; fi
expect_out "reused" "reuse message"
expect_no_private reuse
expect_no_tmp reuse

# ---- failures: temp file gone, no private key in output ----
prepare_keychain exportfail
STUB_X_FAIL=1 run exportfail
expect_rc 1 "export failure"
expect_out "generate_keys -x failed" "export failure"
expect_no_private exportfail
expect_no_tmp exportfail

prepare_keychain ghfail
STUB_GH_FAIL=1 run ghfail
expect_rc 1 "gh failure"
expect_out "gh secret set SPARKLE_ED_PRIVATE_KEY failed" "gh failure"
[ -f "$LOG/exported.path" ] || fail "gh failure: the key was not exported before gh ran"
[ ! -e "$(cat "$LOG/exported.path")" ] || fail "gh failure: exported file still exists"
expect_no_private ghfail
expect_no_tmp ghfail

# ---- backup mode: no secret, file mode 600, refuses an existing file ----
prepare_keychain backup
run backup --backup "$TMP/backup.key"
expect_rc 0 "backup"
[ "$(cat "$TMP/backup.key")" = "$PRIV" ] || fail "backup content wrong"
[ "$(mode_of "$TMP/backup.key")" = "600" ] || fail "backup mode is not 600"
if grep -q 'gh secret' "$LOG/argv.log"; then fail "backup set a secret"; fi
expect_no_private backup
expect_out "$PUB" "backup shows the public key"
expect_out "Check that it equals MTT_SU_PUBLIC_ED_KEY" "backup run: check line"
run backup-exists --backup "$TMP/backup.key"
expect_rc 1 "backup exists"
expect_out "already exists" "backup exists"
[ "$(cat "$TMP/backup.key")" = "$PRIV" ] || fail "existing backup was changed"
prepare_keychain backupfail
STUB_X_FAIL=1 run backupfail --backup "$TMP/never.key"
expect_rc 1 "backup failure"
[ ! -e "$TMP/never.key" ] || fail "failed backup left a file"
expect_no_private backupfail

# ---- rotate: every generate_keys call gets --account <name>; the secret is set ----
run rotate --rotate minimalttab-release-2027
expect_rc 0 "rotate run"
grep -q '^generate_keys --account minimalttab-release-2027 -p$' "$LOG/argv.log" || fail "rotate: -p call lacks the account"
grep -q '^generate_keys --account minimalttab-release-2027$' "$LOG/argv.log" || fail "rotate: bare call lacks the account"
grep -q '^generate_keys --account minimalttab-release-2027 -x ' "$LOG/argv.log" || fail "rotate: -x call lacks the account"
if grep '^generate_keys' "$LOG/argv.log" | grep -qv -- '--account minimalttab-release-2027'; then fail "rotate: a call has no account"; fi
grep -q 'gh secret set SPARKLE_ED_PRIVATE_KEY --env release -R helgeu/minimalttab$' "$LOG/argv.log" || fail "rotate: secret not set"
[ "$(cat "$LOG/secret.SPARKLE_ED_PRIVATE_KEY")" = "$PRIV" ] || fail "rotate: secret value wrong"
expect_out "$PUB" "rotate shows the public key"
expect_out "MTT_SU_PUBLIC_ED_KEY" "rotate names the project.yml key"
expect_out "BEFORE the release run" "rotate names the merge order"
expect_no_private rotate
expect_no_tmp rotate

# ---- rotate with an existing key in that account: reused, -p gets the account ----
prepare_keychain rotate-reuse
run rotate-reuse --rotate minimalttab-release-2027
expect_rc 0 "rotate reuse"
expect_out "reused" "rotate reuse message"
if grep -q '^generate_keys --account minimalttab-release-2027$' "$LOG/argv.log"; then fail "rotate reuse regenerated the key"; fi

# ---- rotate with backup: -x gets the account args; no secret ----
prepare_keychain rotate-backup
run rotate-backup --rotate minimalttab-release-2027 --backup "$TMP/rotate.key"
expect_rc 0 "rotate backup"
grep -q "^generate_keys --account minimalttab-release-2027 -x $TMP/rotate.key\$" "$LOG/argv.log" || fail "rotate backup: -x call lacks the account"
grep -q '^generate_keys --account minimalttab-release-2027 -p$' "$LOG/argv.log" || fail "rotate backup: -p call lacks the account"
[ "$(cat "$TMP/rotate.key")" = "$PRIV" ] || fail "rotate backup content wrong"
[ "$(mode_of "$TMP/rotate.key")" = "600" ] || fail "rotate backup mode is not 600"
if grep -q 'gh secret' "$LOG/argv.log"; then fail "rotate backup set a secret"; fi
expect_out "BEFORE the release run" "rotate backup names the merge order"
expect_no_private rotate-backup

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "setup-update-key tests ok"
