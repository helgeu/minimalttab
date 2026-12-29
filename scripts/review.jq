# Review header parsing. Shared by merge.sh and resume.sh (jq -L scripts; include "review";).
# A review comment starts with: ## Review: <name> @ <sha7> — <VERDICT>
def first_line: (.body | split("\n") | .[0] | sub("\\r$"; ""));
def is_review: first_line | test("^## Review: ");
def sha7: (first_line | capture("^## Review: \\S+ @ (?<s>[0-9a-f]{7}) — (APPROVE|CHANGES REQUESTED)$") | .s) // "";
def verdict_ok: first_line | test("^## Review: \\S+ @ [0-9a-f]{7} — APPROVE$");
def verdict: (first_line | capture("— (?<v>APPROVE|CHANGES REQUESTED)$") | .v) // "UNKNOWN";
