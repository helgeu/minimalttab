#!/usr/bin/env bash
# Test scripts/check-private-symbols.sh with fixture trees. Run: scripts/tests/private-symbol-guard.test.sh
set -euo pipefail
# shellcheck source=scripts/tests/lib-test.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib-test.sh"
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../check-private-symbols.sh"
tmp="$(mktemp -d "${TMPDIR:-/tmp}/private-symbols.XXXXXX")"
trap 'rm -rf "$tmp"' EXIT

ALLOWED=minimalttab/Shell/Private/PrivateAX.swift
BANNER='// PRIVATE API: undocumented function; fixture banner'
failed=0

# fresh: make an empty fixture root and its config
fresh() {
  rm -rf "$tmp/root"
  mkdir -p "$tmp/root/minimalttab/Core" "$tmp/root/minimalttab/Shell/Private"
  printf 'file %s\nsymbol _AXUIElementGetWindow\nsymbol _AXUIElementCreateWithRemoteToken\n' "$ALLOWED" >"$tmp/config.txt"
}
# put <relative path> <content>
put() {
  mkdir -p "$(dirname "$tmp/root/$1")"
  printf '%s\n' "$2" >"$tmp/root/$1"
}
# run_guard: run the script on the fixture, keep its exit code in $rc and output in $out
run_guard() {
  rc=0
  out="$("$SCRIPT" --root "$tmp/root" --config "$tmp/config.txt" 2>&1)" || rc=$?
}
pass() { echo "ok   $1"; }
bad() { echo "FAIL $1 ($2)"; failed=1; }
# expect_ok <name>
expect_ok() {
  run_guard
  if [ "$rc" = 0 ]; then pass "$1"; else bad "$1" "rc=$rc: $out"; fi
}
# expect_fail <name> <expected text in the output>
expect_fail() {
  run_guard
  if [ "$rc" != 1 ]; then bad "$1" "rc=$rc"
  elif ! grep -Fq -- "$2" <<<"$out"; then bad "$1" "output lacks '$2': $out"
  else pass "$1"; fi
}

# The real repo passes today
rc=0
"$SCRIPT" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 0 ]; then pass "real repo passes"; else bad "real repo passes" "rc=$rc"; fi

fresh
expect_ok "empty tree"

fresh
put minimalttab/Core/A.swift 'let x = _AXUIElementGetWindow'
expect_fail "symbol outside" "minimalttab/Core/A.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let x = _AXUIElementNewThing(y)'
expect_fail "unlisted _AX name outside" "_AXUIElementNewThing"

fresh
put minimalttab/Core/A.swift 'let x = 1 // mentions _AXUIElementGetWindow and dlsym'
put minimalttab/Core/B.swift '/// doc: _AXUIElementCreateWithRemoteToken, RTLD_DEFAULT'
put minimalttab/Core/C.swift '  // CGSMainConnectionID in a comment'
expect_ok "comment-only and trailing comment mentions"

fresh
put minimalttab/Core/A.swift 'let a = 1 /* _AXUIElementGetWindow */ let b = 2'
put minimalttab/Core/B.swift '/* start
dlsym
RTLD_NOW
  /* nested _AXUIElementGetWindow */
@_silgen_name
*/
let c = 3'
expect_ok "block-comment mentions (one line, many lines, nested)"

fresh
put minimalttab/Core/A.swift '/* closed */ let x = dlsym'
expect_fail "code after a closed block comment is scanned" "A.swift:1: dlsym"

fresh
put minimalttab/Core/A.swift 'let url = "http://x"; let h = dlsym(nil, "y")'
expect_fail "// inside a string is not a comment" "A.swift:1: dlsym"

fresh
put minimalttab/Core/A.swift 'let f = dlsym(h, name)'
expect_fail "dlsym outside" "A.swift:1: dlsym"

fresh
put minimalttab/Core/A.swift 'let h = dlopen(path, RTLD_NOW)'
expect_fail "RTLD_ outside" "RTLD_NOW"

fresh
put minimalttab/Core/A.swift '@_silgen_name("foo") func foo()'
expect_fail "@_silgen_name outside" "_silgen_name"

fresh
put minimalttab/Core/A.swift 'let n = "_AXUIElementGetWindow"'
expect_fail "symbol name in a string outside" "_AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let id = CGSMainConnectionID()'
expect_fail "CGS call outside" "CGSMainConnectionID"

fresh
put minimalttab/Core/A.swift 'let id = SLSMainConnectionID()'
expect_fail "SLS call outside" "SLSMainConnectionID"

fresh
put minimalttab/Core/A.swift 'import SkyLight'
expect_fail "SkyLight import outside" "SkyLight"

fresh
put minimalttab/Core/A.swift 'let s = CGSize.zero
let mySLSCount = 1
let isCGSection = 2
let CGSizeOf = 3
let AXUIElement = 4
let dlsymbol = 5
let preRTLD_ = 6
let x2SLSThing = 7'
expect_ok "names that only contain the text are fine (word boundary)"

fresh
put minimalttab/Core/A.swift 'let x = SLSCount'
expect_fail "a name that starts with SLS and a capital letter" "SLSCount"

fresh
put mtte2e/main.swift 'let x = dlsym(h, "a")'
put mttFixture/App.swift 'let x = _AXUIElementGetWindow'
put minimalttabTests/T.swift 'let x = RTLD_NOW'
put minimalttab/Core/Legacy.m 'int v = CGSConnectionID;'
put minimalttab/Core/legacy.h 'extern int _AXFoo;'
put minimalttab/Core/legacy.c 'void* p = dlopen(0, 0);'
run_guard
for want in "mtte2e/main.swift:1" "mttFixture/App.swift:1" "minimalttabTests/T.swift:1" \
  "Legacy.m:1" "legacy.h:1" "legacy.c:1"; do
  if [ "$rc" = 1 ] && grep -Fq -- "$want" <<<"$out"; then pass "scan covers $want"; else bad "scan covers $want" "rc=$rc: $out"; fi
done

fresh
put minimalttab/Core/A.txt 'dlsym _AXUIElementGetWindow'
put other/B.swift 'dlsym _AXUIElementGetWindow'
expect_ok "other file types and folders are not scanned"

fresh
put "$ALLOWED" "$BANNER
import ApplicationServices
let f = dlsym(RTLD_DEFAULT, \"_AXUIElementCreateWithRemoteToken\")
let g = dlsym(UnsafeMutableRawPointer(bitPattern: -2), \"_AXUIElementGetWindow\")
@_silgen_name(\"_AXUIElementGetWindow\") func w()"
expect_ok "allowed file with banner, symbol, dlsym and RTLD_"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h,
  \"_AXUIElementGetWindow\")"
expect_ok "dlsym literal on the next line"

fresh
put "$ALLOWED" 'import ApplicationServices
let f = dlsym(h, "_AXUIElementGetWindow")'
expect_fail "allowed file without banner marker" "$ALLOWED:1: banner"

fresh
put "$ALLOWED" "import ApplicationServices
let x = 1
$BANNER"
expect_ok "banner marker on line 3 is fine"

fresh
{
  for _ in $(seq 1 20); do echo "// filler"; done
  echo "$BANNER"
} >"$tmp/late.txt"
put "$ALLOWED" "$(cat "$tmp/late.txt")"
expect_fail "banner marker after line 20" "banner"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElementGet\" + \"Window\")"
expect_fail "symbol built with + in the allowed file" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElement\\(part)\")"
expect_fail "symbol built with interpolation in the allowed file" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let name = \"_AXUIElementGetWindow\"
let f = dlsym(h, name)"
expect_fail "dlsym with a variable in the allowed file" "$ALLOWED:3: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElementBrandNew\")"
expect_fail "unlisted _AX symbol in the allowed file" "_AXUIElementBrandNew"

fresh
put "$ALLOWED" "$BANNER
let id = CGSMainConnectionID()"
expect_fail "private Space API in the allowed file" "CGSMainConnectionID"

fresh
put "$ALLOWED" "$BANNER
import SkyLight"
expect_fail "private framework import in the allowed file" "$ALLOWED:2: SkyLight"

fresh
put "$ALLOWED" "$BANNER
import CoreGraphicsServices"
expect_fail "CoreGraphicsServices import in the allowed file" "CoreGraphicsServices"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElementGetWindow\") // not _AXFoo"
expect_ok "comment in the allowed file is ignored"

fresh
put minimalttab/Shell/Private/Other.swift "$BANNER
let f = dlsym(h, \"_AXUIElementGetWindow\")"
expect_fail "a banner does not make a file allowed" "Other.swift:2: dlsym"

fresh
expect_ok "missing allowed file is fine"

fresh
rc=0
"$SCRIPT" --root "$tmp/root" --config "$tmp/nope.txt" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 2 ]; then pass "missing config exits 2"; else bad "missing config exits 2" "rc=$rc"; fi

fresh
put minimalttab/Core/A.swift 'let x = dlsym'
run_guard
if grep -Fq "Fix: move the code into an allowed file" <<<"$out"; then pass "message says how to fix"; else bad "message says how to fix" "$out"; fi

exit "$failed"
