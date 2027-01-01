# Required CI checks. One source of truth for merge.sh and review-post.sh
# (jq -L scripts; include "required-checks";).
# A run counts for a required name n when its name is n or starts with "n ".
# Per kind (check run or status context) and exact run name, only the newest run (latest startedAt, else
# completedAt) must be green. A check run and a status context with the same name are two groups: both must be green.
# A run that is not COMPLETED always counts. A zero time ("0001-...") counts as missing, so startedAt falls back
# to completedAt. A run with no usable time counts as the newest. Runs with equal times all count.
def required($mode): if $mode == "strict" then ["check", "pr-title", "lint"] else ["pr-title", "lint"] end;
def usable_time: if . == null or . == "" or startswith("0001-") then null else . end;
def normalize_checks: [(.statusCheckRollup // [])[] | {kind: (.__typename // ""), name: (.name // .context), status: (.status // "COMPLETED"), conclusion: (.conclusion // .state), at: ((.startedAt | usable_time) // (.completedAt | usable_time) // "9999-12-31T23:59:59Z")}];
def newest: (map(.at) | max) as $t | map(select(.at == $t or .status != "COMPLETED"));
def passed($c): $c.status == "COMPLETED" and ($c.conclusion | IN("SUCCESS","SKIPPED","NEUTRAL"));
# Input: a list of {name, status, conclusion, at}. Output: one REFUSE line per bad required check.
def check_problems($mode):
  . as $checks
  | required($mode)[] as $n
  | ([$checks[] | select(.name == $n or (.name | startswith($n + " ")))] | group_by([.kind, .name]) | map(newest) | add // []) as $m
  | if ($m | length) == 0 then "REFUSE: required check \($n) is missing"
    elif ($m | all(passed(.)) | not) then "REFUSE: required check \($n) is not green"
    else empty end;
