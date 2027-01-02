#!/usr/bin/env bash
# Install the pinned XcodeGen release for CI: download, check SHA-256, then unpack.
# Usage: scripts/install-xcodegen.sh   (needs RUNNER_TEMP, GITHUB_PATH and GH_TOKEN)
# Why: one place for the version and the hash. XcodeGen publishes no checksums file, so the hash
# is the SHA-256 of xcodegen.zip, cross-checked with the asset "digest" of the GitHub release API.
# To update: change both values together, then check that `gh api repos/yonaskolb/XcodeGen/releases/tags/<version>`
# shows the same digest.
set -euo pipefail
XCODEGEN_VERSION=2.44.1
XCODEGEN_SHA256=a2e905fb68446e9bb4008cdfe2e13e3f176d0cbcca828b71770f8e53fca91b73

mkdir -p "$RUNNER_TEMP/bin"
gh release download "$XCODEGEN_VERSION" -R yonaskolb/XcodeGen -p xcodegen.zip -D "$RUNNER_TEMP"
echo "$XCODEGEN_SHA256  $RUNNER_TEMP/xcodegen.zip" | shasum -a 256 -c -
unzip -q "$RUNNER_TEMP/xcodegen.zip" -d "$RUNNER_TEMP/xcodegen"
cp -R "$RUNNER_TEMP/xcodegen/xcodegen/bin/." "$RUNNER_TEMP/bin/"
cp -R "$RUNNER_TEMP/xcodegen/xcodegen/share" "$RUNNER_TEMP/share"
echo "$RUNNER_TEMP/bin" >> "$GITHUB_PATH"
