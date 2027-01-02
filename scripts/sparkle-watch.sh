#!/usr/bin/env bash
# Compare the Sparkle version pinned in project.yml (revision + version comment) with the latest
# Sparkle release. When the latest is newer, open or update ONE issue titled
# "Sparkle X.Y.Z available". Used by .github/workflows/sparkle-watch.yml.
#
# Usage: scripts/sparkle-watch.sh [--dry-run] [--project FILE]
#   --dry-run  read the APIs, print what the script would do, call no write API.
#
# Rules:
# - The release API text is untrusted. The issue title is built only from a version
#   string that matches ^[0-9]+(\.[0-9]+)*$ (after one leading "v" is removed).
#   No release-note text is used. The link is used only when it is a Sparkle release URL.
# - A pre-release tag (for example 2.12.0-beta.1) never opens an issue.
# - An unparsable version is an error (exit 1), so the weekly run turns red.
# - Only an open issue by the workflow bot with the title "Sparkle <version> available"
#   is updated. Env: SPARKLE_WATCH_REPO (default GITHUB_REPOSITORY, else
#   helgeu/minimalttab), SPARKLE_WATCH_AUTHOR (default github-actions[bot]).
# - The author filter form was measured with gh 2.108.0 (2027-01-01) on a public repo with
#   issues by the Actions bot: `gh issue list --author "github-actions[bot]"` finds them;
#   `--author app/github-actions` returns [] (although the JSON shows that login).
set -euo pipefail

SPARKLE_REPO="sparkle-project/Sparkle"
VERSION_RE='^[0-9]+(\.[0-9]+)*$'
MAX_VERSION_LENGTH=32
DEFAULT_AUTHOR='github-actions[bot]'
PRERELEASE_RE='^[0-9]+(\.[0-9]+)*-[0-9A-Za-z.-]+$'
URL_RE='^https://github\.com/sparkle-project/Sparkle/releases/[A-Za-z0-9._/-]+$'
FALLBACK_URL="https://github.com/$SPARKLE_REPO/releases"

strip_v() { printf '%s' "${1#v}"; }

# Compare two digit strings of any length: prints -1, 0 or 1.
cmp_number() {
  local a="$1" b="$2"
  a="${a#"${a%%[!0]*}"}"
  b="${b#"${b%%[!0]*}"}"
  if [ "${#a}" -ne "${#b}" ]; then
    [ "${#a}" -lt "${#b}" ] && echo -1 || echo 1
  elif [ "$a" = "$b" ]; then
    echo 0
  elif [[ "$a" < "$b" ]]; then
    echo -1
  else
    echo 1
  fi
}

# Usage: sparkle_version_state <pinned> <latest>
# Prints one word: newer (latest is newer than pinned), same, older, prerelease
# (latest is a pre-release tag: ignore it), or invalid (a version does not parse).
sparkle_version_state() {
  local pinned latest
  pinned="$(strip_v "$1")"
  latest="$(strip_v "$2")"
  if [ "${#pinned}" -gt "$MAX_VERSION_LENGTH" ] || [ "${#latest}" -gt "$MAX_VERSION_LENGTH" ]; then
    echo invalid
    return 0
  fi
  if ! [[ "$pinned" =~ $VERSION_RE ]]; then
    echo invalid
    return 0
  fi
  if [[ "$latest" =~ $PRERELEASE_RE ]]; then
    echo prerelease
    return 0
  fi
  if ! [[ "$latest" =~ $VERSION_RE ]]; then
    echo invalid
    return 0
  fi
  local -a p l
  IFS=. read -r -a p <<<"$pinned"
  IFS=. read -r -a l <<<"$latest"
  local n=${#p[@]} i c
  [ "${#l[@]}" -gt "$n" ] && n=${#l[@]}
  for ((i = 0; i < n; i++)); do
    c="$(cmp_number "${l[i]:-0}" "${p[i]:-0}")"
    if [ "$c" -gt 0 ]; then
      echo newer
      return 0
    elif [ "$c" -lt 0 ]; then
      echo older
      return 0
    fi
  done
  echo same
}

# Usage: pinned_version <project.yml>. Prints the version of package Sparkle:
# the comment "# version X.Y.Z" on the revision line (the revision pins the code).
pinned_version() {
  awk '
    /^[[:space:]]*#/ { next }
    /^  Sparkle:/ { f = 1; next }
    f && /^  [^ ]/ { f = 0 }
    f && /^    revision:/ && match($0, /# version [^ ]+/) { print substr($0, RSTART + 10, RLENGTH - 10); exit }
  ' "$1"
}

issue_body() {
  local latest="$1" pinned="$2" url="$3"
  cat <<EOF
Sparkle $latest is out. \`project.yml\` pins $pinned.

Release notes: $url

To update: change \`revision\` (the commit of the tag) and the \`# version\` comment of the package \`Sparkle\` in \`project.yml\`, then run \`scripts/check.sh\` and \`scripts/e2e.sh update\`.

This issue comes from \`.github/workflows/sparkle-watch.yml\` (\`scripts/sparkle-watch.sh\`). Close it after you update Sparkle.
EOF
}

main() {
  local dry_run=0 project="project.yml"
  while [ $# -gt 0 ]; do
    case "$1" in
      --dry-run) dry_run=1 ;;
      --project)
        project="${2:?--project needs a file}"
        shift
        ;;
      *)
        echo "usage: sparkle-watch.sh [--dry-run] [--project FILE]" >&2
        exit 2
        ;;
    esac
    shift
  done

  local repo="${SPARKLE_WATCH_REPO:-${GITHUB_REPOSITORY:-helgeu/minimalttab}}"
  local author="${SPARKLE_WATCH_AUTHOR:-$DEFAULT_AUTHOR}"

  local pinned release tag url latest state
  pinned="$(strip_v "$(pinned_version "$project")")"
  release="$(gh api "repos/$SPARKLE_REPO/releases/latest")"
  tag="$(jq -r '.tag_name // empty' <<<"$release")"
  url="$(jq -r '.html_url // empty' <<<"$release")"
  latest="$(strip_v "$tag")"

  state="$(sparkle_version_state "$pinned" "$tag")"
  case "$state" in
    invalid)
      echo "error: cannot parse a version (pinned: '${pinned:0:40}', latest tag: '${tag:0:40}')" >&2
      exit 1
      ;;
    prerelease)
      echo "skip: latest Sparkle tag is a pre-release; pinned $pinned"
      return 0
      ;;
    same | older)
      echo "ok: Sparkle pinned $pinned, latest $latest ($state)"
      return 0
      ;;
  esac

  if ! [[ "$url" =~ $URL_RE ]] || [[ "$url" == *..* ]]; then url="$FALLBACK_URL"; fi
  local title="Sparkle $latest available"
  local number existing
  existing="$(gh issue list -R "$repo" --state open --author "$author" --limit 200 --json number,title |
    jq -r '[.[] | select(.title | test("^Sparkle [0-9]+(\\.[0-9]+)* available$"))] | sort_by(.number) | .[] | "\(.number)\t\(.title)"')"
  number=""
  local old_title=""
  if [ -n "$existing" ]; then
    number="$(head -n 1 <<<"$existing" | cut -f1)"
    old_title="$(head -n 1 <<<"$existing" | cut -f2-)"
    if [ "$(wc -l <<<"$existing")" -gt 1 ]; then
      echo "warning: more than one open Sparkle issue; using #$number" >&2
    fi
  fi

  # Global on purpose: the EXIT trap runs after main has returned.
  body_file="$(mktemp "${TMPDIR:-/tmp}/sparkle-watch.XXXXXX")"
  trap 'rm -f "$body_file"' EXIT
  issue_body "$latest" "$pinned" "$url" >"$body_file"

  if [ -z "$number" ]; then
    if [ "$dry_run" = 1 ]; then
      echo "dry-run: would create issue in $repo: $title"
      cat "$body_file"
    else
      gh issue create -R "$repo" --title "$title" --body-file "$body_file"
    fi
  elif [ "$old_title" = "$title" ]; then
    echo "ok: issue #$number already says \"$title\""
  elif [ "$dry_run" = 1 ]; then
    echo "dry-run: would update issue #$number in $repo: \"$old_title\" -> \"$title\""
    cat "$body_file"
  else
    gh issue edit "$number" -R "$repo" --title "$title" --body-file "$body_file"
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
  main "$@"
fi
