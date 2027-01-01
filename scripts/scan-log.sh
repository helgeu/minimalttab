#!/usr/bin/env bash
# Count the forms of the signing identity in a log. Prints counts only, never a value.
# Usage: scan-log.sh [--keychain PATH] <log|->     (`-` reads stdin)
# Forms per identity: plain, quoted and shell-escaped name, the name without the team
# ID, each name part (3 characters or more), the team ID, the certificate SHA-1 hash
# (any letter case; a name part only in its exact case). Also the text EXPANDED_CODE_SIGN_IDENTITY_NAME,
# which only an Xcode environment dump prints. Identities come from
# `security find-identity -v -p codesigning [PATH]`; APPLE_TEAM_ID adds a team ID.
# Exit 0: no hit. 1: at least one hit. 2: bad usage, unreadable log, or no identity
# known (the scan cannot run; this fails closed).
# Use it on the release build output, and on a downloaded run log:
#   gh run view <id> --log | scripts/scan-log.sh -
set -euo pipefail
# shellcheck source=scripts/identity-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/identity-lib.sh"

keychain="" log=""
while [ $# -gt 0 ]; do
  case "$1" in
    --keychain) keychain="${2:?--keychain needs a value}"; shift 2 ;;
    -) log="-"; shift ;;
    -*) echo "usage: scan-log.sh [--keychain PATH] <log|->" >&2; exit 2 ;;
    *) [ -z "$log" ] || { echo "usage: scan-log.sh [--keychain PATH] <log|->" >&2; exit 2; }; log="$1"; shift ;;
  esac
done
[ -n "$log" ] || { echo "usage: scan-log.sh [--keychain PATH] <log|->" >&2; exit 2; }

umask 077
work="$(mktemp -d "${TMPDIR:-/tmp}/scan-log.XXXXXX")"
trap 'rm -rf "$work"' EXIT
if [ "$log" = "-" ]; then
  cat >"$work/log"
  log="$work/log"
fi
[ -r "$log" ] && [ -f "$log" ] || { echo "scan-log: cannot read the log file" >&2; exit 2; }

identity_load "$keychain"
if [ "$(identity_count)" -eq 0 ]; then
  echo "scan-log: no signing identity or team ID is known; the scan cannot run" >&2
  exit 2
fi

# count_lines <needle> <i|s>: number of lines of the log that hold the needle (i: any letter case).
count_lines() {
  local n opts=-cF
  if [ "$2" = i ]; then opts=-ciF; fi
  n="$(grep "$opts" -e "$1" "$log" || [ $? -eq 1 ])"
  echo "$n"
}

hits=0 forms=0
scan() { # <label> <needle> <i|s>
  local n
  [ -n "$2" ] || return 0
  n="$(count_lines "$2" "$3")"
  forms=$((forms + 1))
  hits=$((hits + n))
  printf '%s: %s\n' "$1" "$n"
}

# Every form matches in any letter case, except a name part (exact case: a short part would match too much text).
while IFS=$'\t' read -r class label needle; do
  mode=i
  if [ "$class" = part ]; then mode=s; fi
  scan "$label" "$needle" "$mode"
done < <(identity_forms)
scan "EXPANDED_CODE_SIGN_IDENTITY_NAME" "EXPANDED_CODE_SIGN_IDENTITY_NAME" i

echo "scan-log: $hits matching lines in $forms forms checked"
[ "$hits" -eq 0 ]
