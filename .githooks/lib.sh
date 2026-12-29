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

# Usage: is_bot_author <name> <email>. True for GitHub bots such as dependabot[bot].
is_bot_author() {
  case "$1" in *"[bot]") return 0 ;; esac
  case "${2%%@*}" in *"[bot]") return 0 ;; esac
  return 1
}

readonly AGENT_ROLES='implementer|reviewer|merger|retro|planner|orchestrator|owner'

# Usage: has_role_trailer <message-file>. True when a line "Agent-Role: <role>" exists.
has_role_trailer() {
  grep -Eq "^Agent-Role: (${AGENT_ROLES})\$" "$1"
}
