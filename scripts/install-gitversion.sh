#!/usr/bin/env bash
# Install the pinned GitVersion release for CI: download, check SHA-256, then unpack.
# Usage: scripts/install-gitversion.sh   (needs RUNNER_TEMP, GITHUB_PATH and GH_TOKEN)
# Why: the gittools setup action installs GitVersion by version range and has no checksum input.
# The hashes are the SHA-256 of the release assets, equal to the asset "digest" of
# `gh api repos/GitTools/GitVersion/releases/tags/<version>`.
# To update: change the version and all hashes together, then compare with that digest.
set -euo pipefail
GITVERSION_VERSION=7.0.2

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64) platform=osx-arm64; sha=d6b460701a0c5205527450f940a8d2b40aac84c9bfab7104458674a7b1460e87 ;;
  Darwin-x86_64) platform=osx-x64; sha=8d30c0406430aa8deed6f9f99cb2be869aa67c140105899e82f2d8cd681b5d2a ;;
  Linux-x86_64) platform=linux-x64; sha=5daa10b4c58f18f26d85e3c35435b926f180f60feb910d4cf59993231135044b ;;
  Linux-aarch64) platform=linux-arm64; sha=a35aa943cc18971f71793c122d2498ceffadb3093ff4075dc520482ec55e4644 ;;
  *) echo "error: no pinned GitVersion for $(uname -s)-$(uname -m)" >&2; exit 1 ;;
esac

asset="gitversion-$platform-$GITVERSION_VERSION.tar.gz"
mkdir -p "$RUNNER_TEMP/bin"
gh release download "$GITVERSION_VERSION" -R GitTools/GitVersion -p "$asset" -D "$RUNNER_TEMP"
echo "$sha  $RUNNER_TEMP/$asset" | shasum -a 256 -c -
tar -xzf "$RUNNER_TEMP/$asset" -C "$RUNNER_TEMP/bin"
echo "$RUNNER_TEMP/bin" >> "$GITHUB_PATH"
