#!/usr/bin/env bash
# Build and start MinimAltTab. Takes the run lock. Stops only the instance that
# this worktree started before. Refuses to start next to a foreign instance.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
require_checkout_root || exit 6

trap release_run_lock EXIT
acquire_run_lock
"$ROOT/scripts/build.sh"
start_instance
