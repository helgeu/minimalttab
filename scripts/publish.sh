#!/usr/bin/env bash
# Tag a built release commit and create the GitHub release. See scripts/README.md.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

usage() {
  cat >&2 <<'EOF2'
usage: publish.sh --run <run-id> [--dry-run] [--help]

  --run ID     Id of a successful Release workflow run on main.
  --dry-run    Download and check the artifact. Print the gh release command and run nothing.

Downloads the dmg and .sha256 from the run artifact, checks the checksum, and
creates the release vX.Y.Z with tag vX.Y.Z on the commit that the run built.
Refuses when the run is not a successful Release run on main, when the commit is
not on origin/main, or when the release or tag already exists.
EOF2
}

# $1 = dmg file name. Prints X.Y.Z when the name is MinimAltTab-X.Y.Z.dmg.
version_from_dmg() {
  if [[ "$1" =~ ^MinimAltTab-([0-9]+\.[0-9]+\.[0-9]+)\.dmg$ ]]; then echo "${BASH_REMATCH[1]}"; else return 1; fi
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

WORK=""
publish_main() {
  local run="" dry=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --run) [ $# -ge 2 ] || { usage; return 2; }; run="$2"; shift 2 ;;
      --dry-run) dry=1; shift ;;
      --help | -h) usage; return 0 ;;
      *) usage; return 2 ;;
    esac
  done
  if ! [[ "$run" =~ ^[0-9]+$ ]]; then usage; return 2; fi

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

  local tag="v$version"
  if gh release view "$tag" >/dev/null 2>&1; then echo "error: release $tag already exists" >&2; return 1; fi
  if git -C "$ROOT" ls-remote --exit-code --tags origin "refs/tags/$tag" >/dev/null 2>&1; then
    echo "error: tag $tag already exists on origin" >&2; return 1
  fi

  local cmd=(gh release create "$tag" "$dmg" "$sum" --target "$sha" --title "MinimAltTab $version" --generate-notes)
  if [ "$dry" -eq 1 ]; then
    echo "+ ${cmd[*]}"
    echo "publish: dry run, nothing created"
    return 0
  fi
  "${cmd[@]}"
  echo "publish: released $tag at $sha"
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then publish_main "$@"; fi
