#!/usr/bin/env bash
# Tests for scripts/release.sh: arguments, file names, plist, step order, no secret in argv.
# Apple tools are stubs on PATH; they log each call to $TMP/calls.
# Run: scripts/tests/release.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../release.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/release-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
# shellcheck source=scripts/release.sh
source "$SCRIPT"

fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }
eq() { if [ "$1" != "$2" ]; then fail "$3 (got '$1', want '$2')"; fi; }
contains() { if ! grep -qF -- "$2" <<<"$1"; then fail "$3 (missing '$2')"; fi; }
lacks() { if grep -qF -- "$2" <<<"$1"; then fail "$3 (found '$2')"; fi; }

# ---- Pure helpers ------------------------------------------------------------
eq "$(dmg_name 1.2.3)" "MinimAltTab-1.2.3.dmg" "dmg name"
eq "$(dmg_name 1.2.3 -unnotarized)" "MinimAltTab-1.2.3-unnotarized.dmg" "unnotarized dmg name"
if valid_version "1.2"; then fail "1.2 must be invalid"; fi
if valid_version "1.2.3-preview.1"; then fail "preview must be invalid"; fi
valid_version "10.20.30" || fail "10.20.30 must be valid"

plist="$(export_options ABCDE12345)"
contains "$plist" "<key>method</key>"$'\n'"  <string>developer-id</string>" "plist method developer-id"
contains "$plist" "<string>manual</string>" "plist signingStyle manual"
contains "$plist" "<string>Developer ID Application</string>" "plist certificate"
contains "$plist" "<string>ABCDE12345</string>" "plist team"
lacks "$(export_options "")" "teamID" "plist without team has no teamID"

ids='  1) AAAA "Apple Development: A (B)"
  2) 22E2B12E334F4D252860DF95B2F14DB3FF053887 "Developer ID Application: Jane Doe (ABCDE12345)"
  3) F1464E32761F8ED5B097547B65FE223363E2E128 "Developer ID Application: Other (ZZZZZ99999)"'
eq "$(pick_identity <<<"$ids")" "22E2B12E334F4D252860DF95B2F14DB3FF053887 Developer ID Application: Jane Doe (ABCDE12345)" "first Developer ID identity"
eq "$(pick_identity ZZZZZ99999 <<<"$ids")" "F1464E32761F8ED5B097547B65FE223363E2E128 Developer ID Application: Other (ZZZZZ99999)" "identity by team"
if pick_identity NOPE123456 <<<"$ids"; then fail "unknown team must fail"; fi
if pick_identity <<<"  1) AAAA \"Apple Development: A (B)\""; then fail "no Developer ID must fail"; fi
eq "$(team_from_identity "Developer ID Application: Jane Doe (ABCDE12345)")" "ABCDE12345" "team from identity"

# ---- Stubs -------------------------------------------------------------------
BIN="$TMP/bin"
mkdir -p "$BIN"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"; chmod +x "$BIN/$1"; }
# shellcheck disable=SC2016
LOG='printf "%s\n" "$(basename "$0") $*" >>"$STUB_LOG"'
stub xcodegen "$LOG"
stub gitversion "$LOG; echo 1.2.3"
stub security "$LOG; echo '  1) 22E2B12E334F4D252860DF95B2F14DB3FF053887 \"Developer ID Application: Jane Doe (ABCDE12345)\"'"
stub xcodebuild "$LOG
if [ \"\$1\" = -exportArchive ]; then
  while [ \$# -gt 0 ]; do
    if [ \"\$1\" = -exportPath ]; then mkdir -p \"\$2/MinimAltTab.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app\"; touch \"\$2/MinimAltTab.app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate\"; mkdir -p \"\$2/MinimAltTab.app/Contents/MacOS\"; echo bin >\"\$2/MinimAltTab.app/Contents/MacOS/MinimAltTab\"; fi
    if [ \"\$1\" = -exportOptionsPlist ]; then cp \"\$2\" \"\$STUB_LOG.plist\"; fi
    shift
  done
fi"
# plutil stub: every Sparkle key exists; the booleans have the wanted values.
stub plutil "case \"\$2\" in SUEnableSystemProfiling|SUAllowsAutomaticUpdates|SUAllowsPackageUpdates) echo false ;; SUFeedURL|SUPublicEDKey) echo ;; *) echo true ;; esac"
stub ditto "$LOG; cp -R \"\$1\" \"\$2\""
stub hdiutil "$LOG
case \"\$1\" in
  create) while [ \$# -gt 0 ]; do last=\$1; shift; done; echo dmg >\"\$last\" ;;
  attach) while [ \$# -gt 0 ]; do if [ \"\$1\" = -mountpoint ]; then mkdir -p \"\$2/MinimAltTab.app/Contents/Frameworks/Sparkle.framework/Versions/B/Updater.app\"; touch \"\$2/MinimAltTab.app/Contents/Frameworks/Sparkle.framework/Versions/B/Autoupdate\"; mkdir -p \"\$2/MinimAltTab.app/Contents/MacOS\"; echo bin >\"\$2/MinimAltTab.app/Contents/MacOS/MinimAltTab\"; fi; shift; done ;;
esac"
stub codesign "$LOG
if [ -n \"\${STUB_FAIL_MNT:-}\" ] && [[ \"\$*\" == */mnt/* ]]; then exit 1; fi
case \"\$*\" in
  *-dvv*) printf 'CodeDirectory v=20500 size=9 flags=0x10000(runtime) hashes=2\nAuthority=Developer ID Application: Jane Doe (ABCDE12345)\nTimestamp=Dec 29, 2026\n' ;;
esac"
stub spctl "$LOG"
stub xcrun "$LOG
case \"\$1 \$2\" in
  'notarytool submit') if [ -n \"\${STUB_NOID:-}\" ]; then echo '{}'; else echo \"{\\\"id\\\":\\\"sub-123\\\",\\\"status\\\":\\\"\${STUB_STATUS:-Accepted}\\\"}\"; fi ;;
  'notarytool log') if [ -n \"\${STUB_LOGFAIL:-}\" ]; then exit 1; fi; for a; do last=\$a; done; echo '{\"status\":\"x\"}' >\"\$last\" ;;
esac"

run_release() { # args...; sets RC and OUTTXT
  rm -rf "$TMP/out"
  : >"$TMP/calls"
  RC=0
  OUTTXT="$(env PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" RELEASE_OUT="$TMP/out" TMPDIR="$TMP" \
    APPLE_TEAM_ID="" NOTARY_PROFILE="" "$@" 2>&1)" || RC=$?
  CALLS="$(cat "$TMP/calls")"
}
line_of() { grep -nF -- "$1" <<<"$CALLS" | head -n 1 | cut -d: -f1; }

# ---- Arguments ---------------------------------------------------------------
run_release "$SCRIPT" --help
eq "$RC" 0 "--help exit"; contains "$OUTTXT" "usage:" "--help usage"
run_release "$SCRIPT" --bogus; eq "$RC" 2 "unknown flag exit"
run_release "$SCRIPT" --version; eq "$RC" 2 "--version needs value"
run_release "$SCRIPT" --version 1.2 --dry-run; eq "$RC" 2 "bad version exit"
run_release "$SCRIPT" --version 1.2.3 --build x --dry-run; eq "$RC" 2 "bad build exit"
rm "$BIN/gitversion"
run_release "$SCRIPT" --dry-run
if [ "$RC" -ne 1 ]; then fail "no version and no GitVersion must fail (exit $RC)"; fi
contains "$OUTTXT" "GitVersion is not installed" "no GitVersion message"
stub gitversion "$LOG; echo 1.2.3"

# ---- Dry run -----------------------------------------------------------------
run_release "$SCRIPT" --version 1.2.3 --build 7 --dry-run
eq "$RC" 0 "dry run exit"
for tool in xcodebuild ditto hdiutil codesign xcrun spctl xcodegen; do
  lacks "$CALLS" "$tool " "dry run must not call $tool"
done
contains "$OUTTXT" "+ xcodebuild" "dry run prints xcodebuild"
contains "$OUTTXT" "+ xcrun notarytool submit" "dry run prints notarytool"
if [ -e "$TMP/out" ]; then fail "dry run wrote to the output folder"; fi
contains "$OUTTXT" "developer-id" "dry run prints the plist"
if ls -d "$TMP"/release.* >/dev/null 2>&1; then fail "dry run made a temp dir"; fi
contains "$OUTTXT" "write .sha256" "notarized dry run mentions .sha256"
run_release "$SCRIPT" --version 1.2.3 --build 7 --skip-notarize --dry-run
lacks "$OUTTXT" ".sha256" "skip-notarize dry run must not mention .sha256"

# The dry-run output must not carry the team ID, the identity name or the certificate hash (mtt-cse.9).
run_release "$SCRIPT" --version 1.2.3 --build 7 --dry-run
for value in ABCDE12345 22E2B12E334F4D252860DF95B2F14DB3FF053887 "Jane Doe"; do
  lacks "$OUTTXT" "$value" "dry run must not print '$value'"
done
contains "$OUTTXT" "<string><team ID></string>" "dry run plist shows a team placeholder"
contains "$OUTTXT" "DEVELOPMENT_TEAM=\\<team\\ ID\\>" "dry run xcodebuild shows a team placeholder"
contains "$OUTTXT" "codesign -s \\<signing\\ identity\\ SHA-1\\>" "dry run codesign shows a hash placeholder"
run_release env APPLE_TEAM_ID=ZZZZZ99999 "$SCRIPT" --version 1.2.3 --build 7 --dry-run
eq "$RC" 0 "dry run with a team and no matching identity exits 0"
lacks "$OUTTXT" "ZZZZZ99999" "dry run must not print a team ID from the environment"
contains "$OUTTXT" "DEVELOPMENT_TEAM=\\<team\\ ID\\>" "dry run with an env team shows a placeholder"

# The dry-run cleanup must not remove a relative path: make a folder named like the dry-run work path.
mkdir -p "$TMP/cwd/<work>"
(cd "$TMP/cwd" && env PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" RELEASE_OUT="$TMP/out" TMPDIR="$TMP" "$SCRIPT" --version 1.2.3 --build 7 --dry-run >/dev/null 2>&1)
if [ ! -d "$TMP/cwd/<work>" ]; then fail "dry run removed a relative <work> folder"; fi

# ---- Skip notarize: order and arguments --------------------------------------
run_release "$SCRIPT" --version 1.2.3 --build 7 --skip-notarize
eq "$RC" 0 "skip-notarize exit"
U="$TMP/out/MinimAltTab-1.2.3-unnotarized.dmg"
if [ ! -f "$U" ]; then fail "unnotarized dmg name"; fi
if [ -e "$TMP/out/MinimAltTab-1.2.3.dmg" ]; then fail "skip-notarize must not use the release name"; fi
if ls "$TMP"/out/*.sha256 >/dev/null 2>&1; then fail "skip-notarize must write no sha256"; fi
contains "$(cat "$TMP/calls.plist")" "<string>developer-id</string>" "ExportOptions.plist method"
contains "$CALLS" "MARKETING_VERSION=1.2.3 CURRENT_PROJECT_VERSION=7" "version settings"
contains "$CALLS" "-derivedDataPath" "derived data path"
contains "$CALLS" "CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=Developer ID Application DEVELOPMENT_TEAM=ABCDE12345" "archive signing settings"
contains "$CALLS" "hdiutil create -srcfolder" "hdiutil create"
contains "$CALLS" "-volname MinimAltTab -format UDZO -o " "hdiutil args"
contains "$CALLS" "codesign -s 22E2B12E334F4D252860DF95B2F14DB3FF053887 --timestamp -i io.github.helgeu.minimalttab.dmg " "codesign dmg args"
lacks "$CALLS" "notarytool" "skip-notarize must not call notarytool"
lacks "$CALLS" "stapler" "skip-notarize must not staple"
a="$(line_of "xcodebuild -project")"; b="$(line_of "xcodebuild -exportArchive")"
c="$(line_of "hdiutil create")"; d="$(line_of "codesign -s")"
if ! { [ -n "$a" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ]; }; then fail "step order archive<export<dmg<sign ($a $b $c $d)"; fi

# ---- Notarize path -----------------------------------------------------------
run_release "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 0 "notarize exit"
D="$TMP/out/MinimAltTab-1.2.3.dmg"
if [ ! -f "$D" ]; then fail "dmg file name"; fi
contains "$(cat "$D.sha256")" "  MinimAltTab-1.2.3.dmg" "sha256 uses the file name"
contains "$CALLS" "--keychain-profile minimalttab-notary --wait --output-format json" "default keychain profile"
lacks "$CALLS" "--password" "no password option"
lacks "$CALLS" "--keychain " "no --keychain by default"
contains "$CALLS" "stapler staple " "staple call"
contains "$CALLS" "stapler validate " "stapler validate dmg"
if grep -E 'stapler (validate|staple) .*\.app' <<<"$CALLS" >/dev/null; then fail "stapler must not touch the app"; fi
eq "$(grep -c '^spctl ' <<<"$CALLS")" 1 "spctl runs once"
contains "$CALLS" "hdiutil attach -nobrowse -readonly" "attach call"
contains "$CALLS" "hdiutil detach" "detach call"
if [ ! -s "$TMP/out/notary-log.json" ]; then fail "notary log saved"; fi
if [ ! -d "$TMP/out/MinimAltTab.app" ]; then fail "app published"; fi
a="$(line_of "notarytool submit")"; b="$(line_of "notarytool log")"; c="$(line_of "stapler staple")"; d="$(line_of "spctl")"
if ! { [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ]; }; then fail "order submit<log<staple<spctl ($a $b $c $d)"; fi

run_release env NOTARY_PROFILE=other "$SCRIPT" --version 1.2.3 --build 7 --keychain /tmp/ci.keychain-db
contains "$CALLS" "--keychain-profile other --keychain /tmp/ci.keychain-db" "profile and keychain override"
run_release env APPLE_TEAM_ID=ZZZZZ99999 "$SCRIPT" --version 1.2.3 --build 7 --skip-notarize
if [ "$RC" -ne 1 ]; then fail "team without identity must fail (exit $RC)"; fi

# A skip-notarize run keeps the notarized app of an earlier run.
run_release "$SCRIPT" --version 1.2.3 --build 7
echo keep >"$TMP/out/MinimAltTab.app/marker"
RC=0; PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" RELEASE_OUT="$TMP/out" TMPDIR="$TMP" "$SCRIPT" --version 1.2.3 --build 7 --skip-notarize >/dev/null 2>&1 || RC=$?
eq "$RC" 0 "skip-notarize after notarize exit"
if [ ! -f "$TMP/out/MinimAltTab.app/marker" ]; then fail "skip-notarize replaced the notarized app"; fi
if [ ! -f "$TMP/out/MinimAltTab-1.2.3.dmg.sha256" ]; then fail "skip-notarize removed the notarized sha256"; fi

# ---- Failures ----------------------------------------------------------------
no_outputs() { # $1 = name
  if ls "$TMP"/out/*.dmg "$TMP"/out/*.sha256 >/dev/null 2>&1; then fail "$1: dmg or sha256 left behind"; fi
}
run_release env STUB_STATUS=Invalid "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 1 "invalid status exit"
contains "$OUTTXT" "sub-123" "failure prints the notary id"
contains "$CALLS" "notarytool log sub-123" "log fetched on failure"
lacks "$CALLS" "stapler" "no staple after failure"
if [ ! -s "$TMP/out/notary-log.json" ]; then fail "notary log saved on failure"; fi
no_outputs "invalid"

run_release env STUB_NOID=1 "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 1 "no id exit"; contains "$OUTTXT" "no submission id" "no id message"; no_outputs "no id"

run_release env STUB_LOGFAIL=1 "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 0 "log fetch failure with Accepted still passes"
contains "$OUTTXT" "could not fetch the notary log" "log fetch warning"

mkdir -p "$TMP/out"; echo stale >"$TMP/out/notary-log.json"
RC=0; PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" RELEASE_OUT="$TMP/out" TMPDIR="$TMP" STUB_LOGFAIL=1 STUB_STATUS=Invalid \
  "$SCRIPT" --version 1.2.3 --build 7 >/dev/null 2>&1 || RC=$?
if [ -e "$TMP/out/notary-log.json" ]; then fail "stale notary log must be removed"; fi

run_release env STUB_FAIL_MNT=1 "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 1 "verify failure exit"
if ! grep -qE '^hdiutil detach .*/mnt -force' <<<"$CALLS"; then fail "mounted dmg must be detached after a failed check"; fi
no_outputs "verify failure"

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "release tests ok"
