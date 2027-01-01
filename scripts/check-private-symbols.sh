#!/usr/bin/env bash
# Fail when a private symbol or a lookup tool appears outside the allowed files.
# Usage: check-private-symbols.sh [--root DIR] [--config FILE]
#   --root DIR     Repo root to scan (default: this repo).
#   --config FILE  The list of allowed files, symbols, tools and excluded data files
#                  (default: scripts/private-symbols.txt, the one place to change).
# Exit codes: 0 ok, 1 violations, 2 bad usage or bad --root or --config.
#
# Why: the owner allows private accessibility calls in ONE clearly marked place (AGENTS.md,
# "Clean-room", second exception). This guard keeps them there.
#
# Scope: this guard stops accidents and lazy evasions by our own agents. It is NOT a defence
# against deliberately malicious code; code review is.
#
# The guard reads text and does not parse Swift. Outside the allowed files it strips nothing:
# no comment or string handling, so a forbidden name fails also in a comment or a string, and
# the usual ways to hide a name from a comment stripper (raw strings, interpolation,
# multi-line strings) do not work.
#
# Scan: every regular file under minimalttab/, mtte2e/, mttFixture/ and minimalttabTests/,
# except the "exclude" globs in the config (data formats and the two asset folders).
#   - A non-excluded file with a NUL byte anywhere (a binary file) is a violation.
#   - C-family code (.c .h .m .mm .cc .cpp .cxx .hh .hpp .pch .s, any letter case) outside the
#     allowed files is a violation: "C-family code needs an owner decision". (The repo has
#     none. C can build a name with adjacent literals, ##, octal escapes or line splices.)
#   - Any symlink under the roots is a violation (the guard does not follow links).
#   - project.yml: every path under "sources:" must be inside one of the four roots.
#   - project.yml and every .xcconfig and .modulemap up to two folders deep are grepped for
#     SkyLight, CoreGraphicsServices, PrivateFrameworks, -weak_framework and -weak-l.
#
# A "name" is a run of letters, digits and underscores that does not start with a digit.
# The guard matches whole names, so mySLSCount and CGSize pass; SLSCount fails.
#
# Rules outside the allowed files:
#   1. A listed symbol, any name that starts with _AX (after any leading underscores), a
#      lookup tool (dlsym, dlvsym, dlopen, NSLookupSymbolInImage, NSAddressOfSymbol,
#      CFBundleGetFunctionPointerForName and its plural, _silgen_name, _extern, any name that
#      starts with RTLD_), and the escapes \u{ and \x<hex digit> (a name can hide behind them).
# Rules everywhere, also in the allowed files, also in comments:
#   2. Private Space and process API: a name that starts with CGS, SLS, SLPS or CPS followed by
#      a capital letter, after the leading underscores are removed (so _CGSDefaultConnection
#      fails; CGSize passes), and any name that holds SkyLight, CoreGraphicsServices or
#      PrivateFrameworks (this includes an import and a framework path).
# Rules in the allowed files:
#   3. Only whole-line // comments are allowed: a /* anywhere and a lone carriage return fail
#      (Swift ends a // comment at a lone CR). A comment-only line (first non-blank characters
#      are //) may name a listed symbol and a listed tool; every other rule applies to it too.
#      A trailing comment after code is scanned like code.
#   4. A name that starts with _AX must be a listed symbol. A lookup tool must be listed as a
#      tool (today only dlsym; mtt-bom.15 must list RTLD_DEFAULT before it uses that name, or
#      use UnsafeMutableRawPointer(bitPattern: -2) as WindowNumber.swift does). The escapes in
#      rule 1 fail here too.
#   5. Every dlsym must be a call of the form dlsym(<first argument>, "NAME") where the first
#      argument has no quote and no comma, and NAME is ONE string literal that is a listed
#      symbol. A variable, a call, + or string interpolation in the name position fails.
#      The call may span up to three following lines.
#   6. Every allowed file that exists has the line "// PRIVATE API:" in its first 20 lines.
#
# Known limits (accepted; review covers them):
#   - Private Objective-C classes and selectors (NSClassFromString, objc_getClass,
#     NSSelectorFromString): the owner exception names one function, not classes, and a ban
#     would catch public classes too.
#   - A weak-link flag in an .xcconfig or .modulemap deeper than two folders from the root.
#   - project.yml is read with a small line parser (block and inline "sources:" lists only).
#   - A name that a process reads from outside the scanned files (a file, the network), and
#     folders other than the four roots.
#   - A name such as CPSR also fails (CPS plus a capital letter). Accepted.
#   - awk: only BSD awk (macOS) is tested by hand. The CI Linux lint job runs this guard with
#     its own awk; that is the second check. The program uses only POSIX awk functions.
#
# Consequence for tests: a file under the roots, also under minimalttabTests/, cannot hold
# the text of a forbidden name, even in a string or a comment. Test the fallback of the
# private call with an injected function. The tests of this guard build their fixtures in a
# temp folder outside the roots.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$HERE/.." && pwd)"
config=""
usage() { echo "usage: check-private-symbols.sh [--root DIR] [--config FILE]" >&2; exit 2; }
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root)
      [ "$#" -ge 2 ] || usage
      root="$(cd "$2" 2>/dev/null && pwd)" || { echo "guard: bad --root: $2" >&2; exit 2; }
      shift 2 ;;
    --config)
      [ "$#" -ge 2 ] || usage
      config="$2"; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$config" ] || config="$HERE/private-symbols.txt"
[ -f "$config" ] || { echo "guard: config not found: $config" >&2; exit 2; }

allowed_files="$(awk '$1 == "file" { print $2 }' "$config")"
symbols="$(awk '$1 == "symbol" { printf "%s ", $2 }' "$config")"
tools="$(awk '$1 == "tool" { printf "%s ", $2 }' "$config")"
excludes="$(awk '$1 == "exclude" { print $2 }' "$config")"

# awk prints "line<TAB>name<TAB>reason" for each violation of one file.
# Variables: mode (allowed or other), symbols and tools (space-separated lists).
# shellcheck disable=SC2016
scan_awk='
function report(n, name, reason) { printf "%d\t%s\t%s\n", n, name, reason }
function risky(t) {
  return t == "dlsym" || t == "dlvsym" || t == "dlopen" || t == "_silgen_name" || t == "_extern" \
    || t == "CFBundleGetFunctionPointerForName" || t == "CFBundleGetFunctionPointersForNames" \
    || t == "NSLookupSymbolInImage" || t == "NSAddressOfSymbol" \
    || t ~ /^RTLD_/
}
BEGIN {
  n = split(symbols, list, " ")
  for (i = 1; i <= n; i++) listed[list[i]] = 1
  n = split(tools, list, " ")
  for (i = 1; i <= n; i++) okTool[list[i]] = 1
}
{ line[FNR] = $0; last = FNR }
END {
  for (ln = 1; ln <= last; ln++) {
    s = line[ln]
    comment = 0
    if (mode == "allowed") {
      if (s ~ /\r$/) sub(/\r$/, "", s)
      if (index(s, "\r")) report(ln, "carriage return", "a lone CR can end a // comment: not allowed in an allowed file")
      if (index(s, "/*")) report(ln, "/*", "block comments are not allowed in an allowed file; use // lines")
      if (s ~ /^[ \t]*\/\//) comment = 1
    }
    if (index(s, "\\u{") || s ~ /\\x[0-9A-Fa-f]/)
      report(ln, "escape", "a \\u{ or \\x escape can hide a name: not allowed")
    rest = s
    while (match(rest, /[A-Za-z0-9_]+/)) {
      tok = substr(rest, RSTART, RLENGTH)
      rest = substr(rest, RSTART + RLENGTH)
      if (tok ~ /^[0-9]/) continue
      norm = tok
      sub(/^_+/, "", norm)
      if (norm ~ /^(CGS|SLS|SLPS|CPS)[A-Z]/ || index(tok, "SkyLight") || index(tok, "CoreGraphicsServices") || index(tok, "PrivateFrameworks")) {
        report(ln, tok, "private Space or process API or private framework: not allowed anywhere")
      } else if (tok in listed) {
        if (mode != "allowed") report(ln, tok, "private symbol outside the allowed files")
      } else if (tok ~ /^_+AX/) {
        if (mode == "allowed") report(ln, tok, "private symbol is not on the owner list in scripts/private-symbols.txt")
        else report(ln, tok, "private symbol outside the allowed files")
      } else if (risky(tok)) {
        if (mode != "allowed") report(ln, tok, "lookup tool outside the allowed files")
        else if (!(tok in okTool)) report(ln, tok, "lookup tool is not on the tool list in scripts/private-symbols.txt")
        else if (tok == "dlsym" && !comment) {
          text = rest " " line[ln + 1] " " line[ln + 2] " " line[ln + 3]
          if (text !~ /^[ \t]*\([^",]*,[ \t]*"[A-Za-z0-9_]+"[ \t]*\)/) {
            report(ln, tok, "dlsym must be dlsym(<handle>, \"NAME\") with ONE string literal")
          } else {
            match(text, /"[A-Za-z0-9_]+"/)
            nm = substr(text, RSTART + 1, RLENGTH - 2)
            if (!(nm in listed)) report(ln, tok, "dlsym name \"" nm "\" is not a listed symbol")
          }
        }
      }
    }
  }
}'

violations=0
fail_line() { echo "$1" >&2; violations=1; }

check_file() { # check_file <relative path> <mode>
  hits="$(LC_ALL=C awk -v mode="$2" -v symbols="$symbols" -v tools="$tools" "$scan_awk" "$root/$1")"
  [ -n "$hits" ] || return 0
  violations=1
  printf '%s\n' "$hits" | while IFS="$(printf '\t')" read -r n name reason; do
    echo "$1:$n: $name ($reason)" >&2
  done
}

is_allowed() { printf '%s\n' "$allowed_files" | grep -Fxq -- "$1"; }

is_excluded() {
  while IFS= read -r pat; do
    [ -n "$pat" ] || continue
    # shellcheck disable=SC2254
    case "$1" in $pat) return 0 ;; esac
  done <<EOF
$excludes
EOF
  return 1
}

is_cfamily() {
  lower="$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')"
  case "$lower" in
    *.c | *.cc | *.cpp | *.cxx | *.h | *.hh | *.hpp | *.m | *.mm | *.pch | *.s) return 0 ;;
  esac
  return 1
}

for dir in minimalttab mtte2e mttFixture minimalttabTests; do
  [ -d "$root/$dir" ] || continue
  while IFS= read -r l; do
    fail_line "${l#"$root"/}:1: symlink (the guard does not follow links; replace it with a real file)"
  done < <(find "$root/$dir" -type l | LC_ALL=C sort)
  while IFS= read -r f; do
    rel="${f#"$root"/}"
    if is_excluded "$rel"; then continue; fi
    # shellcheck disable=SC2094
    if ! LC_ALL=C tr -d '\000' <"$f" | cmp -s - "$f"; then
      fail_line "$rel:1: binary (a NUL byte; the guard reads text only. Add an exclude glob for a data file)"
      continue
    fi
    if ! is_allowed "$rel" && is_cfamily "$rel"; then
      fail_line "$rel:1: C-family code needs an owner decision (see scripts/private-symbols.txt)"
    fi
    if is_allowed "$rel"; then check_file "$rel" allowed; else check_file "$rel" other; fi
  done < <(find "$root/$dir" -type f | LC_ALL=C sort)
done

# Every path under "sources:" in project.yml must be inside a scanned root.
if [ -f "$root/project.yml" ]; then
  src_hits="$(LC_ALL=C awk -v q="'" '
    function norm(p) { gsub(/^[ \t]+|[ \t]+$/, "", p); gsub(/"/, "", p); gsub(q, "", p); return p }
    function inroot(p,   i) {
      if (index(p, "..")) return 0
      for (i = 1; i <= 4; i++) if (p == roots[i] || index(p, roots[i] "/") == 1) return 1
      return 0
    }
    function chk(n, p) { p = norm(p); if (p != "" && !inroot(p)) printf "project.yml:%d: %s (sources path outside the scan roots)\n", n, p }
    BEGIN { roots[1] = "minimalttab"; roots[2] = "mtte2e"; roots[3] = "mttFixture"; roots[4] = "minimalttabTests" }
    {
      match($0, /^ */); ind = RLENGTH
      blank = ($0 ~ /^[ \t]*$/ || $0 ~ /^[ \t]*#/)
      if (insrc && !blank && (ind < srcind || (ind == srcind && $0 !~ /^ *- /))) insrc = 0
      if ($0 ~ /^ *sources:/) {
        rest = $0; sub(/^ *sources:[ \t]*/, "", rest)
        if (rest ~ /^\[/) {
          sub(/^\[/, "", rest); sub(/\].*$/, "", rest)
          n = split(rest, a, ","); for (i = 1; i <= n; i++) chk(NR, a[i])
        } else { insrc = 1; srcind = ind; itemind = -1 }
        next
      }
      if (insrc && $0 ~ /^ *- /) {
        if (itemind < 0) itemind = ind
        if (ind == itemind) {
          v = $0; sub(/^ *- /, "", v)
          if (v ~ /^path:/) { sub(/^path:[ \t]*/, "", v); chk(NR, v) }
          else if (v !~ /^[A-Za-z_]+:/) chk(NR, v)
        }
      }
    }' "$root/project.yml")"
  if [ -n "$src_hits" ]; then
    printf '%s\n' "$src_hits" >&2
    violations=1
  fi
fi

config_pattern='SkyLight|CoreGraphicsServices|PrivateFrameworks|-weak_framework|-weak-l'
while IFS= read -r f; do
  [ -f "$f" ] || continue
  LC_ALL=C grep -noE "$config_pattern" "$f" | while IFS=: read -r n match; do
    echo "${f#"$root"/}:$n: $match (private framework or weak link in a config file)" >&2
  done || true
  if LC_ALL=C grep -qE "$config_pattern" "$f"; then violations=1; fi
done < <(
  echo "$root/project.yml"
  find "$root" -maxdepth 3 \( -path "$root/.worktrees" -o -path "$root/build" -o -path "$root/.git" \) -prune \
    -o -type f \( -name '*.xcconfig' -o -name '*.modulemap' -o -name '*.xcconfig.example' \) -print | LC_ALL=C sort
)

while IFS= read -r rel; do
  [ -n "$rel" ] && [ -f "$root/$rel" ] || continue
  if ! head -n 20 "$root/$rel" | grep -q '^// PRIVATE API:'; then
    fail_line "$rel:1: banner (the first 20 lines need the marker line \"// PRIVATE API:\")"
  fi
done <<EOF
$allowed_files
EOF

if [ "$violations" != 0 ]; then
  {
    echo "guard: private symbols belong in ONE marked file (AGENTS.md, \"Clean-room\", second exception)."
    echo "  Fix: move the code into an allowed file (listed in scripts/private-symbols.txt),"
    echo "  or ask the owner for a new decision. Never build a symbol name from pieces."
  } >&2
  exit 1
fi
echo "private symbols: ok"
