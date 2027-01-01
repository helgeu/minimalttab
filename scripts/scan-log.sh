#!/usr/bin/env bash
# Count the forms of the signing identity in a log. Prints counts only, never a value.
# Usage: scan-log.sh [--keychain PATH] [--skip-masked] <log|->     (`-` reads stdin)
# Forms per identity: plain, quoted and shell-escaped name, the name without the team
# ID, each name part (3 characters or more), the team ID, the certificate SHA-1 hash
# (any letter case; a name part only in its exact case). Also the text EXPANDED_CODE_SIGN_IDENTITY_NAME,
# which only an Xcode environment dump prints (its count has the label "Xcode environment dump
# marker", so the output never holds the text itself). Identities come from
# `security find-identity -v -p codesigning [PATH]`; APPLE_TEAM_ID adds a team ID.
# --skip-masked: first replace, in a private copy of the log, every value that release.yml
# registers with ::add-mask:: (`identity_mask_values`; exact, case-sensitive; longest first)
# with `***`, as GitHub does in the public log. A hit is then a form the masks do not cover.
# The copy stays in a private temp folder that the script deletes on exit.
# Exit 0: no hit. 1: at least one hit. 2: bad usage, unreadable log, or no identity
# known (the scan cannot run; this fails closed).
# Use it on the release build output, and on a downloaded run log:
#   gh run view <id> --log | scripts/scan-log.sh -
set -euo pipefail
# shellcheck source=scripts/identity-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/identity-lib.sh"

usage="usage: scan-log.sh [--keychain PATH] [--skip-masked] <log|->"
keychain="" log="" skip_masked=0
while [ $# -gt 0 ]; do
  case "$1" in
    --keychain) keychain="${2:?--keychain needs a value}"; shift 2 ;;
    --skip-masked) skip_masked=1; shift ;;
    -) log="-"; shift ;;
    -*) echo "$usage" >&2; exit 2 ;;
    *) [ -z "$log" ] || { echo "$usage" >&2; exit 2; }; log="$1"; shift ;;
  esac
done
[ -n "$log" ] || { echo "$usage" >&2; exit 2; }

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

if [ "$skip_masked" -eq 1 ]; then
  identity_mask_values >"$work/masks"
  LC_ALL=C awk -v maskfile="$work/masks" -v countfile="$work/replaced" '
    BEGIN {
      while ((getline line < maskfile) > 0) if (line != "") m[++n] = line
      close(maskfile)
      for (i = 2; i <= n; i++) {
        v = m[i]; j = i - 1
        while (j >= 1 && length(m[j]) < length(v)) { m[j + 1] = m[j]; j-- }
        m[j + 1] = v
      }
      print n + 0 > countfile
    }
    {
      text = $0
      for (i = 1; i <= n; i++) {
        out = ""
        while ((p = index(text, m[i])) > 0) {
          out = out substr(text, 1, p - 1) "***"
          text = substr(text, p + length(m[i]))
          replaced++
        }
        text = out text
      }
      print text
    }
    END { print replaced + 0 > countfile }
  ' "$log" >"$work/masked"
  {
    read -r mask_values
    read -r mask_replaced
  } <"$work/replaced"
  echo "scan-log: --skip-masked replaced $mask_replaced occurrences of $mask_values mask values in a private copy"
  log="$work/masked"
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
scan "Xcode environment dump marker" "EXPANDED_CODE_SIGN_IDENTITY_NAME" i

echo "scan-log: $hits matching lines in $forms forms checked"
[ "$hits" -eq 0 ]
