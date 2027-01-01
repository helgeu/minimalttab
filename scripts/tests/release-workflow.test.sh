#!/usr/bin/env bash
# Structure checks for .github/workflows/release.yml: the build output is teed to a file, and
# scan-log.sh reads that file before the artifact upload (mtt-cse.4). The identity masks come from
# mask-identity.sh and the scan removes the same masked values first (--skip-masked, mtt-ale.23.12).
# It does not run the workflow.
# Run: scripts/tests/release-workflow.test.sh [release.yml]
# shellcheck disable=SC2016 # the searched text holds literal workflow expressions ($RUNNER_TEMP, ${{ }})
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILE="${1:-$HERE/../../.github/workflows/release.yml}"
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

line_of() { { grep -n -F -- "$1" "$FILE" || true; } | head -n 1 | cut -d: -f1; }

build="$(line_of 'name: Build, sign, notarize, staple')"
scan="$(line_of 'name: Scan the build log for the signing identity')"
upload="$(line_of 'name: Upload artifact')"
import="$(line_of 'name: Import signing certificate')"
mask_cmd="$(line_of 'scripts/mask-identity.sh --keychain "$keychain"')"
notary="$(line_of 'name: Store notary credentials')"
tee_line="$(line_of 'tee "$RUNNER_TEMP/release-build.log"')"
scan_cmd="$(line_of 'scripts/scan-log.sh "${args[@]}" "$log"')"

for v in build scan upload tee_line scan_cmd import mask_cmd notary; do
  [ -n "${!v}" ] || fail "release.yml lacks the expected line for $v"
done
if [ "$fails" -eq 0 ]; then
  [ "$build" -lt "$tee_line" ] && [ "$tee_line" -lt "$scan" ] || fail "the build output must be teed inside the build step, before the scan step"
  [ "$scan" -lt "$scan_cmd" ] && [ "$scan_cmd" -lt "$upload" ] || fail "scan-log.sh must run before the artifact upload"
  [ "$import" -lt "$mask_cmd" ] && [ "$mask_cmd" -lt "$notary" ] || fail "mask-identity.sh must run in the certificate import step"
  grep -q '::add-mask::.*identity' "$FILE" && fail "the identity masks must come from mask-identity.sh only (one list of values)"
  sed -n "${scan},${upload}p" "$FILE" | grep -qF 'args=(--skip-masked)' || fail "the scan step must pass --skip-masked (count only forms the masks miss)"
  grep -qF 'log="$RUNNER_TEMP/release-build.log"' "$FILE" || fail "the scan step must read the teed file"
  sed -n "${scan},${upload}p" "$FILE" | grep -q 'if: always()' || fail "the scan step must run when the build step fails"
  sed -n "${scan},${upload}p" "$FILE" | grep -qF 'APPLE_TEAM_ID: ${{ secrets.APPLE_TEAM_ID }}' || fail "the scan step needs APPLE_TEAM_ID"
  sed -n "${build},${scan}p" "$FILE" | grep -q 'pipefail' || fail "the build step must use pipefail so a failed build fails the tee pipe"
fi
[ "$fails" -eq 0 ] && echo "release workflow scan ok"
exit "$fails"
