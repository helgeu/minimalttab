# Required CI checks. One source of truth for merge.sh and review-post.sh
# (jq -L scripts; include "required-checks";).
# A run counts for a required name n when its name is n or starts with "n ".
# Every matching run must be green.
def required($mode): if $mode == "strict" then ["check", "pr-title", "lint"] else ["pr-title", "lint"] end;
def normalize_checks: [(.statusCheckRollup // [])[] | {name: (.name // .context), status: (.status // "COMPLETED"), conclusion: (.conclusion // .state)}];
def passed($c): $c.status == "COMPLETED" and ($c.conclusion | IN("SUCCESS","SKIPPED","NEUTRAL"));
# Input: a list of {name, status, conclusion}. Output: one REFUSE line per bad required check.
def check_problems($mode):
  . as $checks
  | required($mode)[] as $n
  | ([$checks[] | select(.name == $n or (.name | startswith($n + " ")))]) as $m
  | if ($m | length) == 0 then "REFUSE: required check \($n) is missing"
    elif ($m | all(passed(.)) | not) then "REFUSE: required check \($n) is not green"
    else empty end;
