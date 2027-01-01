#!/usr/bin/env bash
# Pure helpers for scripts/close.sh. Source this file. No side effects.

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
