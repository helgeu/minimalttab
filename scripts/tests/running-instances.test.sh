#!/usr/bin/env bash
# running_instances lists Debug builds only; release_instances lists the rest.
# Run: scripts/tests/running-instances.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export TMPDIR="${TMPDIR:-/tmp}"
# shellcheck source=scripts/lib.sh
source "$HERE/../lib.sh"

STUBS="$(mktemp -d)"
trap 'rm -rf "$STUBS"' EXIT
cat >"$STUBS/pgrep" <<'S'
#!/usr/bin/env bash
if [ "$2" = "MinimAltTab" ]; then echo 111; else echo 222; fi
S
cat >"$STUBS/ps" <<'S'
#!/usr/bin/env bash
case "$2" in
  111) echo "/Applications/MinimAltTab.app/Contents/MacOS/MinimAltTab" ;;
  222) echo "/x/build/Build/Products/Debug/MinimAltTab Dev.app/Contents/MacOS/MinimAltTab Dev" ;;
esac
S
chmod +x "$STUBS/pgrep" "$STUBS/ps"
PATH="$STUBS:$PATH"

fails=0
check() {
  if [ "$1" = "$2" ]; then echo "ok: $3"; else echo "FAIL: $3: expected '$2', got '$1'" >&2; fails=$((fails + 1)); fi
}
check "$(running_instances)" "222" "running_instances ignores the release"
check "$(release_instances)" "111" "release_instances lists the release"
check "$(require_no_foreign_instance 2>&1 || true)" "$(printf 'MinimAltTab pid 222 runs and was not started by this worktree.\nNot touching it. Ask its owner to quit it.')" "foreign Debug instance still refused"
[ "$fails" -eq 0 ]
