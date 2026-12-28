#!/usr/bin/env bash
# Stop the MinimAltTab instance that this worktree started (recorded PID).
# `--force` is for humans: it stops every MinimAltTab by name. Agents never use it.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

trap release_run_lock EXIT
acquire_run_lock
if [ "${1:-}" = "--force" ]; then
  pkill -x MinimAltTab || true
  rm -f "$INSTANCE_FILE"
else
  stop_own_instance
fi
