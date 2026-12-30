#!/usr/bin/env bash
# Fail when a script phase in project.yml lacks "showEnvVars: false". Xcode prints the whole build environment (signing identity, certificate hashes) of a script phase into the log. Run: scripts/tests/script-phases.test.sh [project.yml]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
FILE="${1:-$HERE/../../project.yml}"

bad="$(awk '
  function flush() { if (inphase && !ok) print "script phase starting at line " start; inphase = 0 }
  /^ *(preBuildScripts|postCompileScripts|postBuildScripts|preScripts):/ { flush(); insec = 1; next }
  insec && /^ *- name:/ { flush(); inphase = 1; ok = 0; start = NR; next }
  insec && /^ *showEnvVars: false *$/ { ok = 1; next }
  insec && /^    [a-zA-Z]/ { flush(); insec = 0 }
  END { flush() }
' "$FILE")"
if [ -n "$bad" ]; then
  echo "FAIL: $FILE has script phases without 'showEnvVars: false':" >&2
  printf '%s\n' "$bad" >&2
  exit 1
fi
echo "script phases ok"
