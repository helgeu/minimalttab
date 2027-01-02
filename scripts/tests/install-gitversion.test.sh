#!/usr/bin/env bash
# Tests for scripts/install-gitversion.sh with a stubbed `gh` (no network): a matching archive
# installs and joins the PATH file; an archive with another hash fails before it unpacks.
# Run: scripts/tests/install-gitversion.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../install-gitversion.sh"
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

T="$(mktemp -d "${TMPDIR:-/tmp}/install-gitversion.XXXXXX")"
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/stub" "$T/src"
printf '#!/bin/sh\necho stub-gitversion\n' > "$T/src/gitversion"
chmod +x "$T/src/gitversion"
tar -czf "$T/good.tar.gz" -C "$T/src" gitversion
# The stub copies $GV_ARCHIVE to the -D folder under the -p asset name.
cat > "$T/stub/gh" <<'STUB'
#!/bin/sh
while [ $# -gt 0 ]; do
  case "$1" in -p) asset="$2" ;; -D) dir="$2" ;; esac
  shift
done
cp "$GV_ARCHIVE" "$dir/$asset"
STUB
chmod +x "$T/stub/gh"
# The real hash of the test archive replaces every pinned hash in a copy of the script.
good_sha="$(shasum -a 256 "$T/good.tar.gz" | cut -d' ' -f1)"

run() { # $1 archive, $2 script; prints exit code
  rm -rf "$T/run"; mkdir -p "$T/run"; : > "$T/run/path"
  set +e
  PATH="$T/stub:$PATH" RUNNER_TEMP="$T/run" GITHUB_PATH="$T/run/path" GV_ARCHIVE="$1" "$2" > "$T/run/out" 2>&1
  RC=$?
  set -e
}

sed -E "s/sha=[0-9a-f]{64}/sha=$good_sha/" "$SCRIPT" > "$T/patched.sh"; chmod +x "$T/patched.sh"
run "$T/good.tar.gz" "$T/patched.sh"
[ "$RC" -eq 0 ] || fail "a matching hash must install (exit $RC): $(cat "$T/run/out")"
[ -x "$T/run/bin/gitversion" ] || fail "the binary must be unpacked into RUNNER_TEMP/bin"
grep -qF "$T/run/bin" "$T/run/path" || fail "RUNNER_TEMP/bin must be added to GITHUB_PATH"

printf '#!/bin/sh\necho evil\n' > "$T/src/gitversion"
tar -czf "$T/bad.tar.gz" -C "$T/src" gitversion
run "$T/bad.tar.gz" "$T/patched.sh"
[ "$RC" -ne 0 ] || fail "a wrong hash must fail"
[ ! -e "$T/run/bin/gitversion" ] || fail "a wrong hash must not unpack"

run "$T/good.tar.gz" "$SCRIPT"
[ "$RC" -ne 0 ] || fail "the archive must not match the pinned hash of the real script"

[ "$fails" -eq 0 ] && echo "install-gitversion ok"
exit "$fails"
