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

ok is_bot_author "dependabot[bot]" "x@example.com"
ok is_bot_author "Someone" "49699333+dependabot[bot]@users.noreply.github.com"
ok is_bot_author "github-actions[bot]" "github-actions[bot]@users.noreply.github.com"
no is_bot_author "Helge" "helge@example.com"
no is_bot_author "bot-lover" "bot@example.com"

msg="$(mktemp)"
trap 'rm -f "$msg"' EXIT
for role in implementer reviewer merger retro planner orchestrator owner; do
  printf 'fix: a\n\nWhy.\n\nAgent-Role: %s\n' "$role" >"$msg"
  ok has_role_trailer "$msg"
done
printf 'fix: a\n\nWhy.\n' >"$msg"
no has_role_trailer "$msg"
printf 'fix: a\n\nAgent-Role: janitor\n' >"$msg"
no has_role_trailer "$msg"
printf 'fix: a\n\nAgent-Role: implementer\n# Agent-Role: x\n' >"$msg"
ok has_role_trailer "$msg"
printf 'fix: a\n\n# Agent-Role: implementer\n' >"$msg"
no has_role_trailer "$msg"

ok retro_path_ok docs/retros/a.md
no retro_path_ok docs/retros/
no retro_path_ok /docs/retros/a.md
no retro_path_ok docs/retros/../../x.md
no retro_path_ok README.md
printf 'x mtt-x.2 y\n' >"$msg"
ok retro_links_id "$msg" mtt-x.2
no retro_links_id "$msg" mtt-x.9
no retro_links_id "$msg.missing" mtt-x.2

# close.sh refusals, with a fake bd that prints a fixture
fake="$(mktemp -d)"
trap 'rm -rf "$fake"; rm -f "$msg"' EXIT
printf '#!/bin/sh\ncat "%s/issue.json"\n' "$fake" >"$fake/bd"
chmod +x "$fake/bd"
printf '%s' "$incident" >"$fake/issue.json"
close() { PATH="$fake:$PATH" "$HERE/../close.sh" mtt-x.2 --reason r --went-wrong a --slowed nothing --change nothing --dry-run "$@" 2>&1; }
out="$(close || true)"
[[ "$out" == *"incident issue"* ]] || { echo "FAIL: no --retro was accepted: $out" >&2; fails=$((fails + 1)); }
out="$(close --retro https://example.com/x || true)"
[[ "$out" == *"must be a path under docs/retros/"* ]] || { echo "FAIL: URL accepted: $out" >&2; fails=$((fails + 1)); }
out="$(close --retro docs/retros/no-such-file-for-test.md || true)"
[[ "$out" == *"does not exist"* ]] || { echo "FAIL: missing file accepted: $out" >&2; fails=$((fails + 1)); }
out="$(close --retro docs/retros/2026-12-28.md || true)"
[[ "$out" == *"does not exist"* ]] || { echo "FAIL: file without the id accepted: $out" >&2; fails=$((fails + 1)); }
printf '%s' "$plain" >"$fake/issue.json"
out="$(PATH="$fake:$PATH" "$HERE/../close.sh" mtt-x.1 --reason r --went-wrong a --slowed nothing --change nothing --dry-run 2>&1)"
[[ "$out" == *"commit"*"Agent-Role: orchestrator"* && "$out" == *"gh pr create --draft"*"docs: step checks for mtt-x"* ]] ||
  { echo "FAIL: dry run lacks git/gh commands: $out" >&2; fails=$((fails + 1)); }

if [ "$fails" -gt 0 ]; then echo "$fails test(s) failed" >&2; exit 1; fi
echo "retro-lib tests: ok"
