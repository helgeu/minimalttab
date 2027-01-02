# Review header parsing and author check. Shared by merge.sh and resume.sh (jq -L scripts; include "review";).
# A review comment starts with: ## Review: <name> @ <sha7> — <VERDICT>
def first_line: (.body | split("\n") | .[0] | sub("\\r$"; ""));
def is_review: first_line | test("^## Review: ");
def sha7: (first_line | capture("^## Review: \\S+ @ (?<s>[0-9a-f]{7}) — (APPROVE|CHANGES REQUESTED)$") | .s) // "";
def verdict_ok: first_line | test("^## Review: \\S+ @ [0-9a-f]{7} — APPROVE$");
def verdict: (first_line | capture("— (?<v>APPROVE|CHANGES REQUESTED)$") | .v) // "UNKNOWN";
# Author of a comment or PR: gh prints {login} (an object); the merge gate state holds the login string.
def login: (.author | if type == "object" then .login else . end) // "";
# True when the author is in the allowed list (a JSON array of logins). An empty login never matches.
def by($allowed): login as $l | $l != "" and ($allowed | index($l) != null);
