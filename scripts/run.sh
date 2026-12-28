#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

stop_old() {
  pkill -x MinimAltTab || true
  pkill -x minimalttab || true
}

stop_old
"$ROOT/scripts/build.sh"
open "$APP"
