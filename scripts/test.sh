#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"
"$ROOT/scripts/gen.sh"

result="$ROOT/build/test.xcresult"
rm -rf "$result"

# xcodebuild must show test output and keep its exit code (pipefail is on).
# MTT_XCB_RAW_LOG (set by check.sh) collects the raw output for scripts/warning-gate.sh.
# shellcheck disable=SC2046
xcodebuild -derivedDataPath "$ROOT/build" -destination "$(destination)" \
  -project minimalttab.xcodeproj -scheme minimalttab -configuration Debug \
  -resultBundlePath "$result" $(extra_build_args) test 2>&1 | tee -a "${MTT_XCB_RAW_LOG:-/dev/null}"

summary="$(xcrun xcresulttool get test-results summary --path "$result" --compact)"
total="$(jq -r '(.passedTests + .failedTests + .skippedTests + .expectedFailures)' <<<"$summary")"
failed="$(jq -r '.failedTests' <<<"$summary")"
echo "tests: $total run, $failed failed"
if [[ "$failed" != "0" ]]; then
  jq -r '.testFailures[]? | "FAILED: \(.testName): \(.failureText)"' <<<"$summary" >&2
  exit 1
fi
if [[ "$total" -eq 0 ]]; then
  echo "no unit tests ran" >&2
  exit 1
fi
