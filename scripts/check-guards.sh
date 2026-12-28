#!/usr/bin/env bash
# Fail when a script stops a process outside terminate_pid in scripts/lib.sh.
# Usage: check-guards.sh [file...]   (default: all tracked scripts and hooks)
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

if [ "$#" -gt 0 ]; then
  files=("$@")
else
  files=()
  while IFS= read -r f; do files+=("$f"); done < <(git ls-files 'scripts/*.sh' '.githooks/*')
fi

pattern='(^|[^[:alnum:]_.-])(kill|pkill|killall)([^[:alnum:]_-]|$)'
fail=0
for f in "${files[@]}"; do
  [ "$(basename "$f")" = "check-guards.sh" ] && continue
  while IFS=: read -r n line; do
    code="${line%%#*}"
    echo "$code" | grep -Eq "$pattern" || continue
    if [ "$(basename "$f")" = "lib.sh" ] && [ "$(dirname "$f")" = "scripts" ]; then
      case "$code" in
        *"kill -0"* | *"kill \"\$pid\""*) continue ;;
      esac
    fi
    echo "guard: $f:$n stops a process outside terminate_pid: $line" >&2
    fail=1
  done < <(grep -n '' "$f")
done
[ "$fail" = 0 ] || exit 1
echo "guards: ok"
