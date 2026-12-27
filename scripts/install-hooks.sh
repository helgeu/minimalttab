#!/usr/bin/env bash
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath .githooks
chmod +x .githooks/* scripts/*.sh

if ! command -v gitleaks >/dev/null 2>&1; then
  echo "error: gitleaks is not installed. Install it with the nix setup." >&2
  exit 1
fi
echo "Hooks installed (core.hooksPath=.githooks)."
