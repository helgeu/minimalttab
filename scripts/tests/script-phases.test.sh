#!/usr/bin/env bash
# Fail when a script phase in project.yml lacks "showEnvVars: false". Xcode prints the whole build environment (signing identity, certificate hashes) of a script phase into the log.
# Every list item under preBuildScripts, postCompileScripts, postBuildScripts, buildScripts and preScripts is a phase, whatever its first key.
# Run: scripts/tests/script-phases.test.sh [project.yml]   (no argument: self-test, then check project.yml)
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Print one line per phase without "showEnvVars: false" as a key of the phase itself.
find_bad() {
  awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    function flush() { if (inphase && !ok) print "script phase starting at line " start; inphase = 0 }
    {
      line = $0
      if (line ~ /^[ \t]*(#.*)?$/) next
      ind = indent(line)
    }
    insec && iind >= 0 && ind < iind { flush(); insec = 0 }
    insec && iind < 0 && ind <= sind && line !~ /^ *- / { flush(); insec = 0 }
    insec && iind >= 0 && ind == iind && line !~ /^ *- / { flush(); insec = 0 }
    /^ *(preBuildScripts|postCompileScripts|postBuildScripts|buildScripts|preScripts):/ { flush(); insec = 1; sind = ind; iind = -1; next }
    insec && iind < 0 && line ~ /^ *- / { iind = ind }
    insec && ind == iind && line ~ /^ *- / {
      flush(); inphase = 1; ok = 0; start = NR
      if (line ~ /^ *- +showEnvVars: *false *(#.*)?$/) ok = 1
      next
    }
    insec && inphase && ind == iind + 2 && line ~ /^ *showEnvVars: *false *(#.*)?$/ { ok = 1 }
    END { flush() }
  ' "$1"
}

check_file() {
  local bad
  bad="$(find_bad "$1")"
  if [ -n "$bad" ]; then
    echo "FAIL: $1 has script phases without 'showEnvVars: false':" >&2
    printf '%s\n' "$bad" >&2
    return 1
  fi
}

if [ "$#" -eq 0 ]; then
  TMP="$(mktemp -d "${TMPDIR:-/tmp}/script-phases-test.XXXXXX")"
  trap 'rm -rf "$TMP"' EXIT
  fails=0
  # case <name> <0|1> <yaml>: want = exit status of check_file
  case_() {
    local name="$1" want="$2" rc=0
    printf '%s\n' "$3" >"$TMP/p.yml"
    check_file "$TMP/p.yml" >/dev/null 2>&1 || rc=$?
    if [ "$rc" != "$want" ]; then
      echo "FAIL: $name (rc=$rc, want $want)" >&2
      fails=$((fails + 1))
    fi
  }
  for sec in preBuildScripts postCompileScripts postBuildScripts buildScripts; do
    case_ "$sec: name first, with showEnvVars" 0 $'targets:\n  app:\n    '"$sec"$':\n      - name: a\n        script: echo\n        showEnvVars: false\n    info:\n      path: x'
    case_ "$sec: name first, without" 1 $'targets:\n  app:\n    '"$sec"$':\n      - name: a\n        script: echo\n    info:\n      path: x'
    case_ "$sec: script first, with showEnvVars" 0 $'targets:\n  app:\n    '"$sec"$':\n      - script: echo\n        showEnvVars: false\n    info:\n      path: x'
    case_ "$sec: script first, without" 1 $'targets:\n  app:\n    '"$sec"$':\n      - script: echo\n        basedOnDependencyAnalysis: false\n    info:\n      path: x'
    case_ "$sec: path first, without" 1 $'targets:\n  app:\n    '"$sec"$':\n      - path: run.sh\n        name: a'
  done
  case_ "showEnvVars true fails" 1 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        script: echo\n        showEnvVars: true'
  case_ "showEnvVars first key" 0 $'targets:\n  app:\n    postBuildScripts:\n      - showEnvVars: false\n        script: echo'
  case_ "showEnvVars with a comment" 0 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        showEnvVars: false # no env dump'
  case_ "showEnvVars only inside the script text fails" 1 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        script: |\n          echo\n          showEnvVars: false'
  case_ "second phase without fails" 1 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        showEnvVars: false\n      - script: echo'
  case_ "first phase without fails" 1 $'targets:\n  app:\n    postBuildScripts:\n      - script: echo\n      - name: b\n        showEnvVars: false'
  case_ "two phases with both pass" 0 $'targets:\n  app:\n    postBuildScripts:\n      - script: echo\n        showEnvVars: false\n      - name: b\n        showEnvVars: false'
  case_ "script text with a dash line stays one phase" 0 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        script: |\n          - name: fake\n        showEnvVars: false'
  case_ "list at the key indent" 1 $'targets:\n  app:\n    postBuildScripts:\n    - script: echo\n    info:\n      path: x'
  case_ "list at the key indent with showEnvVars" 0 $'targets:\n  app:\n    postBuildScripts:\n    - script: echo\n      showEnvVars: false\n    info:\n      path: x'
  case_ "a list at the key indent ends at the next key" 0 $'targets:\n  app:\n    postBuildScripts:\n    - script: echo\n      showEnvVars: false\n    dependencies:\n    - package: Sparkle'
  case_ "other lists are not phases" 0 $'targets:\n  app:\n    dependencies:\n      - package: Sparkle\n    sources:\n      - path: x'
  case_ "list after the section is not a phase" 0 $'targets:\n  app:\n    postBuildScripts:\n      - name: a\n        showEnvVars: false\n    dependencies:\n      - package: Sparkle'
  case_ "no phases" 0 $'name: x'
  case_ "phase in a second target fails" 1 $'targets:\n  a:\n    postBuildScripts:\n      - name: a\n        showEnvVars: false\n  b:\n    preBuildScripts:\n      - script: echo'
  if [ "$fails" -ne 0 ]; then exit 1; fi
  check_file "$HERE/../../project.yml"
else
  check_file "$1"
fi
echo "script phases ok"
