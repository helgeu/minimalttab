#!/usr/bin/env bash
# CI only. Print one `::add-mask::<value>` line for every form of the signing identity that
# GitHub must mask (`identity_mask_values` in identity-lib.sh). `release.yml` runs it after the
# certificate import, so the workflow and `scan-log.sh --skip-masked` use one list of values.
# The output holds the values: never run it on a screen or in a log that is not a workflow step.
# Usage: mask-identity.sh --keychain PATH
# Exit 0: values printed. 2: bad usage, or no signing identity in the keychain.
set -euo pipefail
# shellcheck source=scripts/identity-lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/identity-lib.sh"

[ "${1:-}" = "--keychain" ] && [ -n "${2:-}" ] && [ $# -eq 2 ] || { echo "usage: mask-identity.sh --keychain PATH" >&2; exit 2; }
identity_load "$2"
if [ "${#IDENT_NAMES[@]}" -eq 0 ]; then
  echo "mask-identity: no signing identity in the keychain" >&2
  exit 2
fi
identity_mask_values | while IFS= read -r value; do
  [ -z "$value" ] || printf '::add-mask::%s\n' "$value"
done
