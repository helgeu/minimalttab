#!/usr/bin/env bash
# Tests for scripts/verify-release.sh: argument handling and output parsing (fixture text).
# Run: scripts/tests/verify-release.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../verify-release.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/verify-release-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
# shellcheck source=scripts/verify-release.sh
source "$SCRIPT"

expect() {
  local want="$1" name="$2"
  shift 2
  local rc=0
  "$@" >"$TMP/out" 2>&1 || rc=$?
  if [ "$rc" -ne "$want" ]; then
    echo "FAIL: $name (exit $rc, want $want)" >&2
    fails=$((fails + 1))
  fi
}

good='Executable=/x/MinimAltTab.app/Contents/MacOS/MinimAltTab
CodeDirectory v=20500 size=900 flags=0x10000(runtime) hashes=20+7 location=embedded
Authority=Apple Development: A (B)
Timestamp=Dec 29, 2026 at 10:00:00
TeamIdentifier=ABCDE12345'
bad='CodeDirectory v=20400 size=900 flags=0x2(adhoc) hashes=20+7 location=embedded
Signature=adhoc'
ents_dbg='<dict><key>com.apple.security.get-task-allow</key><true/></dict>'

expect 0 "runtime flag found" has_runtime_flag <<<"$good"
expect 1 "runtime flag missing" has_runtime_flag <<<"$bad"
expect 0 "timestamp found" has_timestamp <<<"$good"
expect 1 "timestamp missing" has_timestamp <<<"$bad"
expect 0 "get-task-allow found" has_get_task_allow <<<"$ents_dbg"
expect 1 "get-task-allow missing" has_get_task_allow <<<""

expect 2 "no argument" "$SCRIPT"
expect 2 "unknown flag" "$SCRIPT" --bogus
expect 2 "two apps" "$SCRIPT" a b
expect 2 "missing dir" "$SCRIPT" "$TMP/none.app"
expect 0 "developer id found" has_developer_id <<<"Authority=Developer ID Application: A (B)"
expect 1 "developer id missing" has_developer_id <<<"$good"
# codesign stubs: the tests do not depend on the real codesign (absent on Linux CI).
BIN="$TMP/bin"
FW="$TMP/app/Contents/Frameworks/Sparkle.framework"
mkdir -p "$BIN" "$FW/Versions/B/Updater.app" "$TMP/app/Contents"
touch "$FW/Versions/B/Autoupdate" "$TMP/app/Contents/Info.plist"
mkdir -p "$TMP/app/Contents/MacOS"
printf 'MZ\001\000harmless text\000' >"$TMP/app/Contents/MacOS/fake"
# plutil stub: reads "key=value" lines from the fake Info.plist.
# shellcheck disable=SC2016
printf '#!/usr/bin/env bash\ngrep "^$2=" "${@: -1}" | cut -d= -f2-\ntest -n "$(grep "^$2=" "${@: -1}")"\n' >"$BIN/plutil"
chmod +x "$BIN/plutil"
write_plist() {
  printf 'SUFeedURL=\nSUPublicEDKey=\nSUVerifyUpdateBeforeExtraction=true\nSURequireSignedFeed=true\nSURequireFeedBundleIdentifier=true\nSUEnableSystemProfiling=false\nSUAllowsAutomaticUpdates=false\nSUAllowsPackageUpdates=false\n' >"$TMP/app/Contents/Info.plist"
}
write_plist
stub_codesign() { printf '#!/usr/bin/env bash\n%s\n' "$1" >"$BIN/codesign"; chmod +x "$BIN/codesign"; }
run_verify() { PATH="$BIN:$PATH" "$SCRIPT" "$TMP/app" >"$TMP/out" 2>&1; }
has_out() { grep -qF -- "$1" "$TMP/out"; }

stub_codesign 'echo "a.app: code object is not signed at all" >&2; exit 1'
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: codesign --deep --strict" || ! has_out "not signed at all"; then
  echo "FAIL: unsigned app must fail on the codesign check (exit $rc)" >&2; fails=$((fails + 1))
fi

# shellcheck disable=SC2016
stub_codesign 'case "$*" in
  *--entitlements*) echo "cannot read entitlements" >&2; exit 1 ;;
  *-dvv*) printf "CodeDirectory v=20500 size=9 flags=0x10000(runtime) hashes=2\nAuthority=Developer ID Application: A (B)\nTimestamp=Dec 29, 2026\n" ;;
esac'
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: codesign cannot read the entitlements" || has_out "ok: no get-task-allow"; then
  echo "FAIL: unreadable entitlements must fail (exit $rc)" >&2; fails=$((fails + 1))
fi

# shellcheck disable=SC2016
stub_codesign 'case "$*" in
  *-dvv*) printf "CodeDirectory v=20500 size=9 flags=0x10000(runtime) hashes=2\nAuthority=Developer ID Application: A (B)\nTimestamp=Dec 29, 2026\n" ;;
esac'
rc=0; run_verify || rc=$?
if [ "$rc" -ne 0 ] || ! has_out "ok: no get-task-allow"; then
  echo "FAIL: a clean stub app must pass (exit $rc)" >&2; fails=$((fails + 1))
fi

rc=0; run_verify || rc=$?
if [ "$rc" -ne 0 ] || ! has_out "ok: no --demo-windows string in the binary"; then
  echo "FAIL: a binary without the demo flag must pass (exit $rc)" >&2; fails=$((fails + 1))
fi
printf 'MZ\001\000junk\000--demo-windows\000more\000' >"$TMP/app/Contents/MacOS/fake"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: binary contains the string --demo-windows"; then
  echo "FAIL: a binary with the demo flag must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
printf 'MZ\001\000harmless text\000' >"$TMP/app/Contents/MacOS/fake"
# Without strings on PATH the demo check must fail, not pass. PATH holds only the stubs.
NOSTR="$TMP/nostrings"; mkdir -p "$NOSTR"
for tool in codesign plutil; do cp "$BIN/$tool" "$NOSTR/$tool"; done
rc=0; ( PATH="$NOSTR"; verify_no_demo_flag "$TMP/app" ) >"$TMP/out" 2>&1 || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: strings not found"; then
  echo "FAIL: a missing strings tool must fail the demo check (exit $rc)" >&2; fails=$((fails + 1))
fi

# A strings that exists but fails must fail the check (macOS without the Command Line Tools).
SBIN="$TMP/strbin"; mkdir -p "$SBIN"
for tool in codesign plutil; do cp "$BIN/$tool" "$SBIN/$tool"; done
printf '#!/bin/sh\nexit 1\n' >"$SBIN/strings"; chmod +x "$SBIN/strings"
for tool in grep cat; do ln -sf "$(command -v $tool)" "$SBIN/$tool"; done
rc=0; ( PATH="$SBIN"; verify_no_demo_flag "$TMP/app" ) >"$TMP/out" 2>&1 || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: strings failed on"; then
  echo "FAIL: a failing strings must fail the demo check (exit $rc)" >&2; fails=$((fails + 1))
fi
printf '#!/bin/sh\necho "--demo-windows"\n' >"$SBIN/strings"
rc=0; ( PATH="$SBIN"; verify_no_demo_flag "$TMP/app" ) >"$TMP/out" 2>&1 || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: binary contains the string --demo-windows"; then
  echo "FAIL: a strings that prints the demo flag must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
printf '#!/bin/sh\necho "harmless text"\n' >"$SBIN/strings"
rc=0; ( PATH="$SBIN"; verify_no_demo_flag "$TMP/app" ) >"$TMP/out" 2>&1 || rc=$?
if [ "$rc" -ne 0 ] || ! has_out "ok: no --demo-windows string in the binary"; then
  echo "FAIL: a strings with clean output must pass (exit $rc)" >&2; fails=$((fails + 1))
fi

rm -rf "$FW/Versions/B/XPCServices"; mkdir -p "$FW/Versions/B/XPCServices"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: Sparkle XPCServices present"; then
  echo "FAIL: XPCServices must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
rmdir "$FW/Versions/B/XPCServices"

sed -i.bak 's/^SURequireSignedFeed=true/SURequireSignedFeed=false/' "$TMP/app/Contents/Info.plist"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: plist SURequireSignedFeed must be true"; then
  echo "FAIL: a wrong plist value must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
write_plist
sed -i.bak 's/^SUAllowsPackageUpdates=false/SUAllowsPackageUpdates=true/' "$TMP/app/Contents/Info.plist"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: plist SUAllowsPackageUpdates must be false"; then
  echo "FAIL: package updates on must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
write_plist
sed -i.bak '/^SUAllowsPackageUpdates=/d' "$TMP/app/Contents/Info.plist"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: plist SUAllowsPackageUpdates must be false"; then
  echo "FAIL: a missing SUAllowsPackageUpdates must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
write_plist
sed -i.bak '/^SUPublicEDKey=/d' "$TMP/app/Contents/Info.plist"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: plist SUPublicEDKey missing"; then
  echo "FAIL: a missing plist key must fail (exit $rc)" >&2; fails=$((fails + 1))
fi
write_plist

rm -rf "$FW"
rc=0; run_verify || rc=$?
if [ "$rc" -ne 1 ] || ! has_out "FAIL: Sparkle.framework is missing"; then
  echo "FAIL: a missing Sparkle.framework must fail (exit $rc)" >&2; fails=$((fails + 1))
fi

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "verify-release tests ok"
