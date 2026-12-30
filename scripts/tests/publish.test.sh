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

SHA=0123456789abcdef0123456789abcdef01234567
eq "$(version_from_dmg MinimAltTab-1.2.3.dmg)" "1.2.3" "version from dmg"
if version_from_dmg MinimAltTab-1.2.3-unnotarized.dmg >/dev/null; then fail "unnotarized dmg must be refused"; fi
if version_from_dmg MinimAltTab-1.2.dmg >/dev/null; then fail "short version must be refused"; fi
ok_json="{\"workflowName\":\"Release\",\"headBranch\":\"main\",\"status\":\"completed\",\"conclusion\":\"success\",\"headSha\":\"$SHA\"}"
eq "$(check_run "$ok_json")" "$SHA" "good run gives the sha"
for bad in '"workflowName":"Release"/"workflowName":"CI"' '"headBranch":"main"/"headBranch":"x"' '"conclusion":"success"/"conclusion":"failure"'; do
  if check_run "${ok_json/${bad%%/*}/${bad#*/}}" >/dev/null 2>&1; then fail "run must be refused: $bad"; fi
done

BIN="$TMP/bin"
mkdir -p "$BIN"
stub() { printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BIN/$1"; chmod +x "$BIN/$1"; }
# shellcheck disable=SC2016
LOG='printf "%s\n" "$(basename "$0") $*" >>"$STUB_LOG"'
stub git "$LOG
case \"\$*\" in
  *merge-base*) [ -z \"\${STUB_NOT_ON_MAIN:-}\" ] ;;
  *ls-remote*) [ -n \"\${STUB_TAG_EXISTS:-}\" ] ;;
esac"
stub gh "$LOG
case \"\$1 \$2\" in
  'run view') echo '$ok_json' ;;
  'run download')
    while [ \$# -gt 0 ]; do if [ \"\$1\" = -D ]; then d=\$2; fi; shift; done
    mkdir -p \"\$d/MinimAltTab-1.2.3\"
    echo dmg >\"\$d/MinimAltTab-1.2.3/MinimAltTab-1.2.3.dmg\"
    (cd \"\$d/MinimAltTab-1.2.3\" && shasum -a 256 MinimAltTab-1.2.3.dmg >MinimAltTab-1.2.3.dmg.sha256)
    if [ -n \"\${STUB_BAD_SUM:-}\" ]; then echo 'bad' >\"\$d/MinimAltTab-1.2.3/MinimAltTab-1.2.3.dmg\"; fi ;;
  'release view') [ -n \"\${STUB_RELEASE_EXISTS:-}\" ] ;;
esac"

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

if [ "$fails" -ne 0 ]; then exit 1; fi
echo "publish tests ok"
