#!/usr/bin/env bash
# Tests for scripts/publish.sh: run checks, checksum, tag and release command. gh and git are stubs.
# Run: scripts/tests/publish.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../publish.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/publish-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
# shellcheck source=scripts/publish.sh
source "$SCRIPT"

fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }
eq() { if [ "$1" != "$2" ]; then fail "$3 (got '$1', want '$2')"; fi; }
contains() { if ! grep -qF -- "$2" <<<"$1"; then fail "$3 (missing '$2')"; fi; }
lacks() { if grep -qF -- "$2" <<<"$1"; then fail "$3 (found '$2')"; fi; }

command -v xmllint >/dev/null 2>&1 || { echo "FAIL: xmllint missing (install libxml2-utils)" >&2; exit 1; }
SHA=0123456789abcdef0123456789abcdef01234567
eq "$(version_from_dmg MinimAltTab-1.2.3.dmg)" "1.2.3" "version from dmg"
if version_from_dmg MinimAltTab-1.2.3-unnotarized.dmg >/dev/null; then fail "unnotarized dmg must be refused"; fi
if version_from_dmg MinimAltTab-1.2.dmg >/dev/null; then fail "short version must be refused"; fi
ok_json="{\"workflowName\":\"Release\",\"headBranch\":\"main\",\"status\":\"completed\",\"conclusion\":\"success\",\"headSha\":\"$SHA\"}"
eq "$(check_run "$ok_json")" "$SHA" "good run gives the sha"
for bad in '"workflowName":"Release"/"workflowName":"CI"' '"headBranch":"main"/"headBranch":"x"' '"conclusion":"success"/"conclusion":"failure"'; do
  if check_run "${ok_json/${bad%%/*}/${bad#*/}}" >/dev/null 2>&1; then fail "run must be refused: $bad"; fi
done

# Fixture appcasts with fake signatures. The stub dmg has 4 bytes ("dmg\n"). Build number: 77.
make_appcast() { # $1 = file; env overrides: V (build), SV, URL, LEN, SIG, BID, ITEMS, FEEDSIG, DESC
  local items="${ITEMS:-1}" i
  {
    echo '<?xml version="1.0" encoding="utf-8"?>'
    echo '<rss xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle" version="2.0"><channel>'
    echo "<title>MinimAltTab</title>"
    echo "<sparkle:bundleIdentifier>${BID-io.github.helgeu.minimalttab}</sparkle:bundleIdentifier>"
    for ((i = 0; i < items; i++)); do
      echo "<item><title>1.2.3</title><sparkle:version>${V-77}</sparkle:version>"
      echo "<sparkle:shortVersionString>${SV-1.2.3}</sparkle:shortVersionString>"
      echo "<description sparkle:format=\"markdown\"><![CDATA[${DESC-- A fix}]]></description>"
      echo "<enclosure url=\"${URL-https://github.com/helgeu/minimalttab/releases/download/v1.2.3/MinimAltTab-1.2.3.dmg}\" length=\"${LEN-4}\" type=\"application/octet-stream\" ${SIG-sparkle:edSignature=\"ZmFrZXNpZw==\"}/></item>"
    done
    printf '</channel></rss>'
    if [ "${FEEDSIG-yes}" = yes ]; then printf '<!-- sparkle-signatures:\nedSignature: ZmFrZWZlZWRzaWc=\nlength: 100\n-->\n'; fi
  } >"$1"
}
make_appcast "$TMP/good.xml"

BIN="$TMP/bin"
mkdir -p "$BIN"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"; chmod +x "$BIN/$1"; }
# shellcheck disable=SC2016
LOG='printf "%s\n" "$(basename "$0") $*" >>"$STUB_LOG"'
stub git "$LOG
case \"\$*\" in
  *merge-base*) [ -z \"\${STUB_NOT_ON_MAIN:-}\" ] ;;
  *ls-remote*) if [ -n \"\${STUB_TAG_EXISTS:-}\" ]; then exit 0; elif [ -n \"\${STUB_TAG_ERROR:-}\" ]; then echo 'fatal: unable to access origin' >&2; exit 128; else exit 2; fi ;;
  *' show '*) [ -z \"\${STUB_COMMITTED_NOTES:-}\" ] || printf '%s\\n' \"\$STUB_COMMITTED_NOTES\" ;;
esac"
stub gh "$LOG
case \"\$1 \$2\" in
  'run view') if [ -n \"\${STUB_RUN_JSON:-}\" ]; then echo \"\$STUB_RUN_JSON\"; else echo '$ok_json'; fi ;;
  'run download')
    while [ \$# -gt 0 ]; do if [ \"\$1\" = -D ]; then d=\$2; fi; shift; done
    mkdir -p \"\$d/MinimAltTab-1.2.3\"
    n=\"\${STUB_DMG_NAME:-MinimAltTab-1.2.3.dmg}\"
    echo dmg >\"\$d/MinimAltTab-1.2.3/\$n\"
    (cd \"\$d/MinimAltTab-1.2.3\" && shasum -a 256 \"\$n\" >\"\$n.sha256\")
    cp \"\${STUB_APPCAST:-$TMP/good.xml}\" \"\$d/MinimAltTab-1.2.3/appcast.xml\"
    if [ -n \"\${STUB_NO_APPCAST:-}\" ]; then rm \"\$d/MinimAltTab-1.2.3/appcast.xml\"; fi
    if [ -n \"\${STUB_BAD_SUM:-}\" ]; then echo 'bad' >\"\$d/MinimAltTab-1.2.3/MinimAltTab-1.2.3.dmg\"; fi ;;
  'release view')
    if [ -n \"\${STUB_RELEASE_EXISTS:-}\" ]; then exit 0; fi
    if [ -n \"\${STUB_RELEASE_ERROR:-}\" ]; then echo 'error connecting to api.github.com' >&2; exit 1; fi
    echo 'release not found' >&2; exit 1 ;;
esac"

stub hdiutil "$LOG
case \"\$1\" in attach) while [ \$# -gt 0 ]; do if [ \"\$1\" = -mountpoint ]; then mkdir -p \"\$2\"; fi; shift; done ;; esac"
# shellcheck disable=SC2016
stub plutil 'echo "${STUB_BUILD:-77}"'

run_publish() {
  : >"$TMP/calls"
  RC=0
  OUTTXT="$(env PATH="$BIN:$PATH" STUB_LOG="$TMP/calls" TMPDIR="$TMP" "$@" 2>&1)" || RC=$?
  CALLS="$(cat "$TMP/calls")"
}

run_publish "$SCRIPT"; eq "$RC" 2 "no arguments exit"
run_publish "$SCRIPT" --run abc; eq "$RC" 2 "bad run id exit"
run_publish "$SCRIPT" --bogus; eq "$RC" 2 "unknown flag exit"

run_publish "$SCRIPT" --run 42 --dry-run
eq "$RC" 0 "dry run exit"
contains "$OUTTXT" "gh release create v1.2.3 " "dry run prints the release command"
contains "$OUTTXT" "--target $SHA" "release targets the built commit"
contains "$OUTTXT" ".dmg.sha256" "release includes the checksum"
lacks "$CALLS" "gh release create" "dry run creates nothing"

run_publish "$SCRIPT" --run 42
eq "$RC" 0 "real run exit"
contains "$CALLS" "gh release create v1.2.3 " "real run creates the release"
contains "$CALLS" "--target $SHA" "real run targets the built commit"
lacks "$CALLS" "git push" "no manual tag push"

run_publish env STUB_NOT_ON_MAIN=1 "$SCRIPT" --run 42
eq "$RC" 1 "commit not on main exit"; contains "$OUTTXT" "not on origin/main" "not on main message"
lacks "$CALLS" "release create" "no release when not on main"
run_publish env STUB_BAD_SUM=1 "$SCRIPT" --run 42
eq "$RC" 1 "bad checksum exit"; lacks "$CALLS" "release create" "no release on bad checksum"
run_publish env STUB_RELEASE_EXISTS=1 "$SCRIPT" --run 42
eq "$RC" 1 "existing release exit"; contains "$OUTTXT" "already exists" "existing release message"
lacks "$CALLS" "release create" "no second release"
run_publish env STUB_TAG_EXISTS=1 "$SCRIPT" --run 42
eq "$RC" 1 "existing tag exit"; lacks "$CALLS" "release create" "no release over an existing tag"

# A failed lookup is an error, not "absent" (mtt-ac2.3 NIT 1)
run_publish env STUB_RELEASE_ERROR=1 "$SCRIPT" --run 42
eq "$RC" 1 "release lookup error exit"; contains "$OUTTXT" "cannot look up release v1.2.3" "release lookup error message"
contains "$OUTTXT" "error connecting to api.github.com" "release lookup error shows the cause"
lacks "$CALLS" "release create" "no release after a failed release lookup"
run_publish env STUB_TAG_ERROR=1 "$SCRIPT" --run 42
eq "$RC" 1 "tag lookup error exit"; contains "$OUTTXT" "cannot look up tag v1.2.3 on origin" "tag lookup error message"
lacks "$CALLS" "release create" "no release after a failed tag lookup"
run_publish env STUB_RELEASE_ERROR=1 "$SCRIPT" --run 42 --dry-run
eq "$RC" 1 "release lookup error exit in a dry run"

# Refusals through the full script (mtt-ac2.3 NIT 3): the function tests above are not enough
# when the script stops calling the function, so each refusal also runs the whole script.
full_refusal() { # $1 = label, $2 = message part; env for the stubs comes from the caller via env
  eq "$RC" 1 "$1 exit (full script)"; contains "$OUTTXT" "$2" "$1 message (full script)"
  lacks "$CALLS" "release create" "no release for $1 (full script)"
}
run_publish env STUB_RUN_JSON="${ok_json/\"workflowName\":\"Release\"/\"workflowName\":\"CI\"}" "$SCRIPT" --run 42
full_refusal "other workflow" "not 'Release'"
run_publish env STUB_RUN_JSON="${ok_json/\"headBranch\":\"main\"/\"headBranch\":\"x\"}" "$SCRIPT" --run 42
full_refusal "other branch" "not main"
run_publish env STUB_RUN_JSON="${ok_json/\"conclusion\":\"success\"/\"conclusion\":\"failure\"}" "$SCRIPT" --run 42
full_refusal "failed run" "not completed/success"
run_publish env STUB_RUN_JSON="${ok_json/\"headSha\":\"$SHA\"/\"headSha\":\"abc\"}" "$SCRIPT" --run 42
full_refusal "no commit sha" "no commit sha"
run_publish env STUB_DMG_NAME=MinimAltTab-1.2.3-unnotarized.dmg "$SCRIPT" --run 42
full_refusal "unnotarized dmg name" "unexpected dmg name"
run_publish env STUB_NOT_ON_MAIN=1 "$SCRIPT" --run 42 --dry-run
full_refusal "commit not on main (dry run)" "not on origin/main"
run_publish env STUB_BUILD=99 "$SCRIPT" --run 42
full_refusal "build number differs from the appcast" "sparkle:version is '77', the app build is '99'"
run_publish env STUB_RELEASE_EXISTS=1 "$SCRIPT" --run 42 --dry-run
full_refusal "existing release (dry run)" "already exists"
run_publish env STUB_TAG_EXISTS=1 "$SCRIPT" --run 42
full_refusal "existing tag" "already exists on origin"

# Appcast checks
run_publish "$SCRIPT" --run 42
contains "$CALLS" "appcast.xml --target $SHA" "real run uploads appcast.xml"
run_publish env STUB_NO_APPCAST=1 "$SCRIPT" --run 42
eq "$RC" 1 "missing appcast exit"; contains "$OUTTXT" "no appcast.xml" "missing appcast message"
lacks "$CALLS" "release create" "no release without appcast"
refused() { # $1 = label, $2 = message part; env for make_appcast is set by the caller
  make_appcast "$TMP/bad.xml"
  run_publish env STUB_APPCAST="$TMP/bad.xml" "$SCRIPT" --run 42
  eq "$RC" 1 "$1 exit"; contains "$OUTTXT" "$2" "$1 message"
  lacks "$CALLS" "release create" "no release for $1"
}
ITEMS=2 refused "two items" "exactly one item"
ITEMS=0 refused "no item" "exactly one item"
V=76 refused "old build number" "sparkle:version is '76'"
SV=9.9.9 refused "wrong short version" "shortVersionString is '9.9.9'"
URL=https://example.com/a.dmg refused "wrong url" "enclosure url is"
LEN=5 refused "wrong length" "enclosure length is '5'"
SIG='' refused "no dmg signature" "no sparkle:edSignature"
BID=com.other refused "wrong bundle id" "bundleIdentifier is 'com.other'"
DESC='' refused "no notes" "no embedded release notes"
FEEDSIG=no refused "no feed signature" "no feed signature"
echo '<rss' >"$TMP/broken.xml"
run_publish env STUB_APPCAST="$TMP/broken.xml" "$SCRIPT" --run 42
eq "$RC" 1 "broken xml exit"; contains "$OUTTXT" "not valid XML" "broken xml message"

# --notes-file
printf 'notes\n' >"$TMP/notes.md"
run_publish "$SCRIPT" --run 42 --notes-file "$TMP/notes.md" --dry-run
eq "$RC" 0 "notes dry run exit"
contains "$OUTTXT" "--notes-file $TMP/notes.md" "notes file goes to gh"
lacks "$OUTTXT" "--generate-notes" "no generated notes with a notes file"
run_publish "$SCRIPT" --run 42 --dry-run
contains "$OUTTXT" "--generate-notes" "default stays generated notes"
run_publish "$SCRIPT" --run 42 --notes-file "$TMP/none.md" --dry-run
eq "$RC" 1 "missing notes file exit"

# Committed notes file (docs/release-notes/X.Y.Z.md at the built commit) is the default notes source
run_publish env STUB_COMMITTED_NOTES="A friendly sentence." "$SCRIPT" --run 42 --dry-run
eq "$RC" 0 "committed notes dry run exit"
contains "$OUTTXT" "--notes-file " "committed notes go to gh"
lacks "$OUTTXT" "--generate-notes" "no generated notes with committed notes"
contains "$CALLS" "show $SHA:docs/release-notes/1.2.3.md" "notes are read at the built commit"
printf 'A friendly sentence.\n' >"$TMP/same.md"
run_publish env STUB_COMMITTED_NOTES="A friendly sentence." "$SCRIPT" --run 42 --notes-file "$TMP/same.md" --dry-run
eq "$RC" 0 "same notes file exit"
contains "$OUTTXT" "--notes-file $TMP/same.md" "same notes file accepted"
run_publish env STUB_COMMITTED_NOTES="A friendly sentence." "$SCRIPT" --run 42 --notes-file "$TMP/notes.md" --dry-run
eq "$RC" 1 "differing notes file exit"; contains "$OUTTXT" "differs from docs/release-notes/1.2.3.md" "differing notes file message"
lacks "$CALLS" "release create" "no release with differing notes"
# No committed file: a --notes-file warns (the feed has commit subjects), the run goes on
run_publish "$SCRIPT" --run 42 --notes-file "$TMP/notes.md" --dry-run
eq "$RC" 0 "notes file without committed file exit"
contains "$OUTTXT" "warning: docs/release-notes/1.2.3.md is not committed at $SHA" "warning without committed file"
contains "$OUTTXT" "--notes-file $TMP/notes.md" "notes file still used"
run_publish "$SCRIPT" --run 42 --dry-run
lacks "$OUTTXT" "warning:" "no warning without a notes file"
run_publish env STUB_COMMITTED_NOTES="A friendly sentence." "$SCRIPT" --run 42 --dry-run
lacks "$OUTTXT" "warning:" "no warning with a committed file"
# Blank committed file counts as no file
run_publish env STUB_COMMITTED_NOTES="  " "$SCRIPT" --run 42 --dry-run
eq "$RC" 0 "blank committed file exit"
contains "$OUTTXT" "--generate-notes" "blank committed file gives generated notes"
run_publish env STUB_COMMITTED_NOTES="  " "$SCRIPT" --run 42 --notes-file "$TMP/notes.md" --dry-run
eq "$RC" 0 "blank committed file with notes file exit"
contains "$OUTTXT" "warning:" "blank committed file warns with a notes file"

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "publish tests ok"
