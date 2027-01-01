#!/usr/bin/env bash
# Test scripts/warning-gate.sh and the raw log of xcb. Run: scripts/tests/warning-gate.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../warning-gate.sh"
export TMPDIR="${TMPDIR:-/tmp}"
tmp="$(mktemp -d "$TMPDIR/warning-gate.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

fail() { echo "FAIL: $*" >&2; exit 1; }

R="$tmp/repo"
mkdir -p "$R"
log="$tmp/raw.log"

# Usage: gate <expected-exit> <message> [gate args...]; the log is $log.
gate() {
  local want="$1" msg="$2" code=0
  shift 2
  "$SCRIPT" --root "$R" "$@" "$log" >"$tmp/out" 2>&1 || code=$?
  [ "$code" -eq "$want" ] || fail "$msg (exit $code, want $want): $(cat "$tmp/out")"
}

: >"$log"
gate 0 "empty log passes"

for dir in minimalttab/Shell mtte2e mttFixture minimalttabTests; do
  printf '%s/%s/File.swift:23:47: warning: something\n' "$R" "$dir" >"$log"
  gate 1 "warning in $dir fails"
  grep -q "File.swift:23:47: warning: something" "$tmp/out" || fail "the warning line is not printed for $dir"
done

printf '%s/minimalttab/Shell/Telemetry/PanelObserver.swift:23:47: warning: capture of '"'windowServerCounts'"' with non-Sendable type '"'() -> [Int32 : Int]'"' in a '"'@Sendable'"' closure [#SendableClosureCaptures]\n' "$R" >"$log"
gate 1 "SendableClosureCaptures warning fails"

printf '%s/mtte2e/Capture.swift:37:21: warning: main actor-isolated class property '"'shared'"' can not be referenced from a nonisolated context\n' "$R" >"$log"
gate 1 "actor isolation warning fails"

printf '%s/build/SourcePackages/checkouts/Sparkle/Sources/SUUpdater.m:10:5: warning: deprecated\n' "$R" >"$log"
gate 0 "package warning passes"

printf '%s/build/Build/Intermediates.noindex/X/DerivedSources/a.swift:1:1: warning: generated\n' "$R" >"$log"
gate 0 "derived data warning passes"

printf '/Applications/Xcode.app/Contents/Developer/Toolchains/X.swift:1:1: warning: toolchain\n' >"$log"
gate 0 "warning outside the repo passes"

printf '%s2/minimalttab/File.swift:1:1: warning: sibling\n' "$R" >"$log"
gate 0 "warning in a sibling folder with the same prefix passes"

cat >"$log" <<'LOG'
warning: not stripping binary because it is signed or contains entitlements
--- xcodebuild: WARNING: Using the first of multiple matching destinations:
CoreSimulator is out of date. Current version (1051.17.7) is older than build version (1051.50.0).
2027-01-01 12:00:00.000 appintentsmetadataprocessor[123:456] warning: Metadata extraction skipped. No AppIntents.framework dependency found.
note: Using new build system
minimalttab/Shell/File.swift:1:1: warning: relative path is not ours to judge
LOG
gate 0 "tool noise and relative paths pass"

printf '%s/minimalttab/File.swift:1:1: error: boom\n' "$R" >"$log"
gate 0 "an error line is not a warning (the build itself fails)"

# Only real warnings fail: a warning text in the middle of a line does not.
printf 'see %s/minimalttab/File.swift:1:1: warning: quoted\n' "$R" >"$log"
gate 0 "warning text not at the start of the line passes"

# Several logs: one bad log fails the gate.
: >"$log"
printf '%s/mtte2e/X.swift:1:1: warning: second log\n' "$R" >"$tmp/second.log"
code=0
"$SCRIPT" --root "$R" "$log" "$tmp/second.log" >"$tmp/out" 2>&1 || code=$?
[ "$code" -eq 1 ] || fail "warning in the second log passes"

# A root that is a symlink: xcodebuild prints the physical path.
mkdir -p "$tmp/real"
ln -s "$tmp/real" "$tmp/link"
printf '%s/minimalttab/File.swift:1:1: warning: physical\n' "$(cd "$tmp/real" && pwd -P)" >"$log"
code=0
"$SCRIPT" --root "$tmp/link" "$log" >"$tmp/out" 2>&1 || code=$?
[ "$code" -eq 1 ] || fail "warning under the physical root passes"

# Bad usage never passes silently.
code=0
"$SCRIPT" --root "$R" "$tmp/missing.log" >"$tmp/out" 2>&1 || code=$?
[ "$code" -eq 2 ] || fail "missing log exits $code, want 2"
grep -q "no log file" "$tmp/out" || fail "missing log is not named"
code=0
"$SCRIPT" >/dev/null 2>&1 || code=$?
[ "$code" -eq 2 ] || fail "no arguments exit $code, want 2"

# The real repo: check.sh runs the gate on the raw log.
grep -q 'scripts/warning-gate.sh' "$HERE/../check.sh" || fail "check.sh does not run warning-gate.sh"

# xcb keeps the raw output in MTT_XCB_RAW_LOG, shows it, and keeps the exit code.
mkdir -p "$tmp/bin"
cat >"$tmp/bin/xcodebuild" <<'STUB'
#!/usr/bin/env bash
echo "/x/minimalttab/A.swift:1:1: warning: stub warning"
echo "stub stderr line" >&2
exit "${STUB_EXIT:-0}"
STUB
chmod +x "$tmp/bin/xcodebuild"
cat >"$tmp/bin/xcbeautify" <<'STUB'
#!/usr/bin/env bash
sed 's/^/BEAUTIFUL: /'
STUB
chmod +x "$tmp/bin/xcbeautify"
# Usage: run_xcb <PATH>; the output goes to stdout and stderr of the caller.
run_xcb() {
  # shellcheck source=scripts/lib.sh
  source "$HERE/../lib.sh"
  PATH="$1" xcb -project p build
}
export MTT_XCB_RAW_LOG="$tmp/xcb-raw.log"
: >"$MTT_XCB_RAW_LOG"
(run_xcb "$tmp/bin:$PATH" >"$tmp/xcb.out" 2>&1)
grep -q '^/x/minimalttab/A.swift:1:1: warning: stub warning$' "$MTT_XCB_RAW_LOG" || fail "raw log lacks the raw warning line"
grep -q '^stub stderr line$' "$MTT_XCB_RAW_LOG" || fail "raw log lacks the stderr line"
grep -q '^BEAUTIFUL: /x/minimalttab/A.swift' "$tmp/xcb.out" || fail "xcb output is not shown through xcbeautify"
code=0
(STUB_EXIT=65 run_xcb "$tmp/bin:$PATH" >/dev/null 2>&1) || code=$?
[ "$code" -eq 65 ] || fail "xcb exit code is $code, want 65"
# Without xcbeautify the output still shows and the log still fills.
rm "$tmp/bin/xcbeautify"
: >"$MTT_XCB_RAW_LOG"
(run_xcb "$tmp/bin:/usr/bin:/bin" >"$tmp/xcb.out" 2>&1)
grep -q '^/x/minimalttab/A.swift:1:1: warning: stub warning$' "$tmp/xcb.out" || fail "plain xcb output lost"
grep -q 'stub warning' "$MTT_XCB_RAW_LOG" || fail "raw log empty without xcbeautify"
# Without MTT_XCB_RAW_LOG nothing is written.
unset MTT_XCB_RAW_LOG
(run_xcb "$tmp/bin:/usr/bin:/bin" >/dev/null 2>&1)

echo "warning-gate test ok"
