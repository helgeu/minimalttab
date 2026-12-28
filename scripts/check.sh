#!/usr/bin/env bash
set -euo pipefail
# shellcheck source=scripts/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib.sh"

cd "$ROOT"

shell_files() {
  git ls-files 'scripts/*.sh' '.githooks/*'
}

lint_shell() {
  shell_files | xargs shellcheck -x
}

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
step "guards"
scripts/check-guards.sh
step "gitleaks"
gitleaks detect --no-banner --redact
step "shellcheck"
lint_shell
echo "OK: all checks passed"
