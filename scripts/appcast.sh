#!/usr/bin/env bash
# Build the signed Sparkle appcast for one release. See scripts/README.md.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

BUNDLE_ID="io.github.helgeu.minimalttab"
REPO_URL="https://github.com/helgeu/minimalttab"
WORK=""

usage() {
  cat >&2 <<'EOF2'
usage: appcast.sh --version X.Y.Z [--dir DIR] [--help]

  --version X.Y.Z   Release version. Needs DIR/MinimAltTab-X.Y.Z.dmg and .md (release-notes.sh).
  --dir DIR         Folder with the dmg and notes; appcast.xml is written there (default: build/release).

The private EdDSA key comes from the environment variable SPARKLE_ED_PRIVATE_KEY
and goes to the Sparkle tools only on stdin. SPARKLE_BIN names the folder of
generate_appcast and sign_update (default: build/SourcePackages/artifacts/sparkle/Sparkle/bin).
EOF2
}

# $1 = appcast file. Adds <sparkle:bundleIdentifier> to the channel when it is missing.
# Returns 0 when it changed the file, 1 when the element was already there.
ensure_bundle_identifier() {
  if grep -q '<sparkle:bundleIdentifier>' "$1"; then return 1; fi
  local tmp="$1.tmp"
  awk -v id="$BUNDLE_ID" '
    { print }
    !done && /<channel>/ { print "        <sparkle:bundleIdentifier>" id "</sparkle:bundleIdentifier>"; done = 1 }
  ' "$1" >"$tmp"
  mv -f "$tmp" "$1"
}

appcast_main() {
  local version="" dir="$ROOT/build/release"
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || { usage; return 2; }; version="$2"; shift 2 ;;
      --dir) [ $# -ge 2 ] || { usage; return 2; }; dir="$2"; shift 2 ;;
      --help | -h) usage; return 0 ;;
      *) usage; return 2 ;;
    esac
  done
  if ! [[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then usage; return 2; fi
  if [ -z "${SPARKLE_ED_PRIVATE_KEY:-}" ]; then echo "error: SPARKLE_ED_PRIVATE_KEY is not set" >&2; return 1; fi
  local bin="${SPARKLE_BIN:-$ROOT/build/SourcePackages/artifacts/sparkle/Sparkle/bin}"
  local name="MinimAltTab-$version"
  [ -f "$dir/$name.dmg" ] || { echo "error: $dir/$name.dmg not found" >&2; return 1; }
  [ -f "$dir/$name.md" ] || { echo "error: $dir/$name.md not found (run release-notes.sh)" >&2; return 1; }
  [ -x "$bin/generate_appcast" ] || { echo "error: $bin/generate_appcast not found" >&2; return 1; }

  local work
  WORK="$(mktemp -d "${TMPDIR:-/tmp}/appcast.XXXXXX")"
  work="$WORK"
  trap 'rm -rf "$WORK"' EXIT
  cp -f "$dir/$name.dmg" "$dir/$name.md" "$work/"

  # generate_appcast reads the key from stdin with "--ed-key-file -" and signs the dmg and the feed.
  # https://sparkle-project.org/documentation/publishing/ ("Secure your update", "Embedded release notes")
  # Options: generate_appcast --help (Sparkle 2.11.2). The shell builtin printf keeps the key out of argv.
  echo "+ generate_appcast --ed-key-file - --download-url-prefix $REPO_URL/releases/download/v$version/ --link $REPO_URL/releases/tag/v$version --embed-release-notes --maximum-deltas 0 $work"
  printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$bin/generate_appcast" --ed-key-file - \
    --download-url-prefix "$REPO_URL/releases/download/v$version/" \
    --link "$REPO_URL/releases/tag/v$version" \
    --embed-release-notes --maximum-deltas 0 "$work" >/dev/null
  [ -f "$work/appcast.xml" ] || { echo "error: generate_appcast wrote no appcast.xml" >&2; return 1; }

  # SURequireFeedBundleIdentifier needs the channel element; a change needs a new feed signature.
  # https://sparkle-project.org/documentation/publishing/ ("Update your appcast")
  if ensure_bundle_identifier "$work/appcast.xml"; then
    echo "+ sign_update --ed-key-file - appcast.xml (the channel needed sparkle:bundleIdentifier)"
    printf '%s' "$SPARKLE_ED_PRIVATE_KEY" | "$bin/sign_update" --ed-key-file - "$work/appcast.xml" >/dev/null
  fi
  cp -f "$work/appcast.xml" "$dir/appcast.xml"
  echo "appcast: wrote $dir/appcast.xml"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then appcast_main "$@"; fi
