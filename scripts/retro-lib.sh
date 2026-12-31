#!/usr/bin/env bash
# Pure helpers for scripts/close.sh. Source this file. No side effects.

# Usage: is_nothing <text>. True for an empty answer or "nothing", "none", "n/a", "-".
is_nothing() {
  local v
  v="$(printf '%s' "${1:-}" | tr '[:upper:]' '[:lower:]' | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//' -e 's/[.]$//')"
  case "$v" in
    "" | nothing | none | "n/a" | na | -) return 0 ;;
  esac
  return 1
}

# Usage: step_check_empty <went-wrong> <slowed> <change>. True when all three are "nothing".
step_check_empty() {
  is_nothing "$1" && is_nothing "$2" && is_nothing "$3"
}

# Usage: issue_parent <bd-show-json>. Prints the parent id, or the issue id when it has none.
issue_parent() {
  jq -r '.[0] as $i | ([$i.dependencies[]? | select(.dependency_type == "parent-child") | .id] | first) // $i.id' <<<"$1"
}

# Usage: issue_title <bd-show-json>
issue_title() {
  jq -r '.[0].title' <<<"$1"
}

# Usage: issue_requires_retro <bd-show-json>. True for a `process` issue titled "Incident: ...".
issue_requires_retro() {
  jq -e '.[0] | ((.labels // []) | index("process")) != null and (.title | startswith("Incident:"))' <<<"$1" >/dev/null
}

# Usage: retro_path_ok <path>. True for a relative path under docs/retros/ without "..".
retro_path_ok() {
  case "$1" in
    *..* | /*) return 1 ;;
    docs/retros/?*) return 0 ;;
  esac
  return 1
}

# Usage: retro_links_id <file> <id>. True when the file exists and names the issue id.
retro_links_id() {
  [ -f "$1" ] && grep -qF -- "$2" "$1"
}

# Usage: retro_file_header <epic-id>
retro_file_header() {
  printf '# Step checks: %s\n\nOne entry per closed issue. Written by %s. Format: %s.\n' "$1" "scripts/close.sh" "docs/ai/RETRO.md"
}

# Usage: format_step_check <date> <id> <title> <went-wrong> <slowed> <change> [retro]
format_step_check() {
  local date="$1" id="$2" title="$3" wrong="$4" slowed="$5" change="$6" retro="${7:-}"
  printf '\n## %s %s: %s\n' "$date" "$id" "$title"
  printf -- '- Went wrong: %s\n' "${wrong:-nothing}"
  printf -- '- Slowed us: %s\n' "${slowed:-nothing}"
  printf -- '- Change: %s\n' "${change:-nothing}"
  if [ -n "$retro" ]; then
    printf -- '- Retro: %s\n' "$retro"
  fi
}
