#!/usr/bin/env bash
# Write the release notes (markdown) for a version. See scripts/README.md.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
  cat >&2 <<'EOF2'
usage: release-notes.sh --version X.Y.Z [--out DIR] [--since REF] [--help]

  --version X.Y.Z   Version in the file name MinimAltTab-X.Y.Z.md.
  --out DIR         Output folder (default: build/release).
  --since REF       Start of the range (default: the newest v* tag; none = all history).

Uses docs/release-notes/X.Y.Z.md when that file exists and is not empty (folder: RELEASE_NOTES_DIR).
Otherwise lists the feat and fix commit subjects (no merge commits) from REF to HEAD.
The appcast (appcast.sh) embeds this file, and publish.sh uses the same committed
file for the GitHub release, so the update dialog and the release page show one text.
EOF2
}

# stdin: commit subjects, one per line. Prints the markdown notes.
notes_from_subjects() {
  local line type desc feats="" fixes=""
  while IFS= read -r line; do
    if [[ "$line" =~ ^(feat|fix)(\([^\)]*\))?\!?:\ (.+)$ ]]; then
      type="${BASH_REMATCH[1]}"
      desc="${BASH_REMATCH[3]}"
      desc="$(tr '[:lower:]' '[:upper:]' <<<"${desc:0:1}")${desc:1}"
      if [ "$type" = "feat" ]; then feats+="- $desc"$'\n'; else fixes+="- $desc"$'\n'; fi
    fi
  done
  if [ -z "$feats$fixes" ]; then
    echo "No user-facing changes in this release."
    return 0
  fi
  if [ -n "$feats" ]; then printf '### New\n\n%s' "$feats"; fi
  if [ -n "$feats" ] && [ -n "$fixes" ]; then echo; fi
  if [ -n "$fixes" ]; then printf '### Fixed\n\n%s' "$fixes"; fi
}

# $1 = folder, $2 = version. Prints the path of the hand-written notes file when it has text.
custom_notes_file() {
  local f="$1/$2.md"
  if [ -f "$f" ] && grep -q '[^[:space:]]' "$f"; then echo "$f"; else return 1; fi
}

release_notes_main() {
  local version="" out="$ROOT/build/release" since="" have_since=0 repo="${RELEASE_NOTES_REPO:-$ROOT}"
  local notes_dir="${RELEASE_NOTES_DIR:-$ROOT/docs/release-notes}" custom
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || { usage; return 2; }; version="$2"; shift 2 ;;
      --out) [ $# -ge 2 ] || { usage; return 2; }; out="$2"; shift 2 ;;
      --since) [ $# -ge 2 ] || { usage; return 2; }; since="$2"; have_since=1; shift 2 ;;
      --help | -h) usage; return 0 ;;
      *) usage; return 2 ;;
    esac
  done
  if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then usage; return 2; fi
  mkdir -p "$out"
  if custom="$(custom_notes_file "$notes_dir" "$version")"; then
    if grep -qF ']]>' "$custom"; then
      echo "error: $custom holds ']]>'; it would end the CDATA block of the appcast. Reword it." >&2
      return 1
    fi
    cp -f "$custom" "$out/MinimAltTab-$version.md"
    echo "release-notes: wrote $out/MinimAltTab-$version.md (from $custom)"
    return 0
  fi
  if [ "$have_since" -eq 0 ]; then
    since="$(git -C "$repo" describe --tags --abbrev=0 --match 'v*' HEAD 2>/dev/null || true)"
  fi
  local range="HEAD"
  if [ -n "$since" ]; then range="$since..HEAD"; fi
  git -C "$repo" log --no-merges --format=%s "$range" | notes_from_subjects >"$out/MinimAltTab-$version.md"
  echo "release-notes: wrote $out/MinimAltTab-$version.md (range $range)"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then release_notes_main "$@"; fi
