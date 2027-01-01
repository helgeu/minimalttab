#!/usr/bin/env bash
# Tag a built release commit and create the GitHub release. See scripts/README.md.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
  cat >&2 <<'EOF2'
usage: publish.sh --run <run-id> [--notes-file <path>] [--dry-run] [--help]

  --run ID     Id of a successful Release workflow run on main.
  --notes-file PATH  Use this file as the release notes. Default: docs/release-notes/X.Y.Z.md
                     at the built commit when it exists (the appcast embeds the same file),
                     else gh --generate-notes. A file that differs from the committed one is refused.
  --dry-run    Download and check the artifact. Print the gh release command and run nothing.

Downloads the dmg, .sha256 and appcast.xml from the run artifact, checks the
checksum and the appcast, and creates the release vX.Y.Z with tag vX.Y.Z on the commit that the run built.
Refuses when the run is not a successful Release run on main, when the commit is
not on origin/main, when the release or tag already exists, or when the lookup of
the release or tag fails (a failed lookup is not "absent").
EOF2
}

# $1 = dmg file name. Prints X.Y.Z when the name is MinimAltTab-X.Y.Z.dmg.
version_from_dmg() {
  if [[ "$1" =~ ^MinimAltTab-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]]; then echo "${BASH_REMATCH[1]}"; else return 1; fi
}

# $1 = appcast file, $2 = version, $3 = build number (CFBundleVersion of the app in the dmg), $4 = dmg file.
# Fails with a message unless the appcast holds exactly the signed item of this release.
check_appcast() {
  local f="$1" version="$2" build="$3" dmg="$4" want_url size got
  want_url="https://github.com/helgeu/minimalttab/releases/download/v$version/$(basename "$dmg")"
  size="$(wc -c <"$dmg" | tr -d ' ')"
  if ! command -v xmllint >/dev/null 2>&1; then echo "error: xmllint is missing (macOS has it; on Ubuntu install libxml2-utils)" >&2; return 1; fi
  xq() { xmllint --xpath "string($1)" "$f" 2>/dev/null; }
  if ! xmllint --noout "$f" 2>/dev/null; then echo "error: appcast.xml is not valid XML" >&2; return 1; fi
  got="$(xq 'count(//item)')"
  if [ "$got" != "1" ]; then echo "error: appcast.xml must hold exactly one item (found $got)" >&2; return 1; fi
  got="$(xq "//item/*[local-name()='version']")"
  if [ "$got" != "$build" ]; then echo "error: appcast sparkle:version is '$got', the app build is '$build'" >&2; return 1; fi
  got="$(xq "//item/*[local-name()='shortVersionString']")"
  if [ "$got" != "$version" ]; then echo "error: appcast sparkle:shortVersionString is '$got', want '$version'" >&2; return 1; fi
  got="$(xq '//item/enclosure/@url')"
  if [ "$got" != "$want_url" ]; then echo "error: appcast enclosure url is '$got', want '$want_url'" >&2; return 1; fi
  got="$(xq '//item/enclosure/@length')"
  if [ "$got" != "$size" ]; then echo "error: appcast enclosure length is '$got', the dmg has $size bytes" >&2; return 1; fi
  got="$(xq "//item/enclosure/@*[local-name()='edSignature']")"
  if [ -z "$got" ]; then echo "error: appcast enclosure has no sparkle:edSignature" >&2; return 1; fi
  got="$(xq "//channel/*[local-name()='bundleIdentifier']")"
  if [ "$got" != "io.github.helgeu.minimalttab" ]; then echo "error: appcast sparkle:bundleIdentifier is '$got'" >&2; return 1; fi
  got="$(xq '//item/description')"
  if [ -z "$got" ]; then echo "error: appcast item has no embedded release notes" >&2; return 1; fi
  if ! grep -Eq '^edSignature: [A-Za-z0-9+/]+=*[[:space:]]*$' "$f"; then
    echo "error: appcast.xml has no feed signature (sparkle-signatures comment)" >&2; return 1
  fi
}

# $1 = dmg file, $2 = scratch folder. Prints CFBundleVersion of the app in the dmg.
dmg_build_number() {
  local mnt="$2/mnt" out
  mkdir -p "$mnt"
  hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$1" >/dev/null || return 1
  out="$(plutil -extract CFBundleVersion raw "$mnt/MinimAltTab.app/Contents/Info.plist")" || { hdiutil detach "$mnt" -force -quiet || true; return 1; }
  hdiutil detach "$mnt" -quiet || hdiutil detach "$mnt" -force -quiet || true
  echo "$out"
}

# $1 = run info JSON. Prints the commit sha; fails with a message unless the run qualifies.
check_run() {
  local name branch status conclusion sha
  name="$(jq -r '.workflowName // empty' <<<"$1")"
  branch="$(jq -r '.headBranch // empty' <<<"$1")"
  status="$(jq -r '.status // empty' <<<"$1")"
  conclusion="$(jq -r '.conclusion // empty' <<<"$1")"
  sha="$(jq -r '.headSha // empty' <<<"$1")"
  if [ "$name" != "Release" ]; then echo "error: run is workflow '$name', not 'Release'" >&2; return 1; fi
  if [ "$branch" != "main" ]; then echo "error: run is on branch '$branch', not main" >&2; return 1; fi
  if [ "$status" != "completed" ] || [ "$conclusion" != "success" ]; then
    echo "error: run is '$status/$conclusion', not completed/success" >&2; return 1
  fi
  if ! [[ "$sha" =~ ^[0-9a-f]{40}$ ]]; then echo "error: run has no commit sha" >&2; return 1; fi
  echo "$sha"
}

# $1 = tag. Exit 0: the release exists. 1: it does not ("release not found" from gh).
# 2: the lookup failed for another reason (message on stderr); that is an error, not "absent".
release_exists() {
  local err rc=0
  err="$(gh release view "$1" 2>&1 >/dev/null)" || rc=$?
  if [ "$rc" -eq 0 ]; then return 0; fi
  if grep -qi 'release not found' <<<"$err"; then return 1; fi
  echo "error: cannot look up release $1: ${err:-gh exit $rc}" >&2
  return 2
}

# $1 = tag. Exit 0: the tag exists on origin. 1: it does not (git ls-remote exit 2, no matching ref).
# 2: the lookup failed (for example no network); that is an error, not "absent".
tag_exists() {
  local rc=0
  git -C "$ROOT" ls-remote --exit-code --tags origin "refs/tags/$1" >/dev/null 2>&1 || rc=$?
  case "$rc" in
    0) return 0 ;;
    2) return 1 ;;
    *) echo "error: cannot look up tag $1 on origin (git ls-remote exit $rc)" >&2; return 2 ;;
  esac
}

WORK=""
publish_main() {
  local run="" dry=0 notes=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --run) [ $# -ge 2 ] || { usage; return 2; }; run="$2"; shift 2 ;;
      --notes-file) [ $# -ge 2 ] || { usage; return 2; }; notes="$2"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      --help | -h) usage; return 0 ;;
      *) usage; return 2 ;;
    esac
  done
  if ! [[ "$run" =~ ^[0-9]+$ ]]; then usage; return 2; fi
  if [ -n "$notes" ] && [ ! -f "$notes" ]; then echo "error: notes file '$notes' not found" >&2; return 1; fi

  local info sha
  info="$(gh run view "$run" --json workflowName,headBranch,headSha,status,conclusion)"
  sha="$(check_run "$info")" || return 1

  git -C "$ROOT" fetch --quiet origin main
  if ! git -C "$ROOT" merge-base --is-ancestor "$sha" origin/main; then
    echo "error: commit $sha is not on origin/main" >&2; return 1
  fi

  WORK="$(mktemp -d "${TMPDIR:-/tmp}/publish.XXXXXX")"
  local work="$WORK"
  trap 'rm -rf "$WORK"' EXIT
  gh run download "$run" -D "$work" -p 'MinimAltTab-*'
  local dmg sum
  dmg="$(find "$work" -name 'MinimAltTab-*.dmg' -type f | head -n 1)"
  [ -n "$dmg" ] || { echo "error: no dmg in the artifact of run $run" >&2; return 1; }
  sum="$dmg.sha256"
  [ -f "$sum" ] || { echo "error: no .sha256 next to $(basename "$dmg")" >&2; return 1; }
  local version
  version="$(version_from_dmg "$(basename "$dmg")")" || { echo "error: unexpected dmg name $(basename "$dmg")" >&2; return 1; }
  (cd "$(dirname "$dmg")" && shasum -a 256 -c "$(basename "$sum")") || { echo "error: checksum mismatch" >&2; return 1; }

  local appcast
  appcast="$(dirname "$dmg")/appcast.xml"
  [ -f "$appcast" ] || { echo "error: no appcast.xml in the artifact of run $run" >&2; return 1; }
  local build
  build="$(dmg_build_number "$dmg" "$work")" || { echo "error: cannot read the app build number in the dmg" >&2; return 1; }
  check_appcast "$appcast" "$version" "$build" "$dmg" || return 1

  local tag="v$version" rc=0
  release_exists "$tag" || rc=$?
  case "$rc" in
    0) echo "error: release $tag already exists" >&2; return 1 ;;
    1) ;;
    *) return 1 ;;
  esac
  rc=0
  tag_exists "$tag" || rc=$?
  case "$rc" in
    0) echo "error: tag $tag already exists on origin" >&2; return 1 ;;
    1) ;;
    *) return 1 ;;
  esac

  local committed="$work/committed-notes.md" has_committed=0
  if git -C "$ROOT" show "$sha:docs/release-notes/$version.md" >"$committed" 2>/dev/null && grep -q '[^[:space:]]' "$committed"; then
    has_committed=1
    if [ -z "$notes" ]; then
      notes="$committed"
    elif ! cmp -s "$notes" "$committed"; then
      echo "error: --notes-file differs from docs/release-notes/$version.md in the feed; edit the committed file or drop --notes-file" >&2
      return 1
    fi
  fi
  if [ -n "$notes" ] && [ "$has_committed" -eq 0 ]; then
    echo "warning: docs/release-notes/$version.md is not committed at $sha; the feed carries the commit subjects, the release page will show $notes" >&2
  fi
  local notes_arg=(--generate-notes)
  if [ -n "$notes" ]; then notes_arg=(--notes-file "$notes"); fi
  local cmd=(gh release create "$tag" "$dmg" "$sum" "$appcast" --target "$sha" --title "MinimAltTab $version" "${notes_arg[@]}")
  if [ "$dry" -eq 1 ]; then
    echo "+ ${cmd[*]}"
    echo "publish: dry run, nothing created"
    return 0
  fi
  "${cmd[@]}"
  echo "publish: released $tag at $sha"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then publish_main "$@"; fi
