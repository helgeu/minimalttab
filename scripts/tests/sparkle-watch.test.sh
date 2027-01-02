#!/usr/bin/env bash
# Tests for sparkle-watch.sh. Run: scripts/tests/sparkle-watch.test.sh
#
# The main-flow tests use a stub gh, so they cannot prove that the real gh accepts a flag form.
# Measured with gh 2.108.0 (2027-01-01) on the public repo ryomenhaider/daily-data, which has
# issues by the Actions bot (JSON `author.login` is "app/github-actions"):
#   gh issue list --author "github-actions[bot]"        -> finds the bot's issues
#   gh issue list --search 'author:app/github-actions'  -> finds them too
#   gh issue list --author app/github-actions           -> [] (no error)
#   gh issue list --author github-actions               -> [] (no error)
# The script uses the first form. The last section below repeats the measurement against
# the real gh; it runs only when SPARKLE_WATCH_LIVE=1 (needs network and `gh auth login`).
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."
source scripts/tests/lib-test.sh

failed=0
ok() { echo "ok   $1"; }
bad() {
  echo "FAIL $1"
  failed=1
}

# has <name> <file> <text>: pass when the file has the text. lacks: pass when it does not.
has() { if grep -qF -- "$3" "$2"; then ok "$1"; else bad "$1 (missing: $3)"; fi; }
lacks() { if grep -qF -- "$3" "$2"; then bad "$1 (found: $3)"; else ok "$1"; fi; }
# says <name> <text> <glob>: pass when the text matches the glob.
# shellcheck disable=SC2053
says() { if [[ "$2" == $3 ]]; then ok "$1"; else bad "$1 (got: $2)"; fi; }

# shellcheck source=scripts/sparkle-watch.sh
source scripts/sparkle-watch.sh

# ---- pure compare ----------------------------------------------------------
# state <name> <want> <pinned> <latest>
state() {
  local got
  got="$(sparkle_version_state "$3" "$4")"
  if [ "$got" = "$2" ]; then ok "$1"; else bad "$1 (want $2, got $got)"; fi
}
state "same" same 2.11.2 2.11.2
state "newer patch" newer 2.11.2 2.11.3
state "newer minor" newer 2.11.2 2.12.0
state "newer major" newer 2.11.2 3.0.0
state "older" older 2.11.2 2.11.1
state "older minor" older 2.11.2 2.10.9
state "numeric, not text: 2.10.0 is newer than 2.9.0" newer 2.9.0 2.10.0
state "numeric: 2.9.0 is older than 2.10.0" older 2.10.0 2.9.0
state "different length, same value" same 2.11 2.11.0
state "different length, newer" newer 2.11 2.11.0.1
state "leading zeros" same 2.011.2 2.11.2
state "leading v on latest" newer 2.11.2 v2.12.0
state "leading v on both" same v2.11.2 v2.11.2
state "huge segment does not overflow" newer 2.11.2 2.99999999999999999999999.0
state "pre-release tag is ignored" prerelease 2.11.2 2.12.0-beta.1
state "pre-release with v is ignored" prerelease 2.11.2 v2.12.0-rc1
state "unparsable latest (text)" invalid 2.11.2 latest
state "unparsable latest (empty)" invalid 2.11.2 ""
state "unparsable latest (double dot)" invalid 2.11.2 2..1
state "unparsable latest (trailing dot)" invalid 2.11.2 2.12.
state "unparsable latest (injection)" invalid 2.11.2 '2.12.0"; rm -rf /'
state "unparsable latest (newline)" invalid 2.11.2 $'2.12.0\nfoo'
state "32 characters is the longest version" newer 2.11.2 "1$(printf '0%.0s' {1..29}).1"
state "33 characters is refused" invalid 2.11.2 "1$(printf '0%.0s' {1..30}).1"
state "long pinned is refused" invalid "1$(printf '0%.0s' {1..30}).1" 2.12.0
state "unparsable pinned" invalid abc 2.12.0
state "empty pinned" invalid "" 2.12.0

# ---- pinned_version --------------------------------------------------------
scratch="$(mktemp -d "${TMPDIR:-/tmp}/sparkle-watch-test.XXXXXX")"
trap 'rm -rf "$scratch"' EXIT
cat >"$scratch/project.yml" <<'EOF'
packages:
  Other:
    url: https://example.com/other
    revision: ddd # version 9.9.9
  Sparkle:
    url: https://github.com/sparkle-project/Sparkle
    revision: 436ee087635f9632a2337e3f8ad0d91a6daeff65 # version 2.11.2
targets:
  app:
    revision: eee # version 7.7.7
EOF
cat >"$scratch/comments.yml" <<'EOF'
packages:
  # revision: ccc # version 1.0.0
  Sparkle:
    url: https://github.com/sparkle-project/Sparkle
  # revision: aaa # version 3.0.0
    #   revision: bbb # version 4.0.0
    revision: 436ee087635f9632a2337e3f8ad0d91a6daeff65 # version 2.11.2
EOF
got="$(pinned_version "$scratch/comments.yml")"
if [ "$got" = "2.11.2" ]; then ok "pinned_version skips comment lines"; else bad "pinned_version with comments (got $got)"; fi
got="$(pinned_version "$scratch/project.yml")"
if [ "$got" = "2.11.2" ]; then ok "pinned_version reads the Sparkle block"; else bad "pinned_version (got $got)"; fi
got="$(pinned_version project.yml)"
if [[ "$got" =~ $VERSION_RE ]]; then ok "pinned_version reads the real project.yml ($got)"; else bad "real project.yml (got '$got')"; fi

rev="$(awk '/^  Sparkle:/ {f=1; next} f && /^  [^ ]/ {f=0} f && /^    revision:/ {print $2}' project.yml)"
if [[ "$rev" =~ ^[0-9a-f]{40}$ ]]; then ok "real project.yml pins Sparkle by a 40-hex revision"; else bad "Sparkle revision (got '$rev')"; fi
if awk '/^  Sparkle:/ {f=1; next} f && /^  [^ ]/ {f=0} f && /^    (exactVersion|version|branch|from|minVersion):/ {found=1} END {exit !found}' project.yml; then bad "Sparkle also has a floating requirement"; else ok "Sparkle has no other requirement key"; fi

# ---- main flow with a stub gh ----------------------------------------------
mkdir -p "$scratch/bin"
cat >"$scratch/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Stub gh. STUB_RELEASE and STUB_ISSUES are JSON files; calls go to STUB_LOG.
echo "gh $*" >>"$STUB_LOG"
case "$1 $2" in
  "api repos/sparkle-project/Sparkle/releases/latest") cat "$STUB_RELEASE" ;;
  "issue list") cat "$STUB_ISSUES" ;;
  "issue create") cp "$(printf '%s\n' "$@" | sed -n '/^--body-file$/{n;p;}')" "$STUB_BODY" ;;
  "issue edit") cp "$(printf '%s\n' "$@" | sed -n '/^--body-file$/{n;p;}')" "$STUB_BODY" ;;
  *) echo "unexpected gh call: $*" >&2; exit 9 ;;
esac
EOF
chmod +x "$scratch/bin/gh"

export STUB_LOG="$scratch/log" STUB_RELEASE="$scratch/release.json" STUB_ISSUES="$scratch/issues.json" STUB_BODY="$scratch/body"
export SPARKLE_WATCH_REPO="owner/repo" TMPDIR="$scratch"
PATH="$scratch/bin:$PATH"

release() { printf '{"tag_name":"%s","html_url":"%s","body":"%s"}' "$1" "$2" "${3:-notes}" >"$STUB_RELEASE"; }
issues() { printf '%s' "$1" >"$STUB_ISSUES"; }
run() { : >"$STUB_LOG"; rm -f "$STUB_BODY"; scripts/sparkle-watch.sh --project "$scratch/project.yml" "$@" 2>&1; }
# check <name> <want-substring-in-log> [<want-absent-substring>]
check_log() {
  if grep -qF -- "$2" "$STUB_LOG"; then ok "$1"; else bad "$1 (log lacks: $2)"; cat "$STUB_LOG"; fi
  if [ -n "${3:-}" ] && grep -qF -- "$3" "$STUB_LOG"; then bad "$1 (log has: $3)"; fi
  return 0
}
URL="https://github.com/sparkle-project/Sparkle/releases/tag/2.12.0"

release 2.12.0 "$URL"
issues '[]'
out="$(run)"
check_log "newer, no issue: creates one" "issue create -R owner/repo --title Sparkle 2.12.0 available --body-file"
has "body has the release link" "$STUB_BODY" "$URL"
has "body has the pinned version" "$STUB_BODY" "pins 2.11.2"
check_log "issue search uses the bot author and open state" "--state open --author github-actions[bot]"

release v2.12.0 "$URL"
out="$(run)"
check_log "leading v in tag: title has no v" "--title Sparkle 2.12.0 available"

release 2.11.2 "$URL"
out="$(run)"
check_log "same version: no write" "gh api" "issue create"
says "same version says so" "$out" "*same*"

release 2.11.1 "$URL"
run >/dev/null
check_log "older version: no write" "gh api" "issue create"

release 2.12.0-beta.1 "$URL"
out="$(run)"
check_log "pre-release: no issue call at all" "gh api" "issue"
says "pre-release says skip" "$out" "skip*"

release latest "$URL"
if out="$(run)"; then bad "unparsable tag must fail"; else ok "unparsable tag: exit non-zero"; fi
check_log "unparsable tag: no issue call" "gh api" "issue"

release 2.12.0 "$URL"
issues '[{"number":7,"title":"Sparkle 2.12.0 available"}]'
out="$(run)"
check_log "same issue exists: no create, no edit" "issue list" "issue create"
check_log "same issue exists: no edit" "issue list" "issue edit"

issues '[{"number":7,"title":"Sparkle 2.11.5 available"},{"number":9,"title":"Sparkle 2.11.6 available"}]'
out="$(run)"
check_log "older issue exists: edits the lowest number" "issue edit 7 -R owner/repo --title Sparkle 2.12.0 available --body-file" "issue create"
says "two open issues: warning" "$out" "*more than one*"

issues '[{"number":3,"title":"Sparkle is slow"},{"number":4,"title":"Sparkle 2.12.0 available now please"}]'
out="$(run)"
check_log "other issues are not matched: creates one" "issue create" "issue edit"

# untrusted text never reaches the title or a command
# shellcheck disable=SC2016
release 2.12.0 'https://evil.example/x' '$(touch pwned) ## x'
issues '[]'
run >/dev/null
check_log "bad link: title is still built from the version" "--title Sparkle 2.12.0 available"
lacks "bad link is replaced by the releases page" "$STUB_BODY" "evil.example"
has "fallback link in body" "$STUB_BODY" "https://github.com/sparkle-project/Sparkle/releases"
lacks "release notes are not used" "$STUB_BODY" "touch pwned"
release 2.12.0 'https://github.com/sparkle-project/Sparkle/releases/tag/2.12.0) [x](https://evil.example'
run >/dev/null
lacks "link with markdown tail is refused" "$STUB_BODY" "evil.example"

dots=".."
release 2.12.0 "https://github.com/sparkle-project/Sparkle/releases/${dots}/${dots}/evil"
run >/dev/null
lacks "link with dot-dot segments is refused" "$STUB_BODY" "$dots"
has "link with dot-dot segments: fallback link" "$STUB_BODY" "Release notes: https://github.com/sparkle-project/Sparkle/releases"$'\n'

# dry run
release 2.12.0 "$URL"
issues '[]'
out="$(run --dry-run)"
check_log "dry run reads the release" "gh api" "issue create"
says "dry run prints the create" "$out" "*dry-run: would create issue in owner/repo: Sparkle 2.12.0 available*"
issues '[{"number":7,"title":"Sparkle 2.11.5 available"}]'
out="$(run --dry-run)"
check_log "dry run with old issue: no edit" "issue list" "issue edit"
says "dry run prints the update" "$out" "*dry-run: would update issue #7*"

# live check of the gh flag form (opt-in)
if [ "${SPARKLE_WATCH_LIVE:-}" = "1" ]; then
  PATH="${PATH#"$scratch/bin:"}"
  printf 'packages:
  Sparkle:
    exactVersion: 2.10.0
' >"$scratch/old.yml"
  live() { gh issue list -R ryomenhaider/daily-data --state all --limit 1 --json number --jq length "$@"; }
  if [ "$(live --author "$DEFAULT_AUTHOR")" = "1" ]; then ok "live: default author form finds bot issues"; else bad "live: default author form finds nothing"; fi
  if [ "$(live --author app/github-actions)" = "0" ]; then ok "live: control, the old form still returns nothing"; else bad "live: gh behaviour changed, re-measure"; fi
  out="$(SPARKLE_WATCH_REPO=helgeu/minimalttab scripts/sparkle-watch.sh --dry-run --project "$scratch/old.yml" 2>&1)"
  says "live: dry run against the real APIs runs the real issue search" "$out" "*dry-run: would create issue in helgeu/minimalttab: Sparkle *"
  PATH="$scratch/bin:$PATH"
else
  echo "skip live checks (set SPARKLE_WATCH_LIVE=1)"
fi

# bad usage
if scripts/sparkle-watch.sh --nope >/dev/null 2>&1; then bad "bad flag must fail"; else ok "bad flag exits non-zero"; fi

exit "$failed"
