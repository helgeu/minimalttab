#!/usr/bin/env bash
# Structure checks for the concurrency and Mac-skip parts of .github/workflows/ci.yml and pr-title.yml (mtt-zp3.62, mtt-zp3.63).
# It does not run the workflow.
# Run: scripts/tests/ci-workflow.test.sh
# shellcheck disable=SC2016 # the searched text holds literal workflow expressions (${{ }})
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CI="${1:-$HERE/../../.github/workflows/ci.yml}"
TITLE="$HERE/../../.github/workflows/pr-title.yml"
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

has() { grep -qF -- "$2" "$1"; }

has "$CI" "group: ci-\${{ github.event_name == 'pull_request' && github.head_ref || github.run_id }}" \
  || fail "ci.yml: the concurrency group must be the branch for PRs and the run id otherwise (a main run is never cancelled)"
has "$CI" "cancel-in-progress: \${{ github.event_name == 'pull_request' }}" \
  || fail "ci.yml: cancel-in-progress must be true for pull requests only"
has "$TITLE" "cancel-in-progress: true" || fail "pr-title.yml: a new run must cancel the older run of the same PR"

check="$(sed -n '/^  check:/,/^  [a-z]*:$/p' "$CI")"
grep -qF 'needs: changes' <<<"$check" || fail "ci.yml: the check job must need the changes job"
grep -qF "needs.changes.result != 'success'" <<<"$check" || fail "ci.yml: the check job must run when the changes job fails (fail safe)"
grep -qF "needs.changes.outputs.mac == 'true'" <<<"$check" || fail "ci.yml: the check job must run when the filter says mac=true"
grep -qF '!cancelled()' <<<"$check" || fail "ci.yml: the check job condition must use !cancelled()"
grep -qF 'always()' <<<"$check" && fail "ci.yml: the check job must not use always() (it would run after a cancel)"

changes="$(sed -n '/^  changes:/,/^  lint:/p' "$CI")"
grep -qF 'scripts/ci-changes.sh' <<<"$changes" || fail "ci.yml: the changes job must run scripts/ci-changes.sh"
grep -qF 'if [ "$EVENT" != pull_request ]' <<<"$changes" || fail "ci.yml: a push (main) must always run the Mac check"

for f in "$CI" "$TITLE"; do
  bad="$(grep -E '^\s*-?\s*uses:' "$f" | grep -vE 'uses: [^@ ]+@[0-9a-f]{40} # ' || true)"
  [ -z "$bad" ] || fail "$(basename "$f"): every uses: must be a full commit SHA with the tag as a comment: $bad"
done

[ "$fails" -eq 0 ] && echo "ci workflow structure ok"
exit "$fails"
