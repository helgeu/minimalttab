#!/usr/bin/env bash
# Fail when a private symbol, dlsym, dlopen, RTLD_* or @_silgen_name appears outside the allowed files.
# Usage: check-private-symbols.sh [--root DIR] [--config FILE]
#   --root DIR     Repo root to scan (default: this repo).
#   --config FILE  The list of allowed files and symbols (default: scripts/private-symbols.txt).
#
# Why: the owner allows private accessibility calls in ONE clearly marked place (AGENTS.md,
# "Clean-room", second exception). This guard keeps them there.
#
# Rules (scan: *.swift *.m *.h *.c under minimalttab/, mtte2e/, mttFixture/, minimalttabTests/):
#   1. Outside the allowed files, these are violations: every listed symbol, any name that
#      starts with _AX, dlsym, dlopen, a name that starts with RTLD_, and _silgen_name.
#   2. Everywhere, also in the allowed files, private Space API is a violation: a name that
#      starts with CGS or SLS followed by a capital letter (CGSize is fine), and any name
#      that holds SkyLight or CoreGraphicsServices (this includes an import).
#   3. In an allowed file, a name that starts with _AX must be on the list, and every dlsym
#      call must pass ONE string literal as the symbol name (no + or string interpolation,
#      no variable). The literal may span up to three lines after dlsym.
#   4. Every allowed file that exists has the line "// PRIVATE API:" in its first 20 lines.
# A "name" is a run of letters, digits and underscores that does not start with a digit.
# So mySLSCount and CGSize are fine; SLSCount and CGSConnectionID are violations.
#
# The guard ignores text after // on a line and text inside /* */ blocks (they nest, as in
# Swift). A // or /* inside a string literal is not a comment.
# What the guard cannot see:
#   - A symbol name built from pieces outside the allowed files (for example
#     "_AX" + "UIElementGetWindow") when no dlsym or other forbidden name shows. Rule 3 closes
#     this hole inside the allowed files, where dlsym must take a literal.
#   - Raw strings, a quote inside a C character literal ('"'), and a comment marker inside a
#     multi-line string. A wrong guess here can only add violations, never hide a name.
#   - Other file types (for example .mm or .xcconfig) and other folders.
#   - Names that the linker resolves without source text (for example a linker flag).
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
root="$(cd "$HERE/.." && pwd)"
config=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --root) root="$(cd "$2" && pwd)"; shift 2 ;;
    --config) config="$2"; shift 2 ;;
    *) echo "usage: check-private-symbols.sh [--root DIR] [--config FILE]" >&2; exit 2 ;;
  esac
done
[ -n "$config" ] || config="$HERE/private-symbols.txt"
[ -f "$config" ] || { echo "guard: config not found: $config" >&2; exit 2; }

allowed_files="$(awk '$1 == "file" { print $2 }' "$config")"
symbols="$(awk '$1 == "symbol" { printf "%s ", $2 }' "$config")"

# awk prints "line<TAB>name<TAB>reason" for each violation of one file.
# Variables: mode (allowed or other), symbols (space-separated list).
# shellcheck disable=SC2016
scan_awk='
function strip(line,    i, n, c, d, out, instr) {
  n = length(line); out = ""; instr = 0
  for (i = 1; i <= n; i++) {
    c = substr(line, i, 1); d = substr(line, i, 2)
    if (depth > 0) {
      if (d == "*/") { depth--; i++; out = out " " }
      else if (d == "/*") { depth++; i++ }
      continue
    }
    if (instr) {
      out = out c
      if (c == "\\") { out = out substr(line, i + 1, 1); i++ }
      else if (c == "\"") instr = 0
      continue
    }
    if (c == "\"") { instr = 1; out = out c; continue }
    if (d == "//") break
    if (d == "/*") { depth++; i++; continue }
    out = out c
  }
  return out
}
function report(n, name, reason) { printf "%d\t%s\t%s\n", n, name, reason }
BEGIN {
  ns = split(symbols, list, " ")
  for (i = 1; i <= ns; i++) listed[list[i]] = 1
}
{ code[FNR] = strip($0); last = FNR }
END {
  for (ln = 1; ln <= last; ln++) {
    rest = code[ln]
    while (match(rest, /[A-Za-z0-9_]+/)) {
      tok = substr(rest, RSTART, RLENGTH)
      rest = substr(rest, RSTART + RLENGTH)
      if (tok ~ /^[0-9]/) continue
      if (tok ~ /^CGS[A-Z]/ || tok ~ /^SLS[A-Z]/ || index(tok, "SkyLight") || index(tok, "CoreGraphicsServices")) {
        report(ln, tok, "private Space API or private framework: not allowed anywhere")
      } else if (mode == "allowed") {
        if (tok ~ /^_AX/ && !(tok in listed))
          report(ln, tok, "private symbol is not on the owner list in scripts/private-symbols.txt")
      } else if (tok in listed || tok ~ /^_AX/ || tok == "dlsym" || tok == "dlopen" || tok ~ /^RTLD_/ || tok == "_silgen_name") {
        report(ln, tok, "private symbol or risky call outside the allowed files")
      }
    }
    if (mode == "allowed" && index(code[ln], "dlsym")) {
      text = code[ln] " " code[ln + 1] " " code[ln + 2] " " code[ln + 3]
      while ((p = index(text, "dlsym")) > 0) {
        text = substr(text, p)
        if (text !~ /^dlsym[ \t]*\([^"]*"[A-Za-z0-9_]+"[ \t]*\)/)
          report(ln, "dlsym", "dlsym must take ONE string literal as the symbol name")
        text = substr(text, 6)
      }
    }
  }
}'

violations=0
check_file() { # check_file <relative path> <mode>
  hits="$(awk -v mode="$2" -v symbols="$symbols" "$scan_awk" "$root/$1")"
  [ -n "$hits" ] || return 0
  violations=1
  printf '%s\n' "$hits" | while IFS="$(printf '\t')" read -r n name reason; do
    echo "$1:$n: $name ($reason)" >&2
  done
}

is_allowed() {
  printf '%s\n' "$allowed_files" | grep -Fxq -- "$1"
}

for dir in minimalttab mtte2e mttFixture minimalttabTests; do
  [ -d "$root/$dir" ] || continue
  while IFS= read -r f; do
    rel="${f#"$root"/}"
    if is_allowed "$rel"; then check_file "$rel" allowed; else check_file "$rel" other; fi
  done < <(find "$root/$dir" -type f \( -name '*.swift' -o -name '*.m' -o -name '*.h' -o -name '*.c' \) | LC_ALL=C sort)
done

while IFS= read -r rel; do
  [ -n "$rel" ] && [ -f "$root/$rel" ] || continue
  if ! head -n 20 "$root/$rel" | grep -q '^// PRIVATE API:'; then
    echo "$rel:1: banner (the first 20 lines need the marker line \"// PRIVATE API:\")" >&2
    violations=1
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
