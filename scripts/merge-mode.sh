#!/usr/bin/env bash
# Switch or show the merge mode (docs/PLAN.md "Merge modes").
# Usage: merge-mode.sh fast|strict|status
# fast|strict: write .github/merge-mode and set branch protection on main.
# status: read both and report a mismatch (exit 1).
# Commit the changed .github/merge-mode through a PR.
# Env: MTT_REPO (default helgeu/minimalttab).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODE_FILE="$ROOT/.github/merge-mode"
REPO="${MTT_REPO:-helgeu/minimalttab}"
ENDPOINT="repos/$REPO/branches/main/protection/required_status_checks"

die() { echo "merge-mode: $*" >&2; exit 1; }

protection_json() {
  case "$1" in
    fast) echo '{"strict":false,"contexts":["lint","pr-title"]}' ;;
    strict) echo '{"strict":true,"contexts":["check","lint","pr-title"]}' ;;
    *) die "unknown mode '$1'" ;;
  esac
}

# Normalise the GitHub answer to the same shape as protection_json.
current_protection() {
  gh api "$ENDPOINT" | jq -c '{strict, contexts: (.contexts | sort)}'
}

file_mode() {
  local m
  m="$(cat "$MODE_FILE" 2>/dev/null || true)"
  echo "${m//[[:space:]]/}"
}

# Mode whose protection equals the given normalised JSON, or "custom".
mode_of() {
  local m
  for m in fast strict; do
    if [ "$(jq -cS . <<<"$(protection_json "$m")" | jq -c '{strict, contexts: (.contexts | sort)}')" = "$(jq -c . <<<"$1")" ]; then
      echo "$m"
      return 0
    fi
  done
  echo custom
}

set_mode() {
  local mode="$1" tmp
  protection_json "$mode" >/dev/null
  tmp="$(mktemp)"
  protection_json "$mode" >"$tmp"
  gh api -X PATCH "$ENDPOINT" --input "$tmp" >/dev/null
  rm -f "$tmp"
  mkdir -p "$(dirname "$MODE_FILE")"
  echo "$mode" >"$MODE_FILE"
  echo "merge mode set to $mode. Commit .github/merge-mode through a PR."
}

status() {
  local f p pm
  f="$(file_mode)"
  p="$(current_protection)"
  pm="$(mode_of "$p")"
  echo "file .github/merge-mode: ${f:-missing}"
  echo "branch protection:       $pm $p"
  if [ "$f" = "$pm" ]; then
    echo "OK: file and branch protection match"
  else
    echo "MISMATCH: file says '${f:-missing}', branch protection is '$pm'" >&2
    return 1
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  case "${1:-}" in
    fast | strict) set_mode "$1" ;;
    status) status ;;
    *) die "usage: merge-mode.sh fast|strict|status" ;;
  esac
fi
