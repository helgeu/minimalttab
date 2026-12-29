#!/usr/bin/env bash
# Close a beads issue and record its three-line step check.
# Usage: close.sh <id> --reason <r> --went-wrong <t> --slowed <t> --change <t>
#                [--retro <path-or-url>] [--dry-run]
# Write "nothing" for an answer that has no content. The entry goes to
# docs/retros/<epic-id>.md in the current worktree. Commit that file in your
# next docs PR (see scripts/README.md). When all three answers are "nothing",
# the script writes no entry. An issue labelled `process` with a title that
# starts with "Incident:" needs --retro.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"
# shellcheck source=scripts/retro-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/retro-lib.sh"

usage() {
  echo "usage: close.sh <id> --reason <r> --went-wrong <t> --slowed <t> --change <t> [--retro <path-or-url>] [--dry-run]" >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
id="$1"
shift
reason="" wrong="" slowed="" change="" retro="" dry=0
have_wrong=0 have_slowed=0 have_change=0
while [ "$#" -gt 0 ]; do
  case "$1" in
    --reason) reason="${2:?--reason needs a value}"; shift 2 ;;
    --went-wrong) wrong="${2:?--went-wrong needs a value}"; have_wrong=1; shift 2 ;;
    --slowed) slowed="${2:?--slowed needs a value}"; have_slowed=1; shift 2 ;;
    --change) change="${2:?--change needs a value}"; have_change=1; shift 2 ;;
    --retro) retro="${2:?--retro needs a value}"; shift 2 ;;
    --dry-run) dry=1; shift ;;
    *) usage ;;
  esac
done

[ -n "$reason" ] || { echo "close: --reason is required" >&2; exit 2; }
if [ "$have_wrong$have_slowed$have_change" != "111" ]; then
  echo "close: give all of --went-wrong, --slowed and --change. Write \"nothing\" for no content." >&2
  exit 2
fi

cd "$ROOT"
json="$(bd show "$id" --json)"
if issue_requires_retro "$json" && [ -z "$retro" ]; then
  echo "close: $id is an incident issue. Write the retro first, then pass --retro <path-or-url>." >&2
  exit 1
fi

epic="$(issue_parent "$json")"
file="docs/retros/$epic.md"
if step_check_empty "$wrong" "$slowed" "$change" && [ -z "$retro" ]; then
  step "step check: nothing to record"
else
  entry="$(format_step_check "$(date +%F)" "$id" "$(issue_title "$json")" "$wrong" "$slowed" "$change" "$retro")"
  if [ "$dry" = 1 ]; then
    step "dry run: would append to $file"
    printf '%s\n' "$entry"
  else
    mkdir -p "$(dirname "$file")"
    [ -f "$file" ] || retro_file_header "$epic" >"$file"
    printf '%s\n' "$entry" >>"$file"
    step "appended step check to $file"
    echo "Commit $file in your next docs PR so it reaches main."
  fi
fi

if [ "$dry" = 1 ]; then
  step "dry run: would run bd close $id"
else
  bd close "$id" --reason "$reason"
fi
