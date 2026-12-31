#!/usr/bin/env bash
# Tests for scripts/appcast.sh with stub Sparkle tools: tool calls, key on stdin only, bundle identifier fix.
# Run: scripts/tests/appcast.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../appcast.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/appcast-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0

fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }
eq() { if [ "$1" != "$2" ]; then fail "$3 (got '$1', want '$2')"; fi; }
contains() { if ! grep -qF -- "$2" <<<"$1"; then fail "$3 (missing '$2')"; fi; }
lacks() { if grep -qF -- "$2" <<<"$1"; then fail "$3 (found '$2')"; fi; }

KEY="FAKEKEY-do-not-print-0123456789"
BIN="$TMP/sparkle"
mkdir -p "$BIN"
# The stubs log their argv and their stdin. STUB_NO_BID leaves the bundle identifier out of the feed.
cat >"$BIN/generate_appcast" <<'EOS'
#!/usr/bin/env bash
echo "generate_appcast $*" >>"$STUB_LOG"
echo "stdin: $(cat)" >>"$STUB_LOG"
for last; do :; done
echo "files: $(ls "$last" | sort | tr '\n' ' ')" >>"$STUB_LOG"
{
  echo '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>'
  if [ -z "${STUB_NO_BID:-}" ]; then echo '<sparkle:bundleIdentifier>io.github.helgeu.minimalttab</sparkle:bundleIdentifier>'; fi
  echo '<item><sparkle:version>7</sparkle:version><enclosure url="x" length="4" sparkle:edSignature="c2ln"/></item></channel></rss>'
} >"$last/appcast.xml"
EOS
cat >"$BIN/sign_update" <<'EOS'
#!/usr/bin/env bash
echo "sign_update $*" >>"$STUB_LOG"
echo "stdin: $(cat)" >>"$STUB_LOG"
echo '<!-- re-signed -->' >>"${!#}"
EOS
chmod +x "$BIN/generate_appcast" "$BIN/sign_update"

DIR="$TMP/release"
mkdir -p "$DIR"
echo dmg >"$DIR/MinimAltTab-1.2.3.dmg"
echo "- A fix" >"$DIR/MinimAltTab-1.2.3.md"

run_appcast() {
  : >"$TMP/log"
  RC=0
  OUTTXT="$(env "$@" 2>&1)" || RC=$?
  LOGTXT="$(cat "$TMP/log")"
}
base=(SPARKLE_BIN="$BIN" STUB_LOG="$TMP/log" TMPDIR="$TMP")
no_key_in_argv() { # $1 = label
  if grep -v '^stdin:' "$TMP/log" | grep -qF -- "$KEY"; then fail "key in a tool argv ($1)"; fi
}

run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --version 1.2.3 --dir "$DIR"
eq "$RC" 0 "run exit"
contains "$LOGTXT" "generate_appcast --ed-key-file - --download-url-prefix https://github.com/helgeu/minimalttab/releases/download/v1.2.3/ --link https://github.com/helgeu/minimalttab/releases/tag/v1.2.3 --embed-release-notes --maximum-deltas 0 " "generate_appcast options"
contains "$LOGTXT" "stdin: $KEY" "key reaches generate_appcast on stdin"
contains "$LOGTXT" "files: MinimAltTab-1.2.3.dmg MinimAltTab-1.2.3.md" "work folder holds only the dmg and the notes"
lacks "$LOGTXT" "sign_update" "no second signing when the identifier is there"
[ -f "$DIR/appcast.xml" ] || fail "appcast.xml written to the output folder"
lacks "$OUTTXT" "$KEY" "key not in the output"
no_key_in_argv "first run"

rm -f "$DIR/appcast.xml"
run_appcast "${base[@]}" STUB_NO_BID=1 SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --version 1.2.3 --dir "$DIR"
eq "$RC" 0 "missing identifier: exit"
contains "$(cat "$DIR/appcast.xml")" "<sparkle:bundleIdentifier>io.github.helgeu.minimalttab</sparkle:bundleIdentifier>" "identifier added"
contains "$LOGTXT" "sign_update --ed-key-file - " "feed signed again"
contains "$LOGTXT" "stdin: $KEY" "key reaches sign_update on stdin"
lacks "$OUTTXT" "$KEY" "key not in the output (second run)"
no_key_in_argv "second run"

run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY= "$SCRIPT" --version 1.2.3 --dir "$DIR"
eq "$RC" 1 "no key exit"
contains "$OUTTXT" "SPARKLE_ED_PRIVATE_KEY is not set" "no key message"
run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --version 1.2.4 --dir "$DIR"
eq "$RC" 1 "no dmg exit"
rm "$DIR/MinimAltTab-1.2.3.md"
run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --version 1.2.3 --dir "$DIR"
eq "$RC" 1 "no notes exit"
contains "$OUTTXT" "release-notes.sh" "no notes message"
run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --version bad
eq "$RC" 2 "bad version exit"
run_appcast "${base[@]}" SPARKLE_ED_PRIVATE_KEY="$KEY" "$SCRIPT" --bogus
eq "$RC" 2 "unknown flag exit"

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "appcast tests ok"
