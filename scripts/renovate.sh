#!/usr/bin/env bash
# Show the pending dependency updates (GitHub Actions) with Renovate. DRY RUN ONLY.
# Usage: scripts/renovate.sh [extra renovate arguments]
#
# - Mode: `--platform=local`. Renovate reads the working tree, writes nothing, opens no
#   branch or PR, and needs no token. The Renovate GitHub App is not installed (owner, 2027-01-02).
# - Config: `.github/renovate.json` (`minimumReleaseAge` 7 days, Actions pinned by digest).
#   The local platform does not read it from the repo, so the script passes it as the
#   config file of Renovate (`RENOVATE_CONFIG_FILE`).
# - Tool: `renovate` from PATH when it exists, else `nix shell nixpkgs#renovate` (the
#   registry nixpkgs; no pin; the first run downloads it). Neither: exit 1 (fail closed).
# - Output: the update report of Renovate (debug log, filtered). Apply an update by hand
#   in a normal PR. No CI job and no secrets.
# - Limit: the script sets no token. Without one, Renovate lists the dependencies but skips
#   the update lookup for GitHub-hosted ones ("github-token-required"). To see the updates,
#   export a read-only `GITHUB_COM_TOKEN` in your own shell before you run the script.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"

if command -v renovate >/dev/null 2>&1; then
  runner=(renovate)
elif command -v nix >/dev/null 2>&1; then
  runner=(nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#renovate -c renovate)
else
  echo "renovate: neither 'renovate' nor 'nix' is installed. Install nix with the nix setup (~/git/github/setup/nix)." >&2
  exit 1
fi

RENOVATE_CONFIG_FILE="$PWD/.github/renovate.json" LOG_LEVEL="${LOG_LEVEL:-info}" \
  "${runner[@]}" --platform=local --onboarding=false --require-config=optional "$@"
