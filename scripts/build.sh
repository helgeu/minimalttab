#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"
"$ROOT/scripts/gen.sh"
# shellcheck disable=SC2046
xcb -project minimalttab.xcodeproj -scheme minimalttab -configuration Debug \
  $(extra_build_args) build
