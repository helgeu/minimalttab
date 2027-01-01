#!/usr/bin/env bash
# Shared by redact.sh and scan-log.sh. Source it; it runs nothing.
# It reads the code-signing identities of a keychain and lists every form in which
# an identity can reach a log or a screen. It prints no value by itself.
# shellcheck shell=bash

IDENT_NAMES=()
IDENT_HASHES=()
IDENT_TEAMS=()

# Load the valid code-signing identities. $1 = optional keychain file. The team IDs
# come from the identity names ("... (TEAMID)") and from APPLE_TEAM_ID.
identity_load() {
  local kc="${1:-}" out="" line team
  IDENT_NAMES=()
  IDENT_HASHES=()
  IDENT_TEAMS=()
  if command -v security >/dev/null 2>&1; then
    if [ -n "$kc" ]; then
      out="$(security find-identity -v -p codesigning "$kc" 2>/dev/null)" || out=""
    else
      out="$(security find-identity -v -p codesigning 2>/dev/null)" || out=""
    fi
  fi
  while IFS= read -r line; do
    if [[ "$line" =~ ^[[:space:]]*[0-9]+\)[[:space:]]+([0-9A-Fa-f]{40})[[:space:]]+\"([^\"]*)\" ]]; then
      IDENT_HASHES+=("${BASH_REMATCH[1]}")
      IDENT_NAMES+=("${BASH_REMATCH[2]}")
      if [[ "${BASH_REMATCH[2]}" =~ \(([A-Z0-9]{10})\)$ ]]; then
        identity_add_team "${BASH_REMATCH[1]}"
      fi
    fi
  done <<<"$out"
  team="${APPLE_TEAM_ID:-}"
  if [ -n "$team" ]; then identity_add_team "$team"; fi
  return 0
}

identity_add_team() {
  local t
  for t in ${IDENT_TEAMS[@]+"${IDENT_TEAMS[@]}"}; do
    [ "$t" != "$1" ] || return 0
  done
  IDENT_TEAMS+=("$1")
}

# Number of identities plus team IDs that the load found.
identity_count() { echo $((${#IDENT_NAMES[@]} + ${#IDENT_TEAMS[@]})); }

escape_spaces() { local s="$1"; printf '%s' "${s// /\\ }"; }
escape_all() {
  local s="$1"
  s="${s// /\\ }"
  s="${s//(/\\(}"
  s="${s//)/\\)}"
  printf '%s' "$s"
}

# Print one line per form: class<TAB>label<TAB>needle. Classes: identity, name,
# part, team, hash. The order puts the long forms before the short ones, so a
# replacement of the long form runs first. The lines hold values: callers must
# keep them in a private file or a variable and print only the label.
identity_forms() {
  local i n h plain="" rest part k=0 t
  for ((i = 0; i < ${#IDENT_NAMES[@]}; i++)); do
    n="${IDENT_NAMES[$i]}"
    h="${IDENT_HASHES[$i]}"
    k=$((i + 1))
    printf 'identity\tidentity %s, shell-escaped with parentheses\t%s\n' "$k" "$(escape_all "$n")"
    printf 'identity\tidentity %s, shell-escaped\t%s\n' "$k" "$(escape_spaces "$n")"
    printf 'identity\tidentity %s, quoted\t"%s"\n' "$k" "$n"
    printf 'identity\tidentity %s, plain\t%s\n' "$k" "$n"
    plain="${n% (*}"
    if [ "$plain" != "$n" ]; then
      printf 'name\tname %s without team ID, shell-escaped\t%s\n' "$k" "$(escape_spaces "$plain")"
      printf 'name\tname %s without team ID, plain\t%s\n' "$k" "$plain"
    fi
    rest="${plain#*: }"
    if [ "$rest" != "$plain" ]; then
      printf 'name\tname %s after the certificate type, shell-escaped\t%s\n' "$k" "$(escape_spaces "$rest")"
      printf 'name\tname %s after the certificate type, plain\t%s\n' "$k" "$rest"
      local p=0 parts=()
      IFS=' ' read -ra parts <<<"$rest"
      for part in "${parts[@]}"; do
        p=$((p + 1))
        [ "${#part}" -ge 3 ] || continue
        printf 'part\tname %s part %s\t%s\n' "$k" "$p" "$part"
      done
    fi
    printf 'hash\tcertificate hash %s, as listed\t%s\n' "$k" "$h"
    printf 'hash\tcertificate hash %s, lower case\t%s\n' "$k" "$(printf '%s' "$h" | tr 'A-F' 'a-f')"
    printf 'hash\tcertificate hash %s, upper case\t%s\n' "$k" "$(printf '%s' "$h" | tr 'a-f' 'A-F')"
  done
  k=0
  for t in ${IDENT_TEAMS[@]+"${IDENT_TEAMS[@]}"}; do
    k=$((k + 1))
    printf 'team\tteam ID %s\t%s\n' "$k" "$t"
  done
}

# Print one line per value that release.yml registers with ::add-mask:: (it calls
# scripts/mask-identity.sh, which calls this). GitHub masks an exact, case-sensitive
# string. scan-log.sh --skip-masked removes the same values from a copy of the log.
# The lines hold values: keep them in a private file or pass them to ::add-mask::.
identity_mask_values() {
  local i n rest esc_rest
  for ((i = 0; i < ${#IDENT_NAMES[@]}; i++)); do
    n="${IDENT_NAMES[$i]}"
    rest="${n#*: }"
    esc_rest="$(escape_spaces "$rest")"
    printf '%s\n' "$n" "\"$n\"" "$rest" "${rest% (*}" \
      "$(escape_spaces "$n")" "$(escape_all "$n")" "$esc_rest" "${esc_rest%\\ (*}" \
      "${IDENT_HASHES[$i]}"
  done
  if [ -n "${APPLE_TEAM_ID:-}" ]; then printf '%s\n' "$APPLE_TEAM_ID"; fi
  return 0
}
