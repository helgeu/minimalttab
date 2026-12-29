#!/usr/bin/env bash
# Tests for pr-title-scope.sh. Run: scripts/tests/pr-title-scope.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

failed=0
# expect <name> <0|1> <title> <files...>
expect() {
  local name="$1" want="$2" title="$3" rc=0
  shift 3
  printf '%s\n' "$@" | scripts/pr-title-scope.sh "$title" >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $name"; else echo "FAIL $name (rc=$rc)"; failed=1; fi
}

expect "feat, only scripts" 1 "feat(hooks): add x" scripts/a.sh .githooks/pre-push
expect "fix, only docs and README" 1 "fix: typo" docs/PLAN.md README.md
expect "breaking build" 1 "build(ci)!: change" .github/workflows/ci.yml
expect "feat in .opencode and .agents" 1 "feat: x" .opencode/a.json .agents/skills/x/SKILL.md
expect "build, only scripts" 0 "build(scripts): x" scripts/a.sh
expect "chore, only docs" 0 "chore: x" docs/a.md
expect "feat, with Swift source" 0 "feat: x" scripts/a.sh Sources/App/a.swift
expect "fix, with project.yml" 0 "fix: x" docs/a.md project.yml
expect "feat, nested md outside allowed dirs" 0 "feat: x" Sources/README.md
expect "feat, no files" 0 "feat: x"
expect "feat, rename from product code into scripts" 0 "feat: x" scripts/a.sh Sources/App/a.swift
expect "no conventional type" 0 "Update stuff" scripts/a.sh
exit "$failed"
