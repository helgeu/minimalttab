#!/usr/bin/env bash
# Post a review verdict with the exact header that merge.sh parses.
# Usage: review-post.sh <pr> <APPROVE|CHANGES_REQUESTED> --name <reviewer> --body-file <f> [--no-local-check]
# APPROVE needs scripts/check.sh to have written "CHECK: PASS <head sha7>" in this
# checkout; --no-local-check skips that for a docs-only PR and says so in the comment.
# APPROVE also needs every required CI check green for the PR head (mode from
# .github/merge-mode on origin/main), so a failure on the merged tree blocks it.
# The body file holds the review without the header line. The script reads the
# PR head from GitHub, writes the header, refuses a body with a "[ ]", posts the
# comment, and prints the comment URL.
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

die() { echo "review-post: $*" >&2; exit 1; }

pr="" verdict="" name="" body_file="" skip_check=0
while [ $# -gt 0 ]; do
  case "$1" in
    --name) name="${2:?--name needs a value}"; shift 2 ;;
    --body-file) body_file="${2:?--body-file needs a value}"; shift 2 ;;
    --no-local-check) skip_check=1; shift ;;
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
if [ "$verdict" = "APPROVE" ] && [ "$skip_check" -eq 0 ]; then
  result="$(cat "$(git rev-parse --absolute-git-dir)/check-result" 2>/dev/null || true)"
  [ "$result" = "CHECK: PASS ${oid:0:7}" ] ||
    die "APPROVE needs a local 'CHECK: PASS ${oid:0:7}' (found: ${result:-none}); run scripts/check.sh at the PR head in this same worktree and run review-post.sh from it before you remove it (a '-dirty' result never counts), or pass --no-local-check for a docs-only PR"
fi
if [ "$verdict" = "APPROVE" ]; then
  mode="$(git show origin/main:.github/merge-mode 2>/dev/null | tr -d '[:space:]' || true)"
  case "$mode" in
    fast) required='["lint","pr-title"]' ;;
    strict) required='["check","lint","pr-title"]' ;;
    *) die "cannot read .github/merge-mode on origin/main (got '${mode:-none}'); run git fetch origin" ;;
  esac
  checks="$(gh pr checks "$pr" --json name,bucket 2>/dev/null || true)"
  [ -n "$checks" ] || checks="[]"
  notgreen="$(jq -r --argjson req "$required" '. as $c | [$req[] as $n | select(([$c[] | select(.name == $n and .bucket == "pass")] | length) == 0) | $n] | join(", ")' <<<"$checks")"
  [ -z "$notgreen" ] ||
    die "APPROVE needs the required CI checks green for the current head ($mode mode); not green: $notgreen. Wait for CI or fix the failure, then run again"
fi
header="$(review_header "$name" "${oid:0:7}" "$verdict")" || exit 1

tmp="$(mktemp "${TMPDIR:?TMPDIR must be set}/review-post.XXXXXX")"
trap 'rm -f "$tmp"' EXIT
{
  printf '%s\n\n' "$header"
  [ "$skip_check" -eq 1 ] && [ "$verdict" = "APPROVE" ] && printf 'Local check skipped (--no-local-check).\n\n'
  cat "$body_file"
} >"$tmp"
gh pr comment "$pr" --body-file "$tmp"
