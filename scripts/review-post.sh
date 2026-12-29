#!/usr/bin/env bash
# Post a review verdict with the exact header that merge.sh parses.
# Usage: review-post.sh <pr> <APPROVE|CHANGES_REQUESTED> --name <reviewer> --body-file <f>
# The body file holds the review without the header line. The script reads the
# PR head from GitHub, writes the header, refuses a body with a "[ ]", posts the
# comment, and prints the comment URL.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

die() { echo "review-post: $*" >&2; exit 1; }

pr="" verdict="" name="" body_file=""
while [ $# -gt 0 ]; do
  case "$1" in
    --name) name="${2:?--name needs a value}"; shift 2 ;;
    --body-file) body_file="${2:?--body-file needs a value}"; shift 2 ;;
    -*) die "unknown option $1" ;;
    *)
      if [ -z "$pr" ]; then pr="$1"
      elif [ -z "$verdict" ]; then verdict="$1"
      else die "too many arguments"
      fi
      shift ;;
  esac
done
usage="usage: review-post.sh <pr> <APPROVE|CHANGES_REQUESTED> --name <reviewer> --body-file <f>"
[[ "$pr" =~ ^[0-9]+$ ]] || die "$usage"
[ -n "$verdict" ] && [ -n "$name" ] || die "$usage"
[ -f "$body_file" ] || die "--body-file must be an existing file"
if grep -qF '[ ]' "$body_file"; then
  die "the body has an unchecked [ ] item; resolve it or answer CHANGES_REQUESTED without a checkbox"
fi
if head -n 1 "$body_file" | grep -q '^## Review:'; then
  die "the body must not contain the header line; the script writes it"
fi

oid="$(gh pr view "$pr" --json headRefOid --jq .headRefOid)" || die "gh pr view failed"
header="$(review_header "$name" "${oid:0:7}" "$verdict")" || exit 1

tmp="$(mktemp "${TMPDIR:?TMPDIR must be set}/review-post.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
{ printf '%s\n\n' "$header"; cat "$body_file"; } >"$tmp"
gh pr comment "$pr" --body-file "$tmp"
