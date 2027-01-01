#!/usr/bin/env bash
# Close a beads issue.
# Usage: close.sh <id> --reason <r> [--retro <path>] [--dry-run]
# Step checks per closed issue stopped (owner, 2027-01-01): the script writes
# no retro entry. An issue with label `process` and a title that starts with
# "Incident:" needs --retro <path>: a file under docs/retros/ that exists and
# contains the issue id.
# --dry-run prints what it would do and changes nothing.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/retro-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/retro-lib.sh"

usage() {
  echo "usage: close.sh <id> --reason <r> [--retro <path>] [--dry-run]" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
id="$1"
shift
reason="" retro="" dry=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --reason) reason="${2:?--reason needs a value}"; shift 2 ;;
    --retro) retro="${2:?--retro needs a value}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    --went-wrong | --slowed | --change)
      echo "close: step checks stopped (owner, 2027-01-01). Remove $1 and its value." >&2
      exit 2
      ;;
    *) usage ;;
  esac
done

[ -n "$reason" ] || { echo "close: --reason is required" >&2; exit 2; }

MAIN="$(cd "$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)/.." && pwd)"
RETROS_DIR="$MAIN/.worktrees/retros"

find_retro_file() {
  local base
  for base in "$RETROS_DIR" "$MAIN"; do
    if retro_links_id "$base/$1" "$id"; then
      return 0
    fi
  done
  return 1
}

check_incident_retro() {
  if [ -z "$retro" ]; then
    echo "close: $id is an incident issue. Write the retro first, then pass --retro docs/retros/<file>.md." >&2
    exit 1
  fi
  retro_path_ok "$retro" || { echo "close: --retro must be a path under docs/retros/ (got: $retro)." >&2; exit 1; }
  find_retro_file "$retro" || {
    echo "close: $retro does not exist in .worktrees/retros or the main checkout, or it does not contain $id." >&2
    exit 1
  }
}

cd "$ROOT"
json="$(bd show "$id" --json)"
if issue_requires_retro "$json"; then
  check_incident_retro
fi

if [ "$dry" = 1 ]; then
  step "dry run: would run bd close $id"
else
  bd close "$id" --reason "$reason"
fi
