#!/usr/bin/env bash
set -euo pipefail

exec log stream --level info --predicate 'subsystem == "io.github.helgeu.minimalttab"'
