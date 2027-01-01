#!/usr/bin/env bash
# Reads the jobs of a finished workflow run from GitHub, asks rerun-decision.sh, and
# reruns the failed jobs when the answer is "rerun". Used by .github/workflows/rerun-lost-jobs.yml.
# Env: REPO (owner/name), RUN_ID, RUN_ATTEMPT. Needs gh and jq.
# The annotations of a failed, cancelled or timed-out job come from the check run of the job.
# When a read fails (for example 404 for a missing check run), the job counts as a real
# failure (no annotations), so the answer is "skip" and the workflow stays green.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${REPO:?REPO is required}" "${RUN_ID:?RUN_ID is required}" "${RUN_ATTEMPT:?RUN_ATTEMPT is required}"

jobs="$(gh api --paginate "repos/$REPO/actions/runs/$RUN_ID/attempts/$RUN_ATTEMPT/jobs" | jq -s '[.[] | .jobs[]]')"

out='[]'
while read -r job; do
  id="$(jq -r '.id' <<<"$job")"
  ann='[]'
  if jq -e '.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out"' <<<"$job" >/dev/null; then
    if raw="$(gh api --paginate "repos/$REPO/check-runs/$id/annotations" 2>/dev/null)"; then
      ann="$(jq -s 'add // []' <<<"$raw")"
    else
      echo "warning: cannot read the annotations of job $id; it counts as a real failure" >&2
    fi
  fi
  out="$(jq -c --argjson job_ "$job" --argjson ann "$ann" '. + [$job_ + {annotations: $ann}]' <<<"$out")"
done < <(jq -c '.[] | {id, name, conclusion, steps: (.steps // [])}' <<<"$jobs")

decision="$(jq -n --argjson attempt "$RUN_ATTEMPT" --argjson jobs "$out" '{run_attempt: $attempt, jobs: $jobs}' | "$HERE/rerun-decision.sh")"
echo "Run $RUN_ID attempt $RUN_ATTEMPT: $decision"
if [ "$decision" = "rerun" ]; then
  gh run rerun "$RUN_ID" --failed -R "$REPO"
fi
