#!/usr/bin/env bash
# Stop the MinimAltTab instance that this worktree started (recorded PID).
# There is no stop-by-name. A human quits a foreign instance from the menu bar.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

trap release_run_lock EXIT
acquire_run_lock
stop_own_instance
