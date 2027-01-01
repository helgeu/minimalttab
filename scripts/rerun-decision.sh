#!/usr/bin/env bash
# Decide whether to rerun the failed jobs of a workflow run. Input (stdin): JSON
# {"run_attempt": N, "jobs": [{"name", "conclusion", "steps": [...], "annotations": [{"message"}]}]}.
# Output: "rerun" or "skip: <reason>". Exit 2 on bad input.
# Rule: rerun only when attempt < 3 (so at most 2 reruns), at least one job failed,
# was cancelled or timed out, and EVERY such job is a lost job (0 steps and the
# "not acquired" annotation). A real failure in the mix would run again and could hide a flaky test.
set -euo pipefail

MAX_ATTEMPT=3
input="$(cat)"
printf '%s' "$input" | jq -e '(.run_attempt | type == "number") and (.jobs | type == "array")' >/dev/null 2>&1 || {
  echo "error: bad input JSON" >&2
  exit 2
}

printf '%s' "$input" | jq -r --argjson max "$MAX_ATTEMPT" '
  def lost: ((.steps // []) | length) == 0
    and any(.annotations // [] | .[]; (.message // "") | test("not acquired by Runner of type hosted"));
  [.jobs[] | select(.conclusion == "failure" or .conclusion == "cancelled" or .conclusion == "timed_out")] as $bad
  | if .run_attempt >= $max then "skip: attempt \(.run_attempt) is the last (max \($max - 1) reruns)"
    elif ($bad | length) == 0 then "skip: no failed, cancelled or timed-out job"
    elif all($bad[]; lost) then "rerun"
    else "skip: a failed job ran steps or has no not-acquired annotation: \([$bad[] | select(lost | not) | .name] | join(", "))"
    end'
