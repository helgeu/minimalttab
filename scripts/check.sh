#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"

current_step="startup"
step() { current_step="$*"; echo "==> $*"; }

finish() {
  local code=$?
  local sha line
  sha="$(git rev-parse --short=7 HEAD 2>/dev/null || echo unknown)"
  if [ "$code" -eq 0 ]; then line="CHECK: PASS $sha"; else line="CHECK: FAIL $current_step $sha"; fi
  echo "$line" >"$(git rev-parse --absolute-git-dir)/check-result" || true
  echo "$line"
}
trap finish EXIT

shell_files() {
  git ls-files 'scripts/*.sh' '.githooks/*'
}

lint_shell() {
  shell_files | xargs shellcheck -x
}

mode="${1:-all}"
case "$mode" in
  all | --swift | --lint) ;;
  *) echo "usage: check.sh [--swift|--lint]" >&2; exit 2 ;;
esac

if [[ "$mode" != "--lint" ]]; then
  step "generate project"
  scripts/gen.sh
  step "format check"
  scripts/format.sh --check
  step "build"
  scripts/build.sh
  step "build harness"
  scripts/build-harness.sh
  step "test"
  scripts/test.sh
fi
if [[ "$mode" != "--swift" ]]; then
  step "guards"
  scripts/check-guards.sh
  step "gitleaks"
  gitleaks detect --no-banner --redact
  step "shellcheck"
  lint_shell
  step "script tests"
  for t in scripts/tests/*.test.sh; do
    [ -e "$t" ] || continue
    if [ "$t" = "scripts/tests/load.test.sh" ] && [ "${CI:-}" = "true" ]; then
      echo "load.test.sh skipped (local only)"
      continue
    fi
    "$t"
  done
  step "guard plugin tests"
  node --test .opencode/plugins/guards/rules.test.js
fi
