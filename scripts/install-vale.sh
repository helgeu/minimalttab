#!/usr/bin/env bash
# Install the pinned Vale release for CI: download, check SHA-256, then unpack.
# Usage: scripts/install-vale.sh   (needs RUNNER_TEMP, GITHUB_PATH and GH_TOKEN)
# Why: one place for the version and the hash. The hash is the SHA-256 of the Linux tarball,
# cross-checked with the asset "digest" of the GitHub release API.
# To update: change both values together, then check that `gh release view <tag> -R errata-ai/vale --json assets`
# shows the same digest.
set -euo pipefail
VALE_VERSION=3.30.0
VALE_SHA256=7405d6da97dc2484650a96fefad003f844ff968def2d7a816e6953f001ab4819

asset="vale_${VALE_VERSION}_Linux_64-bit.tar.gz"
mkdir -p "$RUNNER_TEMP/bin"
gh release download "v$VALE_VERSION" -R errata-ai/vale -p "$asset" -D "$RUNNER_TEMP"
echo "$VALE_SHA256  $RUNNER_TEMP/$asset" | sha256sum -c -
tar -xzf "$RUNNER_TEMP/$asset" -C "$RUNNER_TEMP/bin" vale
echo "$RUNNER_TEMP/bin" >> "$GITHUB_PATH"
