#!/usr/bin/env bash
# Tests for ci-changes.sh. Run: scripts/tests/ci-changes.test.sh
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/../.."

failed=0
# expect <name> <0|1> <files...>
expect() {
  local name="$1" want="$2" rc=0
  shift 2
  printf '%s\n' "$@" | scripts/ci-changes.sh >/dev/null 2>&1 || rc=$?
  if [ "$rc" = "$want" ]; then echo "ok   $name"; else echo "FAIL $name (rc=$rc)"; failed=1; fi
}

expect "docs only" 1 docs/PLAN.md README.md
expect "scripts the Mac job does not run" 1 scripts/merge.sh scripts/tests/merge.test.sh scripts/README.md
expect "hooks, agents, opencode, beads" 1 .githooks/pre-push .agents/skills/x/SKILL.md .opencode/a.json .beads/issues.jsonl
expect "workflows other than ci.yml" 1 .github/workflows/pr-title.yml .github/workflows/release.yml .github/merge-mode
expect "Local.xcconfig.example" 1 Local.xcconfig.example
expect "app Swift file" 0 minimalttab/Core/Thing.swift
expect "test file" 0 minimalttabTests/ThingTests.swift
expect "e2e helper and fixture" 0 mtte2e/KeySpec.swift
expect "fixture app" 0 mttFixture/main.swift
expect "resource in the app folder" 0 minimalttab/Assets.xcassets/Contents.json
expect "project.yml" 0 project.yml
expect "xcconfig in Config" 0 Config/Base.xcconfig
expect "xcconfig elsewhere" 0 tools/Other.xcconfig
expect "swift-format config" 0 .swift-format
expect "Swift file outside the app folders" 0 tools/x.swift
expect "Package.resolved" 0 minimalttab.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved
expect "Package.swift" 0 Package.swift
expect "ci.yml" 0 .github/workflows/ci.yml
expect "the filter script itself" 0 scripts/ci-changes.sh
expect "check.sh" 0 scripts/check.sh
expect "build scripts" 0 scripts/lib.sh scripts/gen.sh scripts/build.sh scripts/build-harness.sh scripts/test.sh scripts/format.sh scripts/warning-gate.sh scripts/install-xcodegen.sh
expect "docs and one Swift file" 0 docs/a.md minimalttab/App.swift
expect "Swift file last in a long list" 0 docs/a.md scripts/merge.sh README.md minimalttab/App.swift
expect "no files (fail safe)" 0
expect "blank lines only (fail safe)" 0 "" ""

# A long list with a Swift path first: the script must read all of stdin, so the writer gets no SIGPIPE (141).
big_list() {
  awk 'BEGIN { print "minimalttab/A.swift"; for (i = 0; i < 3500; i++) print "docs/some/long/path/number-" i "-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md" }'
}
rc=0
big_list | scripts/ci-changes.sh >/dev/null 2>&1 || rc=$?
if [ "$rc" = 0 ]; then echo "ok   3500 paths, Swift first: run, no SIGPIPE in the pipeline"; else echo "FAIL 3500 paths, Swift first (pipeline status $rc)"; failed=1; fi
rc=0
big_list | tail -n +2 | scripts/ci-changes.sh >/dev/null 2>&1 || rc=$?
if [ "$rc" = 1 ]; then echo "ok   3500 docs paths: skip (1)"; else echo "FAIL 3500 docs paths (status $rc)"; failed=1; fi

# shellcheck disable=SC2016 # the sed pattern holds the literal text $mode
# Drift check: each script that the Mac job runs (check.sh --swift block, ci.yml `check` job, and the
# scripts those call) must make the filter answer "run".
used="$(
  {
    sed -n '/^if \[\[ "\$mode" != "--lint" \]\]/,/^fi$/p' scripts/check.sh
    sed -n '/^  check:/,/^  version:/p' .github/workflows/ci.yml
    cat scripts/gen.sh scripts/build.sh scripts/build-harness.sh scripts/test.sh scripts/format.sh
  } | grep -o 'scripts/[a-z0-9-]*\.sh' | sort -u
)"
used="$(printf '%s\nscripts/check.sh\nscripts/lib.sh\n' "$used" | sort -u)"
while IFS= read -r s; do
  rc=0
  printf '%s\n' "$s" | scripts/ci-changes.sh >/dev/null 2>&1 || rc=$?
  if [ "$rc" = 0 ]; then echo "ok   Mac job script $s is in the filter"; else echo "FAIL Mac job script $s is not in the filter"; failed=1; fi
done <<<"$used"
exit "$failed"
