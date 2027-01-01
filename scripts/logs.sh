#!/usr/bin/env bash
set -euo pipefail

exec /usr/bin/log stream --level info --predicate 'subsystem == "io.github.helgeu.minimalttab"'
