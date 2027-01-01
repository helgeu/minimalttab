#!/usr/bin/env bash
# Open or edit a PR only with a PR body that has an Acceptance section.
# Usage: pr.sh create [gh pr create args]   (--body-file or --body is required)
#        pr.sh edit <pr> [gh pr edit args]  (a body flag is checked; other edits pass)
#        pr.sh check <body-file|->          (check a body, change nothing)
# The body needs a line "## Acceptance" (outside code fences) and, before the
# next "#" or "##" heading, at least one item "- [x]" or "- [ ]" (also "*" and "+").
# The guard plugin refuses a direct `gh pr create` and a direct `gh pr edit` with a
# body flag, so this script is the way in. merge.sh still refuses an unchecked item.
set -euo pipefail

die() { echo "pr: $*" >&2; exit 1; }

TMP_BODY=""
trap '[ -z "$TMP_BODY" ] || rm -f "$TMP_BODY"' EXIT

# Exit 0 when the body in file $1 has the section and an item in it. This is an accident
# stopper for agents, not a parser of Markdown: it strips CR, skips HTML comments and code
# fences, and ignores items indented 4 spaces or more (indented code).
acceptance_ok() {
  awk '
    { sub(/\r$/, "") }
    incomment {
      if (index($0, "-->") == 0) next
      $0 = substr($0, index($0, "-->") + 3)
      incomment = 0
    }
    { while ((a = index($0, "<!--")) > 0) {
        rest = substr($0, a + 4)
        b = index(rest, "-->")
        if (b == 0) { $0 = substr($0, 1, a - 1); incomment = 1; break }
        $0 = substr($0, 1, a - 1) substr(rest, b + 3)
      } }
    /^[ \t]*```/ || /^[ \t]*~~~/ {
      m = ($0 ~ /^[ \t]*```/) ? "b" : "t"
      if (fence == "") fence = m; else if (fence == m) fence = ""
      next
    }
    fence != "" { next }
    /^## +Acceptance[ \t]*$/ { insec = 1; found = 1; next }
    /^##?[ \t]/ { insec = 0 }
    insec && /^ ? ? ?[-*+][ \t]+\[[ xX]\]/ { items++ }
    END { exit !(found && items > 0) }
  ' "$1"
}

check_file() {
  acceptance_ok "$1" || die "the PR body needs a \"## Acceptance\" section with at least one \"- [x]\" or \"- [ ]\" item. Write the body to a file and pass it with --body-file."
}

gh_with_body() {
  local sub="$1" body_seen=0 i a next
  shift
  local -a args=("$@")
  for ((i = 0; i < ${#args[@]}; i++)); do
    a="${args[$i]}"
    case "$a" in
      --fill | --fill-first | --fill-verbose | --web | -w | --editor | -e | --template | -T | --template=*)
        [ "$sub" = create ] && die "$a gives no body that this script can check. Use --body-file."
        ;;
      --body-file | -F | --body | -b)
        [ "$body_seen" = 0 ] || die "give the body once"
        body_seen=1
        next=$((i + 1))
        [ "$next" -lt "${#args[@]}" ] || die "$a needs a value"
        if [[ "$a" == --body-file || "$a" == -F ]]; then
          if [ "${args[$next]}" = "-" ]; then
            TMP_BODY="$(mktemp)"
            cat >"$TMP_BODY"
            args[next]="$TMP_BODY"
          fi
          [ -f "${args[$next]}" ] || die "body file not found: ${args[$next]}"
          check_file "${args[$next]}"
        else
          TMP_BODY="$(mktemp)"
          printf '%s\n' "${args[$next]}" >"$TMP_BODY"
          check_file "$TMP_BODY"
        fi
        i=$next
        ;;
      --body-file=* | -F=* | --body=* | -b=*)
        [ "$body_seen" = 0 ] || die "give the body once"
        body_seen=1
        if [[ "$a" == --body-file=* || "$a" == -F=* ]]; then
          [ -f "${a#*=}" ] || die "body file not found: ${a#*=}"
          check_file "${a#*=}"
        else
          TMP_BODY="$(mktemp)"
          printf '%s\n' "${a#*=}" >"$TMP_BODY"
          check_file "$TMP_BODY"
        fi
        ;;
      -b?* | -F?*)
        # attached value: -bTEXT, -Ffile (pflag also takes -b=TEXT, handled above)
        [ "$body_seen" = 0 ] || die "give the body once"
        body_seen=1
        if [ "${a:1:1}" = F ]; then
          [ -f "${a:2}" ] || die "body file not found: ${a:2}"
          check_file "${a:2}"
        else
          TMP_BODY="$(mktemp)"
          printf '%s\n' "${a:2}" >"$TMP_BODY"
          check_file "$TMP_BODY"
        fi
        ;;
      -[A-Za-z][A-Za-z]*)
        # a cluster of short flags: the script cannot tell a value from a flag letter after a non-value flag
        case "${a:1:1}" in
          R | t | B | a | l | m | p | r) ;;
          *) case "${a:2}" in *[bF]*) die "cannot check the body flag in the flag cluster $a; write it as --body-file <file>" ;; esac ;;
        esac
        ;;
    esac
  done
  if [ "$sub" = create ] && [ "$body_seen" = 0 ]; then
    die "gh pr create needs --body-file <file> (or --body). The body needs a \"## Acceptance\" section."
  fi
  gh pr "$sub" "${args[@]}"
}

main() {
  local cmd="${1:-}"
  [ "$#" -gt 0 ] && shift
  case "$cmd" in
    create) gh_with_body create "$@" ;;
    edit)
      [ "$#" -gt 0 ] || die "usage: pr.sh edit <pr> [gh pr edit args]"
      gh_with_body edit "$@"
      ;;
    check)
      [ "$#" -eq 1 ] || die "usage: pr.sh check <body-file|->"
      if [ "$1" = "-" ]; then
        TMP_BODY="$(mktemp)"
        cat >"$TMP_BODY"
        check_file "$TMP_BODY"
      else
        [ -f "$1" ] || die "file not found: $1"
        check_file "$1"
      fi
      echo "pr: body has an Acceptance section with items"
      ;;
    *) die "usage: pr.sh create|edit|check ..." ;;
  esac
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
