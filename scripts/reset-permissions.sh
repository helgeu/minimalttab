#!/usr/bin/env bash
set -euo pipefail

echo "Reset: Device Control and Data Access (TCC service: Accessibility)"
tccutil reset Accessibility io.github.helgeu.minimalttab.dev
