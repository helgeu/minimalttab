#!/usr/bin/env bash
# Replace signing identity values in stdin with placeholders. Pipe any command that
# may print identity data into it: `codesign -dvv app 2>&1 | scripts/redact.sh`.
# Usage: redact.sh [--keychain PATH] < input > output
# Values come from `security find-identity -v -p codesigning` and APPLE_TEAM_ID.
# Placeholders: <signing identity>, <signing identity name>, <name part>,
# <team ID>, <certificate hash>. Exit 2, with nothing on stdout, when no identity
# or team ID is known: then the script cannot tell what to hide.
# See scripts/README.md and AGENTS.md "No secrets".
set -euo pipefail
# shellcheck source=scripts/identity-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/identity-lib.sh"

keychain=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keychain) keychain="${2:?--keychain needs a value}"; shift 2 ;;
    *) echo "usage: redact.sh [--keychain PATH] < input > output" >&2; exit 2 ;;
  esac
done

identity_load "$keychain"
if [ "$(identity_count)" -eq 0 ]; then
  echo "redact: no signing identity or team ID is known; cannot tell what to hide. Nothing was printed." >&2
  exit 2
fi

umask 077
work="$(mktemp -d "${TMPDIR:-/tmp}/redact.XXXXXX")"
trap 'rm -rf "$work"' EXIT
identity_forms | awk -F '\t' '
  { p = "<signing identity>"
    if ($1 == "name") p = "<signing identity name>"
    else if ($1 == "part") p = "<name part>"
    else if ($1 == "team") p = "<team ID>"
    else if ($1 == "hash") p = "<certificate hash>"
    mode = ($1 == "part") ? "s" : "i"
    print p "\t" mode "\t" $3 }' >"$work/needles"

# Mode i matches in any letter case (ASCII); a name part (mode s) matches in the exact case only,
# because a short part in any case would also change unrelated words.
awk -F '\t' -v f="$work/needles" '
  BEGIN {
    while ((getline l < f) > 0) {
      t = index(l, "\t")
      n++
      repl[n] = substr(l, 1, t - 1)
      l = substr(l, t + 1)
      t = index(l, "\t")
      ci[n] = (substr(l, 1, t - 1) == "i")
      needle[n] = substr(l, t + 1)
      key[n] = ci[n] ? tolower(needle[n]) : needle[n]
    }
  }
  {
    line = $0
    for (i = 1; i <= n; i++) {
      if (needle[i] == "") continue
      out = ""
      while ((p = index(ci[i] ? tolower(line) : line, key[i])) > 0) {
        out = out substr(line, 1, p - 1) repl[i]
        line = substr(line, p + length(needle[i]))
      }
      line = out line
    }
    print line
  }
'
