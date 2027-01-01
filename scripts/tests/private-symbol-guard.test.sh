#!/usr/bin/env bash
# Test scripts/check-private-symbols.sh with fixture trees in a temp folder outside the repo.
# Run: scripts/tests/private-symbol-guard.test.sh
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
  {
    printf 'file %s\n' "$ALLOWED"
    printf 'symbol _AXUIElementGetWindow\nsymbol _AXUIElementCreateWithRemoteToken\n'
    printf 'tool dlsym\n'
    printf 'exclude *.png\nexclude *.json\nexclude *.xcassets/*\n'
  } >"$tmp/config.txt"
}
# put <relative path> <content>
put() {
  mkdir -p "$(dirname "$tmp/root/$1")"
  printf '%s\n' "$2" >"$tmp/root/$1"
}
# run_guard: run the script on the fixture; exit code in $rc, output in $out.
# The output goes through a file: a command substitution would fire the ERR trap of lib-test.sh in bash 3.2.
run_guard() {
  rc=0
  "$SCRIPT" --root "$tmp/root" --config "$tmp/config.txt" >"$tmp/out.txt" 2>&1 || rc=$?
  out="$(cat "$tmp/out.txt")"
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
  if [ "$rc" != 1 ]; then bad "$1" "rc=$rc: $out"
  elif ! grep -Fq -- "$2" <<<"$out"; then bad "$1" "output lacks '$2': $out"
  else pass "$1"; fi
}
# expect_rc <name> <code> <args...>: run with extra arguments only
expect_rc() {
  local name="$1" want="$2"
  shift 2
  rc=0
  "$SCRIPT" "$@" >"$tmp/out.txt" 2>&1 || rc=$?
  if [ "$rc" = "$want" ]; then pass "$name"; else bad "$name" "rc=$rc, want $want"; fi
}

# The real repo passes today
rc=0
"$SCRIPT" >/dev/null 2>&1 || rc=$?
if [ "$rc" = 0 ]; then pass "real repo passes"; else bad "real repo passes" "rc=$rc"; fi

fresh
expect_ok "empty tree"

# ---- outside the allowed files: names, also in comments and strings (fail closed) ----
fresh
put minimalttab/Core/A.swift 'let x = _AXUIElementGetWindow'
expect_fail "symbol outside" "minimalttab/Core/A.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let x = _AXUIElementNewThing(y)'
expect_fail "unlisted _AX name outside" "_AXUIElementNewThing"

fresh
put minimalttab/Core/A.swift 'let n = "_AXUIElementGetWindow"'
expect_fail "symbol name in a string outside" "_AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let x = 1 // mentions _AXUIElementGetWindow'
expect_fail "trailing comment mention outside" "A.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift '/// doc: _AXUIElementCreateWithRemoteToken'
expect_fail "doc comment mention outside" "_AXUIElementCreateWithRemoteToken"

fresh
put minimalttab/Core/A.swift 'let a = 1 /* dlsym */ let b = 2'
expect_fail "block comment mention outside" "dlsym"

fresh
put minimalttab/Core/A.swift 'let s = #"x" // "#; let w = _AXUIElementGetWindow'
expect_fail "evasion: raw string" "A.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let c = "\(f("/*"))"; let y = _AXUIElementGetWindow /* */'
expect_fail "evasion: interpolation with /*" "A.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let s = """
/*
"""
let w = _AXUIElementGetWindow
// */'
expect_fail "evasion: multi-line string" "A.swift:4: _AXUIElementGetWindow"

fresh
put minimalttab/Core/A.swift 'let f = dlsym(h, name)'
expect_fail "dlsym outside" "A.swift:1: dlsym"

fresh
put minimalttab/Core/A.swift 'let f = dlvsym(h, name, v)'
expect_fail "dlvsym outside" "dlvsym"

fresh
put minimalttab/Core/A.swift 'let h = dlopen(path, mode)'
expect_fail "dlopen outside" "dlopen"

fresh
put minimalttab/Core/A.swift 'let m = RTLD_NOW'
expect_fail "RTLD_ outside" "RTLD_NOW"

fresh
put minimalttab/Core/A.swift '@_silgen_name("foo") func foo()'
expect_fail "@_silgen_name outside" "_silgen_name"

fresh
put minimalttab/Core/A.swift '@ _silgen_name("foo") func foo()'
expect_fail "@ _silgen_name with a space outside" "_silgen_name"

fresh
put minimalttab/Core/A.swift '@_extern(c, "foo") func foo()'
expect_fail "@_extern outside" "_extern"

fresh
put minimalttab/Core/A.swift 'let p = CFBundleGetFunctionPointerForName(b, n)'
expect_fail "CFBundleGetFunctionPointerForName outside" "CFBundleGetFunctionPointerForName"

fresh
put minimalttab/Core/A.swift 'let n = "\u{5F}AXUIElementGetWindow" as CFString'
expect_fail "unicode escape outside" "A.swift:1: escape"

fresh
put minimalttab/Core/A.swift 'char *n = "\x5f" "AXUIElementGetWindow";'
expect_fail "hex escape outside" "A.swift:1: escape"

# ---- private Space and process API: banned everywhere ----
fresh
put minimalttab/Core/A.swift 'let id = CGSMainConnectionID()'
expect_fail "CGS call outside" "CGSMainConnectionID"

fresh
put minimalttab/Core/A.swift 'let id = SLSMainConnectionID()'
expect_fail "SLS call outside" "SLSMainConnectionID"

fresh
put minimalttab/Core/A.swift 'let id = _CGSDefaultConnection()'
expect_fail "leading underscore: _CGS outside" "_CGSDefaultConnection"

fresh
put minimalttab/Core/A.swift 'let id = __SLSMainConnectionID()'
expect_fail "leading underscores: __SLS outside" "__SLSMainConnectionID"

fresh
put minimalttab/Core/A.swift 'SLPSSetFrontProcessWithOptions(a, b, c)'
expect_fail "SLPS outside" "SLPSSetFrontProcessWithOptions"

fresh
put minimalttab/Core/A.swift 'CPSSetFrontProcess(a)'
expect_fail "CPS outside" "CPSSetFrontProcess"

fresh
put minimalttab/Core/A.swift 'import SkyLight'
expect_fail "SkyLight import outside" "SkyLight"

fresh
put minimalttab/Core/A.swift 'let p = "/System/Library/PrivateFrameworks/Foo.framework/Foo"'
expect_fail "PrivateFrameworks path outside" "PrivateFrameworks"

fresh
put minimalttab/Core/A.swift 'let s = CGSize.zero
let t = CGSizeZero
let mySLSCount = 1
let isCGSection = 2
let CGSomething = 3
let _CGSize = 4
let AXUIElement = 5
let dlsymbolic = 6
let preRTLD_ = 7
let x2SLSThing = 8
let SLSlower = 9'
expect_ok "names that only contain the text are fine (word boundary)"

fresh
put minimalttab/Core/A.swift 'let x = SLSCount'
expect_fail "a name that starts with SLS and a capital letter" "SLSCount"

# ---- scan: every file under the four roots ----
fresh
put mtte2e/main.swift 'let x = dlsym(h, "a")'
put mttFixture/App.swift 'let x = _AXUIElementGetWindow'
put minimalttabTests/T.swift 'let x = RTLD_NOW'
put minimalttab/Core/Legacy.m 'int v = CGSConnectionID;'
put minimalttab/Core/legacy.h 'extern int _AXFoo;'
put minimalttab/Core/legacy.c 'void* p = dlopen(0, 0);'
put minimalttab/Core/mixed.mm 'int v = _AXUIElementGetWindow;'
put minimalttab/Core/plus.cpp 'int v = _AXUIElementGetWindow;'
put minimalttab/Core/plus.cc 'int v = _AXUIElementGetWindow;'
put minimalttab/Core/plus.hpp 'int v = _AXUIElementGetWindow;'
put minimalttab/Core/Upper.SWIFT 'let x = _AXUIElementGetWindow'
put minimalttab/Core/module.modulemap 'link "SkyLight"'
put minimalttab/Core/flags.xcconfig 'OTHER_LDFLAGS = -framework SkyLight'
put minimalttab/Core/noextension 'let x = _AXUIElementGetWindow'
put "minimalttab/Core/with space.swift" 'let x = _AXUIElementGetWindow'
put minimalttab/Core/notes.txt 'dlsym'
run_guard
for want in "mtte2e/main.swift:1" "mttFixture/App.swift:1" "minimalttabTests/T.swift:1" \
  "Legacy.m:1" "legacy.h:1" "legacy.c:1" "mixed.mm:1" "plus.cpp:1" "plus.cc:1" "plus.hpp:1" \
  "Upper.SWIFT:1" "module.modulemap:1" "flags.xcconfig:1" "noextension:1" "with space.swift:1" "notes.txt:1"; do
  if [ "$rc" = 1 ] && grep -Fq -- "$want" <<<"$out"; then pass "scan covers $want"; else bad "scan covers $want" "rc=$rc: $out"; fi
done

fresh
put other/B.swift 'dlsym _AXUIElementGetWindow'
put Sources/C.swift 'dlsym _AXUIElementGetWindow'
expect_ok "other folders are not scanned"

fresh
put minimalttab/Resources/data.json 'dlsym _AXUIElementGetWindow'
put minimalttab/Assets.xcassets/x/Contents.txt 'dlsym'
put minimalttab/Resources/icon.png 'dlsym'
expect_ok "excluded data files are not read"

fresh
printf 'PNG\000\001\002 dlsym\n' >"$tmp/root/minimalttab/Resources.bin"
run_guard
if [ "$rc" = 0 ] && grep -Fq "skipped binary file minimalttab/Resources.bin" <<<"$out"; then pass "binary data file is skipped with a message"; else bad "binary data file is skipped with a message" "rc=$rc: $out"; fi

fresh
printf 'let x = 1\000 _AXUIElementGetWindow\n' >"$tmp/root/minimalttab/Core/Bin.swift"
expect_fail "binary source file fails" "Bin.swift:1: binary"

fresh
printf 'let x = \377 _AXUIElementGetWindow\n' >"$tmp/root/minimalttab/Core/Bad.swift"
expect_fail "invalid UTF-8 in a source file is still scanned" "Bad.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Core/Real.swift 'let x = 1'
ln -s Real.swift "$tmp/root/minimalttab/Core/Link.swift"
expect_fail "symlink fails" "Link.swift:1: symlink"

fresh
put project.yml 'settings: { OTHER_LDFLAGS: -framework SkyLight }'
expect_fail "SkyLight in project.yml" "project.yml:1: SkyLight"

fresh
put Config/Base.xcconfig 'OTHER_LDFLAGS = -weak_framework Foo'
expect_fail "weak framework flag in Config/*.xcconfig" "Base.xcconfig:1: -weak_framework"

fresh
put Config/Extra.modulemap 'link "SkyLight"'
expect_fail "SkyLight in Config/*.modulemap" "Extra.modulemap:1: SkyLight"

fresh
put Local.xcconfig.example 'OTHER_LDFLAGS = -weak-lFoo'
expect_fail "weak link in Local.xcconfig.example" "Local.xcconfig.example:1: -weak-l"

fresh
: >"$tmp/root/minimalttab/Core/Empty.swift"
: >"$tmp/root/minimalttab/Core/empty.dat"
expect_ok "empty files are fine"

fresh
put project.yml 'name: x'
put Config/Base.xcconfig 'SWIFT_VERSION = 5'
expect_ok "clean config files pass"

# ---- allowed file ----
fresh
put "$ALLOWED" "$BANNER
import ApplicationServices
let f = dlsym(handle, \"_AXUIElementCreateWithRemoteToken\")
let g = dlsym(UnsafeMutableRawPointer(bitPattern: -2), \"_AXUIElementGetWindow\")"
expect_ok "allowed file with banner, symbols and dlsym with a literal"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h,
  \"_AXUIElementGetWindow\")"
expect_ok "dlsym literal on the next line"

fresh
put "$ALLOWED" "$BANNER
// a comment line may name dlsym, _AXUIElementGetWindow and _AXUnlisted
  /// so may a doc line: RTLD_NOW
let f = dlsym(h, \"_AXUIElementGetWindow\")"
expect_ok "comment-only lines in the allowed file are skipped"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElementGetWindow\") // not _AXFoo"
expect_fail "trailing comment in the allowed file is scanned" "$ALLOWED:2: _AXFoo"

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
let f = dlsym(h, String(\"_\") + \"AXUIElementGetWindow\")"
expect_fail "String(\"_\") + literal in the allowed file" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, f(\"x\") + g)"
expect_fail "f(\"x\") + g in the allowed file" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let name = \"_AXUIElementGetWindow\"
let f = dlsym(h, name)"
expect_fail "dlsym with a variable in the allowed file" "$ALLOWED:3: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(pick(\"_AXUIElementGetWindow\"), \"AXUIElementFooBar\")"
expect_fail "a listed literal in the first argument does not hide the real name" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym"
expect_fail "dlsym without a call in the allowed file" "$ALLOWED:2: dlsym"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_AXUIElementBrandNew\")"
expect_fail "unlisted _AX literal in dlsym" "_AXUIElementBrandNew"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"SLPSSetFrontProcessWithOptions\")"
expect_fail "SLPS literal in dlsym" "SLPSSetFrontProcessWithOptions"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"_CGSDefaultConnection\")"
expect_fail "_CGS literal in dlsym" "_CGSDefaultConnection"

fresh
put "$ALLOWED" "$BANNER
let f = dlsym(h, \"AXUIElementFooBar\")"
expect_fail "unlisted public-looking literal in dlsym" "dlsym name \"AXUIElementFooBar\""

fresh
put "$ALLOWED" "$BANNER
let m = RTLD_NOW"
expect_fail "RTLD_ in the allowed file" "RTLD_NOW"

fresh
put "$ALLOWED" "$BANNER
let h = dlopen(p, 1)
let v = dlvsym(h, \"_AXUIElementGetWindow\", \"1\")"
expect_fail "dlopen and dlvsym in the allowed file" "$ALLOWED:2: dlopen"

fresh
put "$ALLOWED" "$BANNER
@_silgen_name(\"_AXUIElementGetWindow\") func w()"
expect_fail "@_silgen_name in the allowed file" "$ALLOWED:2: _silgen_name"

fresh
put "$ALLOWED" "$BANNER
let n = \"\\u{5F}AXUIElementGetWindow\""
expect_fail "unicode escape in the allowed file" "$ALLOWED:2: escape"

fresh
put "$ALLOWED" "$BANNER
let id = CGSMainConnectionID()"
expect_fail "private Space API in the allowed file" "CGSMainConnectionID"

fresh
put "$ALLOWED" "$BANNER
let id = _CGSDefaultConnection()"
expect_fail "_CGS name in the allowed file" "_CGSDefaultConnection"

fresh
put "$ALLOWED" "$BANNER
import SkyLight"
expect_fail "private framework import in the allowed file" "$ALLOWED:2: SkyLight"

fresh
put "$ALLOWED" "$BANNER
import CoreGraphicsServices"
expect_fail "CoreGraphicsServices import in the allowed file" "CoreGraphicsServices"

fresh
put minimalttab/Shell/Private/Other.swift "$BANNER
let f = dlsym(h, \"_AXUIElementGetWindow\")"
expect_fail "a banner does not make a file allowed" "Other.swift:2: dlsym"

fresh
expect_ok "missing allowed file is fine"

# ---- usage and exit codes ----
fresh
expect_rc "missing config exits 2" 2 --root "$tmp/root" --config "$tmp/nope.txt"
expect_rc "bad --root exits 2" 2 --root "$tmp/nope" --config "$tmp/config.txt"
expect_rc "--root without a value exits 2" 2 --root
expect_rc "--config without a value exits 2" 2 --config
expect_rc "unknown option exits 2" 2 --what

fresh
put minimalttab/Core/A.swift 'let x = dlsym'
run_guard
if grep -Fq "Fix: move the code into an allowed file" <<<"$out"; then pass "message says how to fix"; else bad "message says how to fix" "$out"; fi

exit "$failed"
