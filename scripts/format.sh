#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"
case "${1:-}" in
  --check) xcrun swift-format lint --strict --recursive minimalttab minimalttabTests ;;
  "") xcrun swift-format format --in-place --recursive minimalttab minimalttabTests ;;
  *) echo "usage: format.sh [--check]" >&2; exit 2 ;;
esac
