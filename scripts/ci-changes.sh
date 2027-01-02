#!/usr/bin/env bash
# Usage: ci-changes.sh < files   (one changed path per line)
# Decide whether the macOS `check` job of ci.yml must run for a pull request.
# Exit 0: run it (a Swift, project or build file changed, or the list is empty).
# Exit 1: skip it (every changed file is docs, tooling or another file that the Mac job does not read).
# Exit 1 is the only skip answer. The caller must treat every other status as "run".
# The scripts in the list are the ones that scripts/check.sh --swift and the Mac job steps run.
set -euo pipefail

# Read all of stdin, also after the first match: an early exit would give the writer of the pipe a
# SIGPIPE (status 141) when the list is bigger than the pipe buffer.
files=0
hit=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  files=$((files + 1))
  [ -z "$hit" ] || continue
  case "$f" in
    minimalttab/* | minimalttabTests/* | mtte2e/* | mttFixture/* | Config/* | *.swift | *.xcconfig | \
      project.yml | .swift-format | Package.resolved | */Package.resolved | \
      .github/workflows/ci.yml | scripts/ci-changes.sh | \
      scripts/check.sh | scripts/lib.sh | scripts/gen.sh | scripts/build.sh | scripts/build-harness.sh | \
      scripts/test.sh | scripts/format.sh | scripts/warning-gate.sh | scripts/install-xcodegen.sh)
      hit="$f"
      ;;
  esac
done
if [ -n "$hit" ]; then
  echo "ci-changes: the Mac check must run ($hit)"
  exit 0
fi
if [ "$files" -eq 0 ]; then
  echo "ci-changes: no changed file known; the Mac check must run"
  exit 0
fi
echo "ci-changes: no Swift or build file changed; the Mac check can be skipped"
exit 1
