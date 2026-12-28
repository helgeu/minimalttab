#!/usr/bin/env bash
# Shared helpers. Source this file from the other scripts.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
readonly ROOT
export APP="$ROOT/build/Build/Products/Debug/minimalttab.app"

step() { echo "==> $*"; }

destination() {
  echo "platform=macOS,arch=$(uname -m)"
}

xcb() {
  if command -v xcbeautify >/dev/null 2>&1; then
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@" | xcbeautify
  else
    xcodebuild -quiet -derivedDataPath "$ROOT/build" -destination "$(destination)" "$@"
  fi
}

extra_build_args() {
  if [ "${CODE_SIGNING_ALLOWED:-}" = "NO" ]; then
    echo "CODE_SIGNING_ALLOWED=NO"
  fi
}
