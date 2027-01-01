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
    printf 'exclude *.png\nexclude *.json\n'
    printf 'exclude minimalttab/Assets.xcassets/*\nexclude minimalttab/AppIcon.icon/*\n'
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

# The real config excludes folders by exact path, never by a wide glob such as *.icon/*
if grep -Eq '^exclude \*[^ ]*/\*' "$HERE/../private-symbols.txt"; then bad "real config has no wide folder glob" "found"; else pass "real config has no wide folder glob"; fi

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
put minimalttab/Core/Upper.SWIFT 'let x = _AXUIElementGetWindow'
put minimalttab/Core/module.modulemap 'link "SkyLight"'
put minimalttab/Core/flags.xcconfig 'OTHER_LDFLAGS = -framework SkyLight'
put minimalttab/Core/noextension 'let x = _AXUIElementGetWindow'
put "minimalttab/Core/with space.swift" 'let x = _AXUIElementGetWindow'
put minimalttab/Core/notes.txt 'dlsym'
put minimalttab/Core/dot/.hidden 'dlsym'
run_guard
for want in "mtte2e/main.swift:1" "mttFixture/App.swift:1" "minimalttabTests/T.swift:1" \
  "Upper.SWIFT:1" "module.modulemap:1" "flags.xcconfig:1" "noextension:1" "with space.swift:1" "notes.txt:1" ".hidden:1"; do
  if [ "$rc" = 1 ] && grep -Fq -- "$want" <<<"$out"; then pass "scan covers $want"; else bad "scan covers $want" "rc=$rc: $out"; fi
done

# C-family code outside the allowed files fails, whatever it holds
fresh
for f in a.c b.h c.m d.mm e.cpp f.cc g.hpp h.cxx i.hh j.pch k.s l.S M.H; do
  put "minimalttab/Core/$f" 'int clean = 1;'
done
run_guard
for f in a.c b.h c.m d.mm e.cpp f.cc g.hpp h.cxx i.hh j.pch k.s l.S M.H; do
  if [ "$rc" = 1 ] && grep -Fq -- "Core/$f:1: C-family code needs an owner decision" <<<"$out"; then pass "C-family file $f fails"; else bad "C-family file $f fails" "rc=$rc: $out"; fi
done

fresh
put minimalttab/Core/evil.h 'extern int f(void) __asm("_" "AXUIElementGetWindow");'
expect_fail "C-family: adjacent literals in __asm" "evil.h:1: C-family"

fresh
put minimalttab/Core/evil.h '#define C(a,b) a##b'
expect_fail "C-family: ## pasting" "evil.h:1: C-family"

fresh
put minimalttab/Core/evil.h '__asm("__AXUIElementFoo")'
expect_fail "C-family: __AX name in asm" "evil.h:1: __AXUIElementFoo"

fresh
put minimalttab/Core/A.swift 'let x = __AXUIElementFoo'
expect_fail "__AX name outside" "A.swift:1: __AXUIElementFoo"

fresh
put minimalttab/Shell/Private/PrivateAX.swift "$BANNER"
cat >"$tmp/config2.txt" <<EOC
file minimalttab/Shell/Private/PrivateAX.h
file minimalttab/Shell/Private/PrivateAX.swift
EOC
put minimalttab/Shell/Private/PrivateAX.h "$BANNER
int v;"
rc=0
"$SCRIPT" --root "$tmp/root" --config "$tmp/config2.txt" >"$tmp/out.txt" 2>&1 || rc=$?
if [ "$rc" = 0 ]; then pass "a C-family file that is an allowed file is fine"; else bad "a C-family file that is an allowed file is fine" "rc=$rc: $(cat "$tmp/out.txt")"; fi

fresh
put minimalttab/Core/A.swift 'let x = NSLookupSymbolInImage(a, b, c)'
expect_fail "NSLookupSymbolInImage outside" "NSLookupSymbolInImage"

fresh
put minimalttab/Core/A.swift 'let x = NSAddressOfSymbol(a)'
expect_fail "NSAddressOfSymbol outside" "NSAddressOfSymbol"

fresh
put other/B.swift 'dlsym _AXUIElementGetWindow'
put Sources/C.swift 'dlsym _AXUIElementGetWindow'
expect_ok "other folders are not scanned"

fresh
put minimalttab/Resources/data.json 'dlsym _AXUIElementGetWindow'
put minimalttab/Assets.xcassets/x/Contents.txt 'dlsym'
put minimalttab/AppIcon.icon/deep/x.swift 'dlsym'
put minimalttab/Resources/icon.png 'dlsym'
expect_ok "excluded data files are not read"

fresh
put minimalttab/other.icon/x.swift 'let x = _AXUIElementGetWindow'
expect_fail "a folder that only ends in .icon is scanned" "other.icon/x.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/a.icon/deep/evil.swift 'let x = _AXUIElementGetWindow'
expect_fail "deep file in another .icon folder is scanned" "a.icon/deep/evil.swift:1: _AXUIElementGetWindow"

fresh
put minimalttab/Other.xcassets/x.swift 'let x = _AXUIElementGetWindow'
expect_fail "another .xcassets folder is scanned" "Other.xcassets/x.swift:1: _AXUIElementGetWindow"

fresh
printf 'PNG\000\001\002 data\n' >"$tmp/root/minimalttab/Resources.bin"
printf '!<arch>\n\000\000' >"$tmp/root/minimalttab/libfoo.a"
run_guard
for want in "Resources.bin:1: binary" "libfoo.a:1: binary"; do
  if [ "$rc" = 1 ] && grep -Fq -- "$want" <<<"$out"; then pass "non-excluded binary file fails: $want"; else bad "non-excluded binary file fails: $want" "rc=$rc: $out"; fi
done

fresh
printf 'let x = 1\000 _AXUIElementGetWindow\n' >"$tmp/root/minimalttab/Core/Bin.swift"
expect_fail "NUL byte in a source file fails" "Bin.swift:1: binary"

fresh
{
  head -c 65536 /dev/zero | tr '\000' 'a'
  printf '\n'
  printf 'let a = 1\000; let w = _AXUIElementGetWindow\n'
} >"$tmp/root/minimalttab/Core/Late.swift"
expect_fail "NUL byte after 64 KB fails" "Late.swift:1: binary"

fresh
: >"$tmp/root/minimalttab/Core/Empty.swift"
expect_ok "empty source file is fine"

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
put minimalttab/Shell/x.xcconfig 'OTHER_LDFLAGS = -weak_framework Foo'
expect_fail "weak framework flag two folders deep (minimalttab/Shell/x.xcconfig)" "Shell/x.xcconfig:1: -weak_framework"

fresh
put minimalttab/Shell/Private/x.xcconfig 'OTHER_LDFLAGS = -weak_framework Foo'
expect_ok "weak framework flag three folders deep is a known limit"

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
// a comment line may name the listed symbol _AXUIElementGetWindow and the listed tool dlsym
  /// so may a doc line: dlsym(h, any text here)
let f = dlsym(h, \"_AXUIElementGetWindow\")"
expect_ok "comment-only lines may name listed symbols and tools"

fresh
put "$ALLOWED" "$BANNER
// a comment names _CGSDefaultConnection"
expect_fail "private Space name in a comment line of the allowed file" "$ALLOWED:2: _CGSDefaultConnection"

fresh
put "$ALLOWED" "$BANNER
/// a comment names _AXFooBar"
expect_fail "unlisted _AX name in a comment line of the allowed file" "$ALLOWED:2: _AXFooBar"

fresh
put "$ALLOWED" "$BANNER
// a comment names RTLD_NOW and dlopen"
expect_fail "unlisted tool in a comment line of the allowed file" "$ALLOWED:2: RTLD_NOW"

fresh
printf '%s\n// hi\rlet c = _CGSDefaultConnection()\n' "$BANNER" >"$tmp/root/$ALLOWED"
expect_fail "lone CR after a // comment in the allowed file" "$ALLOWED:2: carriage return"

fresh
printf '%s\r\nlet f = dlsym(h, "_AXUIElementGetWindow")\r\n// fine\r\n' "$BANNER" >"$tmp/root/$ALLOWED"
expect_ok "CRLF line ends in the allowed file are fine"

fresh
put "$ALLOWED" "$BANNER
/* start
// end */ let c = _CGSDefaultConnection()"
expect_fail "block comment in the allowed file" "$ALLOWED:2: /*"

fresh
put "$ALLOWED" "$BANNER
let a = 1 /* x */"
expect_fail "inline block comment in the allowed file" "$ALLOWED:2: /*"

fresh
put minimalttab/Core/A.swift '/* start
// end */ let c = 1
let x = 2'
expect_ok "block comment outside the allowed files without a name is fine"

# ---- project.yml sources must stay inside the scan roots ----
fresh
put project.yml 'targets:
  app:
    sources:
      - path: minimalttab
        excludes: ["AppIcon.icon"]
      - path: minimalttab/AppIcon.icon
        type: file
  tests:
    sources: [minimalttabTests, mtte2e/KeySpec.swift, mtte2e/Interference.swift]
  fixture:
    sources: [mttFixture]
    info:
      path: mtte2e/Info.plist
  x:
    sources:
      - mtte2e
      - "mttFixture"
    dependencies:
      - package: Sparkle'
expect_ok "project.yml sources inside the roots"

fresh
put project.yml 'targets:
  app:
    sources:
      - path: minimalttab
        excludes:
          - "AppIcon.icon"
          - other
    dependencies:
      - package: Sparkle'
expect_ok "project.yml nested excludes list is not a sources path"

fresh
put project.yml 'targets:
  app:
    sources:
      - path: minimalttab
      - path: Vendor
    dependencies:
      - package: Sparkle'
expect_fail "project.yml block sources outside the roots" "project.yml:5: Vendor"

fresh
put project.yml 'targets:
  tests:
    sources: [minimalttabTests, Sources/x]'
expect_fail "project.yml inline sources outside the roots" "project.yml:3: Sources/x"

fresh
put project.yml 'targets:
  app:
    sources:
      - Other'
expect_fail "project.yml plain list item outside the roots" "project.yml:4: Other"

fresh
put project.yml 'targets:
  app:
    sources:
      - path: minimalttab/../Vendor'
expect_fail "project.yml sources with .." "project.yml:4: minimalttab/../Vendor"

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
