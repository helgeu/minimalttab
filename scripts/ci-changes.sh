#!/usr/bin/env bash
# Usage: ci-changes.sh < files   (one changed path per line)
# Decide whether the macOS `check` job of ci.yml must run for a pull request.
# Exit 0: run it (a Swift, project or build file changed, or the list is empty).
# Exit 1: skip it (every changed file is docs, tooling or another file that the Mac job does not read).
# The scripts in the list are the ones that scripts/check.sh --swift and the Mac job steps run.
set -euo pipefail

files=0
while IFS= read -r f; do
  [ -n "$f" ] || continue
  files=$((files + 1))
  case "$f" in
    minimalttab/* | minimalttabTests/* | mtte2e/* | mttFixture/* | Config/* | *.swift | *.xcconfig | \
      project.yml | .swift-format | Package.resolved | */Package.resolved | \
      .github/workflows/ci.yml | scripts/ci-changes.sh | \
      scripts/check.sh | scripts/lib.sh | scripts/gen.sh | scripts/build.sh | scripts/build-harness.sh | \
      scripts/test.sh | scripts/format.sh | scripts/warning-gate.sh | scripts/install-xcodegen.sh)
      echo "ci-changes: the Mac check must run ($f)"
      exit 0
      ;;
  esac
done
if [ "$files" -eq 0 ]; then
  echo "ci-changes: no changed file known; the Mac check must run"
  exit 0
fi
echo "ci-changes: no Swift or build file changed; the Mac check can be skipped"
exit 1
