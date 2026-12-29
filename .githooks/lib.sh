#!/usr/bin/env bash
# Shared helpers for the hooks in this directory. Source this file.

die() {
  echo "hook error: $*" >&2
  exit 1
}

require_tool() {
  command -v "$1" >/dev/null 2>&1 || die "'$1' is not installed. $2"
}

has_tool() {
  command -v "$1" >/dev/null 2>&1
}

run_bd_hook() {
  if has_tool bd; then
    bd hooks run "$@"
  fi
}

readonly AGENT_ROLES='implementer|reviewer|merger|retro|planner|orchestrator|owner'

# Usage: has_role_trailer <message-file>. True when a line "Agent-Role: <role>" exists.
has_role_trailer() {
  grep -Eq "^Agent-Role: (${AGENT_ROLES})\$" "$1"
}
