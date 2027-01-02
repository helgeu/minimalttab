#!/usr/bin/env bash
# Usage: ci-scenario-summary.sh <name>=<outcome> ...
# Print pass/fail per scenario (and to the job summary when GITHUB_STEP_SUMMARY is set).
# Exit 1 when any outcome is not "success" (mtt-zp3.56: continue-on-error hid failures).
set -euo pipefail

[ "$#" -gt 0 ] || { echo "usage: ci-scenario-summary.sh <name>=<outcome> ..." >&2; exit 2; }
failed=0
out="${GITHUB_STEP_SUMMARY:-/dev/null}"
{
  echo "| scenario | result |"
  echo "|---|---|"
} >>"$out"
for pair in "$@"; do
  name="${pair%%=*}"
  outcome="${pair#*=}"
  if [ "$outcome" = "success" ]; then
    result=PASS
  else
    result="FAIL ($outcome)"
    failed=1
  fi
  echo "$name: $result"
  echo "| $name | $result |" >>"$out"
done
exit "$failed"
