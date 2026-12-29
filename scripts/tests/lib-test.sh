#!/usr/bin/env bash
# Shared test helper. Source it from every test that creates a git repo:
#   source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
# It hides the owner's global and system git config (and so the global hooks),
# and prints the failing step when a command fails under set -e.
export GIT_CONFIG_GLOBAL=/dev/null
export GIT_CONFIG_NOSYSTEM=1
set -E
_lib_test_file="$(basename "${BASH_SOURCE[1]:-$0}")"
trap 'echo "FAIL: $_lib_test_file line $LINENO: $BASH_COMMAND" >&2' ERR
