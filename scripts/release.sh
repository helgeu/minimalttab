#!/usr/bin/env bash
# Build a signed, notarized, stapled dmg. See scripts/README.md.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

BUNDLE_ID="io.github.helgeu.minimalttab"
VOLNAME="MinimAltTab"
APP_NAME="MinimAltTab.app"
OUT="${RELEASE_OUT:-$ROOT/build/release}"

usage() {
  cat >&2 <<'EOF'
usage: release.sh [--version X.Y.Z] [--build N] [--skip-notarize] [--dry-run] [--help]

  --version X.Y.Z   Version (default: GitVersion MajorMinorPatch).
  --build N         Build number (default: git commit count).
  --skip-notarize   Build and sign the dmg only. Nothing goes to Apple.
  --dry-run         Print each command and run nothing.

Notary sign-in, first match wins:
  env APPLE_ID + APPLE_TEAM_ID + NOTARY_APP_PASSWORD (CI)
  keychain profile NOTARY_PROFILE (default minimalttab-notary)
Signing identity: "Developer ID Application" from the keychain.
Output: build/release/
EOF
}

# ---- Pure helpers (tested) ---------------------------------------------------

valid_version() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
dmg_name() { echo "MinimAltTab-$1.dmg"; }

# $1 = team id (may be empty). Prints the ExportOptions.plist for Developer ID.
export_options() {
  local team="$1"
  echo '<?xml version="1.0" encoding="UTF-8"?>'
  echo '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
  echo '<plist version="1.0">'
  echo '<dict>'
  echo '  <key>method</key>'
  echo '  <string>developer-id</string>'
  echo '  <key>signingStyle</key>'
  echo '  <string>manual</string>'
  echo '  <key>signingCertificate</key>'
  echo '  <string>Developer ID Application</string>'
  if [ -n "$team" ]; then
    echo '  <key>teamID</key>'
    echo "  <string>$team</string>"
  fi
  echo '</dict>'
  echo '</plist>'
}

# stdin: `security find-identity -v -p codesigning` output.
# Prints "<sha1> <name>" of the first Developer ID Application identity.
pick_identity() {
  local line
  while IFS= read -r line; do
    if [[ "$line" =~ ([0-9A-F]{40})\ \"(Developer\ ID\ Application:[^\"]*)\" ]]; then
      echo "${BASH_REMATCH[1]} ${BASH_REMATCH[2]}"
      return 0
    fi
  done
  return 1
}

# $1 = identity name. Prints the team id from the trailing "(TEAMID)".
team_from_identity() {
  if [[ "$1" =~ \(([A-Z0-9]{10})\)$ ]]; then echo "${BASH_REMATCH[1]}"; fi
}

# ---- Command runner ----------------------------------------------------------

DRY=0
run() {
  local c out=""
  for c in "$@"; do out+=" $(printf '%q' "$c")"; done
  echo "+${out}"
  if [ "$DRY" -eq 1 ]; then return 0; fi
  "$@"
}

notary_args() {
  if [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${NOTARY_APP_PASSWORD:-}" ]; then
    # "@env:" makes notarytool read the password from the environment. It stays out of argv and logs.
    NOTARY_AUTH=(--apple-id "$APPLE_ID" --team-id "$APPLE_TEAM_ID" --password "@env:NOTARY_APP_PASSWORD")
  else
    NOTARY_AUTH=(--keychain-profile "${NOTARY_PROFILE:-minimalttab-notary}")
  fi
}

# ---- Steps -------------------------------------------------------------------

release_main() {
  local version="" build="" skip_notarize=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || { usage; return 2; }; version="$2"; shift 2 ;;
      --build) [ $# -ge 2 ] || { usage; return 2; }; build="$2"; shift 2 ;;
      --skip-notarize) skip_notarize=1; shift ;;
      --dry-run) DRY=1; shift ;;
      --help | -h) usage; return 0 ;;
      *) usage; return 2 ;;
    esac
  done

  if [ -z "$version" ]; then
    local gv=""
    if command -v gitversion >/dev/null 2>&1; then gv="gitversion"
    elif command -v dotnet-gitversion >/dev/null 2>&1; then gv="dotnet-gitversion"
    else echo "error: GitVersion is not installed; pass --version X.Y.Z" >&2; return 1; fi
    version="$("$gv" -showvariable MajorMinorPatch)"
  fi
  if ! valid_version "$version"; then echo "error: version must be X.Y.Z, got '$version'" >&2; return 2; fi
  if [ -z "$build" ]; then build="$(git -C "$ROOT" rev-list --count HEAD)"; fi
  if ! [[ "$build" =~ ^[0-9]+$ ]]; then echo "error: build must be a number, got '$build'" >&2; return 2; fi

  local dmg_file identity_hash="" identity_name="" team="${APPLE_TEAM_ID:-}" ids
  dmg_file="$(dmg_name "$version")"
  if ids="$(security find-identity -v -p codesigning 2>/dev/null | pick_identity)"; then
    identity_hash="${ids%% *}"
    identity_name="${ids#* }"
    if [ -z "$team" ]; then team="$(team_from_identity "$identity_name")"; fi
  elif [ "$DRY" -eq 1 ]; then
    identity_hash="<Developer ID Application identity>"
  else
    echo "error: no 'Developer ID Application' identity in the keychain" >&2
    return 1
  fi

  local work
  work="$(mktemp -d "${TMPDIR:-/tmp}/release.XXXXXX")"
  local mnt="$work/mnt"
  # shellcheck disable=SC2064
  trap "if [ -d '$mnt' ] && mount | grep -q ' on $mnt '; then hdiutil detach '$mnt' -quiet || true; fi; rm -rf '$work'" EXIT

  local archive="$work/minimalttab.xcarchive" export_dir="$work/export" stage="$work/dmg"
  local dmg="$OUT/$dmg_file" plist="$OUT/ExportOptions.plist"
  mkdir -p "$OUT"
  export_options "$team" >"$plist"

  echo "release: version $version build $build -> $dmg_file"

  step "generate project"
  run "$ROOT/scripts/gen.sh"

  step "archive"
  local team_arg=()
  if [ -n "$team" ]; then team_arg=("DEVELOPMENT_TEAM=$team"); fi
  run xcodebuild -project "$ROOT/minimalttab.xcodeproj" -scheme minimalttab -configuration Release \
    -archivePath "$archive" \
    "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" \
    CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" "${team_arg[@]}" \
    archive

  step "export (Developer ID)"
  run xcodebuild -exportArchive -archivePath "$archive" -exportPath "$export_dir" -exportOptionsPlist "$plist"

  step "verify app"
  if [ "$DRY" -eq 0 ]; then rm -rf "${OUT:?}/$APP_NAME"; fi
  run ditto "$export_dir/$APP_NAME" "$OUT/$APP_NAME"
  run "$ROOT/scripts/verify-release.sh" "$OUT/$APP_NAME"

  step "build dmg"
  run mkdir -p "$stage"
  run ditto "$OUT/$APP_NAME" "$stage/$APP_NAME"
  run ln -s /Applications "$stage/Applications"
  if [ "$DRY" -eq 0 ]; then rm -f "$dmg" "$dmg.sha256"; fi
  run hdiutil create -srcfolder "$stage" -volname "$VOLNAME" -format UDZO -o "$dmg"

  step "sign dmg"
  run codesign -s "$identity_hash" --timestamp -i "$BUNDLE_ID.dmg" "$dmg"

  if [ "$skip_notarize" -eq 1 ]; then
    step "skip notarize"
    run codesign -vvv --strict "$dmg"
    write_sha "$dmg"
    echo "release: signed dmg, not notarized: $dmg"
    return 0
  fi

  step "notarize"
  notary_args
  local log="$OUT/notary-log.json" id="" status=""
  if [ "$DRY" -eq 1 ]; then
    run xcrun notarytool submit "$dmg" "${NOTARY_AUTH[@]}" --wait --output-format json
    run xcrun notarytool log "<submission-id>" "${NOTARY_AUTH[@]}" "$log"
  else
    local submit_out submit_rc=0
    echo "+ xcrun notarytool submit $dmg ${NOTARY_AUTH[*]} --wait --output-format json"
    submit_out="$(xcrun notarytool submit "$dmg" "${NOTARY_AUTH[@]}" --wait --output-format json)" || submit_rc=$?
    id="$(jq -r '.id // empty' <<<"$submit_out" 2>/dev/null || true)"
    status="$(jq -r '.status // empty' <<<"$submit_out" 2>/dev/null || true)"
    if [ -z "$id" ]; then
      echo "error: notarytool submit gave no submission id (exit $submit_rc)" >&2
      echo "$submit_out" >&2
      return 1
    fi
    echo "release: notary submission id $id, status '$status'"
    echo "+ xcrun notarytool log $id ${NOTARY_AUTH[*]} $log"
    xcrun notarytool log "$id" "${NOTARY_AUTH[@]}" "$log" || echo "warning: could not fetch the notary log for $id" >&2
    if [ "$submit_rc" -ne 0 ] || [ "$status" != "Accepted" ]; then
      echo "error: notarization status '$status' (submission id $id); see $log" >&2
      return 1
    fi
  fi

  step "staple"
  run xcrun stapler staple "$dmg"
  write_sha "$dmg"

  step "verify dmg"
  run codesign -vvv --strict "$dmg"
  run xcrun stapler validate "$dmg"
  run mkdir -p "$mnt"
  run hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$dmg"
  run "$ROOT/scripts/verify-release.sh" "$mnt/$APP_NAME" --notarized
  run spctl -vvv --assess --type exec "$mnt/$APP_NAME"
  run hdiutil detach "$mnt"

  echo "release: done: $dmg"
}

write_sha() {
  local dmg="$1"
  echo "+ shasum -a 256 $(basename "$dmg") > $(basename "$dmg").sha256"
  if [ "$DRY" -eq 1 ]; then return 0; fi
  (cd "$(dirname "$dmg")" && shasum -a 256 "$(basename "$dmg")" >"$(basename "$dmg").sha256")
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then release_main "$@"; fi
