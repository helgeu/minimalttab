#!/usr/bin/env bash
set -euo pipefail

echo "Reset: Accessibility permission (TCC service: Accessibility)"
tccutil reset Accessibility io.github.helgeu.minimalttab.dev
