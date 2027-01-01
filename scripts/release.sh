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
usage: release.sh [--version X.Y.Z] [--build N] [--keychain PATH] [--skip-notarize] [--dry-run] [--help]

  --version X.Y.Z   Version (default: GitVersion MajorMinorPatch).
  --build N         Build number (default: git commit count).
  --keychain PATH   Keychain file that holds the notary profile (default: the default keychains).
  --skip-notarize   Build and sign the dmg only. Nothing goes to Apple.
                    Output: MinimAltTab-<v>-unnotarized.dmg, no .sha256.
  --dry-run         Print each command and the plist. Write and run nothing.
                    The team ID and the signing identity hash show as placeholders.

Notary sign-in: keychain profile NOTARY_PROFILE (default minimalttab-notary),
made by `xcrun notarytool store-credentials`.
Signing identity: "Developer ID Application" from the keychain; with APPLE_TEAM_ID
set, the one of that team.
Output: build/release/ (files appear only after every check passes).
EOF
}

# ---- Pure helpers (tested) ---------------------------------------------------

valid_version() { [[ "$1" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; }
# $1 = version, $2 = optional suffix (for example -unnotarized)
dmg_name() { echo "MinimAltTab-$1${2:-}.dmg"; }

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

# $1 = optional team id. stdin: `security find-identity -v -p codesigning` output.
# Prints "<sha1> <name>" of the first Developer ID Application identity (of that team).
pick_identity() {
  local team="${1:-}" line
  while IFS= read -r line; do
    if [[ "$line" =~ ([0-9A-F]{40})\ \"(Developer\ ID\ Application:[^\"]*)\" ]]; then
      if [ -n "$team" ] && [[ "${BASH_REMATCH[2]}" != *"($team)" ]]; then continue; fi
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
WORK=""
MNT=""
MOUNTED=0
run() {
  local c out=""
  for c in "$@"; do out+=" $(printf '%q' "$c")"; done
  echo "+${out}"
  if [ "$DRY" -eq 1 ]; then return 0; fi
  "$@"
}

cleanup() {
  if [ "$MOUNTED" -eq 1 ]; then hdiutil detach "$MNT" -force -quiet || true; MOUNTED=0; fi
  if [ "${WORK:0:1}" = "/" ]; then rm -rf "$WORK"; fi
}

# ---- Steps -------------------------------------------------------------------

release_main() {
  local version="" build="" skip_notarize=0 keychain=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --version) [ $# -ge 2 ] || { usage; return 2; }; version="$2"; shift 2 ;;
      --build) [ $# -ge 2 ] || { usage; return 2; }; build="$2"; shift 2 ;;
      --keychain) [ $# -ge 2 ] || { usage; return 2; }; keychain="$2"; shift 2 ;;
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

  local suffix="" identity_hash="" identity_name="" team="${APPLE_TEAM_ID:-}" ids
  if [ "$skip_notarize" -eq 1 ]; then suffix="-unnotarized"; fi
  local dmg_file; dmg_file="$(dmg_name "$version" "$suffix")"
  if ids="$(security find-identity -v -p codesigning 2>/dev/null | pick_identity "$team")"; then
    identity_hash="${ids%% *}"
    identity_name="${ids#* }"
    if [ -z "$team" ]; then team="$(team_from_identity "$identity_name")"; fi
  elif [ "$DRY" -eq 1 ]; then
    identity_hash=""
  else
    echo "error: no 'Developer ID Application' identity${team:+ for team $team} in the keychain" >&2
    return 1
  fi

  # A dry run runs nothing, so it can show placeholders. Agents read this output.
  if [ "$DRY" -eq 1 ]; then
    if [ -n "$team" ]; then team="<team ID>"; fi
    identity_hash="<signing identity SHA-1>"
  fi

  local notary_auth=(--keychain-profile "${NOTARY_PROFILE:-minimalttab-notary}")
  if [ -n "$keychain" ]; then notary_auth+=(--keychain "$keychain"); fi

  if [ "$DRY" -eq 1 ]; then WORK="<work>"; else WORK="$(mktemp -d "${TMPDIR:-/tmp}/release.XXXXXX")"; fi
  local work="$WORK"
  trap cleanup EXIT
  MNT="$work/mnt"

  local archive="$work/minimalttab.xcarchive" export_dir="$work/export" stage="$work/dmg"
  local tmp_dmg="$work/$dmg_file" plist="$work/ExportOptions.plist"
  local final_dmg="$OUT/$dmg_file" log="$OUT/notary-log.json"
  if [ "$DRY" -eq 1 ]; then
    echo "ExportOptions.plist (not written):"
    export_options "$team"
  else
    mkdir -p "$OUT"
    export_options "$team" >"$plist"
    rm -f "$log"
  fi

  echo "release: version $version build $build -> $dmg_file"

  step "generate project"
  run "$ROOT/scripts/gen.sh"

  step "archive"
  local team_arg=()
  if [ -n "$team" ]; then team_arg=("DEVELOPMENT_TEAM=$team"); fi
  run xcodebuild -project "$ROOT/minimalttab.xcodeproj" -scheme minimalttab -configuration Release \
    -derivedDataPath "$ROOT/build" -archivePath "$archive" \
    "MARKETING_VERSION=$version" "CURRENT_PROJECT_VERSION=$build" \
    CODE_SIGN_STYLE=Manual "CODE_SIGN_IDENTITY=Developer ID Application" "${team_arg[@]}" \
    archive

  step "export (Developer ID)"
  run xcodebuild -exportArchive -archivePath "$archive" -exportPath "$export_dir" -exportOptionsPlist "$plist"

  step "verify app"
  run "$ROOT/scripts/verify-release.sh" "$export_dir/$APP_NAME"

  step "build dmg"
  run mkdir -p "$stage"
  run ditto "$export_dir/$APP_NAME" "$stage/$APP_NAME"
  run ln -s /Applications "$stage/Applications"
  run hdiutil create -srcfolder "$stage" -volname "$VOLNAME" -format UDZO -o "$tmp_dmg"

  step "sign dmg"
  run codesign -s "$identity_hash" --timestamp -i "$BUNDLE_ID.dmg" "$tmp_dmg"

  if [ "$skip_notarize" -eq 1 ]; then
    step "check unnotarized dmg"
    run codesign -vvv --strict "$tmp_dmg"
    publish "$tmp_dmg" "$final_dmg" "$export_dir/$APP_NAME" 0
    echo "release: signed, NOT notarized dmg: $final_dmg"
    return 0
  fi

  step "notarize"
  local id="" status=""
  if [ "$DRY" -eq 1 ]; then
    run xcrun notarytool submit "$tmp_dmg" "${notary_auth[@]}" --wait --output-format json
    run xcrun notarytool log "<submission-id>" "${notary_auth[@]}" "$log"
  else
    local submit_out submit_rc=0
    echo "+ xcrun notarytool submit $tmp_dmg ${notary_auth[*]} --wait --output-format json"
    submit_out="$(xcrun notarytool submit "$tmp_dmg" "${notary_auth[@]}" --wait --output-format json)" || submit_rc=$?
    id="$(jq -r '.id // empty' <<<"$submit_out" 2>/dev/null || true)"
    status="$(jq -r '.status // empty' <<<"$submit_out" 2>/dev/null || true)"
    if [ -z "$id" ]; then
      echo "error: notarytool submit gave no submission id (exit $submit_rc)" >&2
      echo "$submit_out" >&2
      return 1
    fi
    echo "release: notary submission id $id, status '$status'"
    echo "+ xcrun notarytool log $id ${notary_auth[*]} $log"
    xcrun notarytool log "$id" "${notary_auth[@]}" "$log" || echo "warning: could not fetch the notary log for $id" >&2
    if [ "$submit_rc" -ne 0 ] || [ "$status" != "Accepted" ]; then
      echo "error: notarization status '$status' (submission id $id)" >&2
      return 1
    fi
  fi

  step "staple"
  run xcrun stapler staple "$tmp_dmg"

  step "verify dmg"
  run codesign -vvv --strict "$tmp_dmg"
  run xcrun stapler validate "$tmp_dmg"
  run mkdir -p "$MNT"
  run hdiutil attach -nobrowse -readonly -mountpoint "$MNT" "$tmp_dmg"
  MOUNTED=1
  # Only the dmg carries a stapled ticket; check the app inside with codesign checks and spctl.
  run "$ROOT/scripts/verify-release.sh" "$MNT/$APP_NAME"
  run spctl -vvv --assess --type exec "$MNT/$APP_NAME"
  run hdiutil detach "$MNT"
  MOUNTED=0

  publish "$tmp_dmg" "$final_dmg" "$export_dir/$APP_NAME" 1
  echo "release: done: $final_dmg"
}

# $1 = checked dmg, $2 = final dmg path, $3 = app, $4 = 1 for a notarized build:
# write the app and the .sha256. An unnotarized build leaves an earlier notarized app alone.
publish() {
  if [ "$DRY" -eq 1 ]; then
    if [ "$4" -eq 1 ]; then echo "+ (publish) move dmg and app to $OUT; write .sha256"
    else echo "+ (publish) move dmg to $OUT"; fi
    return 0
  fi
  rm -rf "$2" "$2.sha256"
  if [ "$4" -eq 1 ]; then
    rm -rf "${OUT:?}/$APP_NAME"
    ditto "$3" "$OUT/$APP_NAME"
  fi
  mv -f "$1" "$2"
  if [ "$4" -eq 1 ]; then
    (cd "$(dirname "$2")" && shasum -a 256 "$(basename "$2")" >"$(basename "$2").sha256")
  fi
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then release_main "$@"; fi
