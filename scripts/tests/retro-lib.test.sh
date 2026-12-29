#!/usr/bin/env bash
# Tests for scripts/retro-lib.sh and the role-trailer check. Run: scripts/tests/retro-lib.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/retro-lib.sh
source "$HERE/../retro-lib.sh"
# shellcheck source=.githooks/lib.sh
source "$HERE/../../.githooks/lib.sh"

fails=0
ok() { if "$@"; then :; else echo "FAIL: $*" >&2; fails=$((fails + 1)); fi; }
no() { if "$@"; then echo "FAIL (expected false): $*" >&2; fails=$((fails + 1)); fi; }
eq() { [ "$1" = "$2" ] || { echo "FAIL: expected '$2', got '$1'" >&2; fails=$((fails + 1)); }; }

ok is_nothing ""
ok is_nothing "Nothing."
ok is_nothing " none "
ok is_nothing "-"
no is_nothing "the hook failed"

ok step_check_empty nothing "" None
no step_check_empty nothing "slow CI" nothing

plain='[{"id":"mtt-x.1","title":"Add thing","labels":["adopted"],"dependencies":[{"id":"mtt-x","dependency_type":"parent-child"},{"id":"mtt-x.0","dependency_type":"blocks"}]}]'
incident='[{"id":"mtt-x.2","title":"Incident: lost file","labels":["process"],"dependencies":[]}]'
incident_unlabelled='[{"id":"mtt-x.3","title":"Incident: lost file","labels":[]}]'
eq "$(issue_parent "$plain")" "mtt-x"
eq "$(issue_parent "$incident")" "mtt-x.2"
eq "$(issue_title "$plain")" "Add thing"
no issue_requires_retro "$plain"
ok issue_requires_retro "$incident"
no issue_requires_retro "$incident_unlabelled"

entry="$(format_step_check 2026-12-29 mtt-x.1 "Add thing" "CI broke" nothing "" "docs/retros/a.md")"
expected=$'\n## 2026-12-29 mtt-x.1: Add thing\n- Went wrong: CI broke\n- Slowed us: nothing\n- Change: nothing\n- Retro: docs/retros/a.md'
eq "$entry" "$expected"
eq "$(retro_file_header mtt-x | head -1)" "# Step checks: mtt-x"

msg="$(mktemp)"
trap 'rm -f "$msg"' EXIT
for role in implementer reviewer merger retro planner orchestrator; do
  printf 'fix: a\n\nWhy.\n\nAgent-Role: %s\n' "$role" >"$msg"
  ok has_role_trailer "$msg"
done
printf 'fix: a\n\nWhy.\n' >"$msg"
no has_role_trailer "$msg"
printf 'fix: a\n\nAgent-Role: owner\n' >"$msg"
no has_role_trailer "$msg"
printf 'fix: a\n\nAgent-Role: implementer\n# Agent-Role: x\n' >"$msg"
ok has_role_trailer "$msg"
printf 'fix: a\n\n# Agent-Role: implementer\n' >"$msg"
no has_role_trailer "$msg"

if [ "$fails" -gt 0 ]; then echo "$fails test(s) failed" >&2; exit 1; fi
echo "retro-lib tests: ok"
