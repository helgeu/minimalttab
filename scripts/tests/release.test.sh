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
  while [ \$# -gt 0 ]; do if [ \"\$1\" = -exportPath ]; then mkdir -p \"\$2/MinimAltTab.app\"; fi; shift; done
fi"
stub ditto "$LOG; cp -R \"\$1\" \"\$2\""
stub hdiutil "$LOG
case \"\$1\" in
  create) while [ \$# -gt 0 ]; do last=\$1; shift; done; echo dmg >\"\$last\" ;;
  attach) while [ \$# -gt 0 ]; do if [ \"\$1\" = -mountpoint ]; then mkdir -p \"\$2/MinimAltTab.app\"; fi; shift; done ;;
esac"
stub codesign "$LOG
case \"\$*\" in
  *-dvv*) printf 'CodeDirectory v=20500 size=9 flags=0x10000(runtime) hashes=2\nTimestamp=Dec 29, 2026\n' ;;
esac"
stub spctl "$LOG"
stub xcrun "$LOG
case \"\$1 \$2\" in
  'notarytool submit') echo \"{\\\"id\\\":\\\"sub-123\\\",\\\"status\\\":\\\"\${STUB_STATUS:-Accepted}\\\"}\" ;;
  'notarytool log') for a; do last=\$a; done; echo '{\"status\":\"x\"}' >\"\$last\" ;;
esac"

run_release() { # args...; sets RC and OUTTXT
  rm -rf "$TMP/out"
  : >"$TMP/calls"
  RC=0
  OUTTXT="$(env PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" RELEASE_OUT="$TMP/out" TMPDIR="$TMP" \
    APPLE_ID="" APPLE_TEAM_ID="" NOTARY_APP_PASSWORD="" NOTARY_PROFILE="" "$@" 2>&1)" || RC=$?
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
stub gitversion "$LOG; echo 1.2.3"

# ---- Dry run -----------------------------------------------------------------
run_release "$SCRIPT" --version 1.2.3 --build 7 --dry-run
eq "$RC" 0 "dry run exit"
for tool in xcodebuild ditto hdiutil codesign xcrun spctl xcodegen; do
  lacks "$CALLS" "$tool " "dry run must not call $tool"
done
contains "$OUTTXT" "+ xcodebuild" "dry run prints xcodebuild"
contains "$OUTTXT" "+ xcrun notarytool submit" "dry run prints notarytool"
if [ -e "$TMP/out/MinimAltTab-1.2.3.dmg" ]; then fail "dry run made a dmg"; fi

# ---- Full run order and arguments --------------------------------------------
run_release "$SCRIPT" --version 1.2.3 --build 7 --skip-notarize
eq "$RC" 0 "skip-notarize exit"
if [ ! -f "$TMP/out/MinimAltTab-1.2.3.dmg" ]; then fail "dmg file name"; fi
if [ ! -s "$TMP/out/MinimAltTab-1.2.3.dmg.sha256" ]; then fail "sha256 file"; fi
contains "$(cat "$TMP/out/MinimAltTab-1.2.3.dmg.sha256")" "  MinimAltTab-1.2.3.dmg" "sha256 uses the file name"
contains "$(cat "$TMP/out/ExportOptions.plist")" "developer-id" "ExportOptions.plist method"
contains "$CALLS" "MARKETING_VERSION=1.2.3 CURRENT_PROJECT_VERSION=7" "version settings"
contains "$CALLS" "CODE_SIGN_STYLE=Manual CODE_SIGN_IDENTITY=Developer ID Application DEVELOPMENT_TEAM=ABCDE12345" "archive signing settings"
contains "$CALLS" "hdiutil create -srcfolder" "hdiutil create"
contains "$CALLS" "-volname MinimAltTab -format UDZO -o $TMP/out/MinimAltTab-1.2.3.dmg" "hdiutil args"
contains "$CALLS" "codesign -s 22E2B12E334F4D252860DF95B2F14DB3FF053887 --timestamp -i io.github.helgeu.minimalttab.dmg $TMP/out/MinimAltTab-1.2.3.dmg" "codesign dmg args"
lacks "$CALLS" "notarytool" "skip-notarize must not call notarytool"
lacks "$CALLS" "stapler" "skip-notarize must not staple"
a="$(line_of "xcodebuild -project")"; b="$(line_of "xcodebuild -exportArchive")"
c="$(line_of "hdiutil create")"; d="$(line_of "codesign -s")"
if ! { [ -n "$a" ] && [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ]; }; then fail "step order archive<export<dmg<sign ($a $b $c $d)"; fi

# ---- Notarize path -----------------------------------------------------------
SECRET="s3cret-app-password-value"
run_release env APPLE_ID=me@example.com APPLE_TEAM_ID=TEAM123456 NOTARY_APP_PASSWORD="$SECRET" \
  "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 0 "notarize exit"
lacks "$CALLS" "$SECRET" "secret in stub argv"
lacks "$OUTTXT" "$SECRET" "secret in output"
contains "$CALLS" "notarytool submit $TMP/out/MinimAltTab-1.2.3.dmg --apple-id me@example.com --team-id TEAM123456 --password @env:NOTARY_APP_PASSWORD --wait --output-format json" "env sign-in args"
contains "$CALLS" "stapler staple $TMP/out/MinimAltTab-1.2.3.dmg" "staple call"
contains "$CALLS" "stapler validate $TMP/out/MinimAltTab-1.2.3.dmg" "stapler validate dmg"
contains "$CALLS" "spctl -vvv --assess --type exec" "spctl call"
contains "$CALLS" "hdiutil attach -nobrowse -readonly" "attach call"
if [ ! -s "$TMP/out/notary-log.json" ]; then fail "notary log saved"; fi
a="$(line_of "notarytool submit")"; b="$(line_of "notarytool log")"; c="$(line_of "stapler staple")"; d="$(line_of "spctl")"
if ! { [ "$a" -lt "$b" ] && [ "$b" -lt "$c" ] && [ "$c" -lt "$d" ]; }; then fail "order submit<log<staple<spctl ($a $b $c $d)"; fi

run_release "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 0 "keychain profile exit"
contains "$CALLS" "--keychain-profile minimalttab-notary" "default keychain profile"
run_release env NOTARY_PROFILE=other "$SCRIPT" --version 1.2.3 --build 7
contains "$CALLS" "--keychain-profile other" "profile override"

# ---- Notarize failure --------------------------------------------------------
run_release env STUB_STATUS=Invalid "$SCRIPT" --version 1.2.3 --build 7
eq "$RC" 1 "invalid status exit"
contains "$OUTTXT" "sub-123" "failure prints the notary id"
contains "$CALLS" "notarytool log sub-123" "log fetched on failure"
lacks "$CALLS" "stapler" "no staple after failure"
if [ ! -s "$TMP/out/notary-log.json" ]; then fail "notary log saved on failure"; fi
if [ -e "$TMP/out/MinimAltTab-1.2.3.dmg.sha256" ]; then fail "no sha256 after failure"; fi

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "release tests ok"
