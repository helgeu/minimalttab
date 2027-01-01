#!/usr/bin/env bash
# Lint the STAGED content of the staged Swift files with SwiftLint.
# Usage: swiftlint-staged.sh      (the pre-commit hook runs it; it takes no arguments)
#
# - Files: staged .swift files (added, copied, modified, renamed) inside the folders
#   that `.swiftlint.yml` lists under `included:`. SwiftLint ignores `included:` for
#   files that we name, so this script filters them.
# - Content: the script writes the staged version of each file (`git show :path`) to a
#   temporary tree with the same relative name, and lints that tree. A later edit in
#   the working tree does not count.
# - Config: the staged `.swiftlint.yml`.
# - Every finding in a staged file blocks (`--strict`: warnings too). Fix it; there is no baseline.
# - Tool: `swiftlint` from PATH when it exists, else `nix shell nixpkgs#swiftlint` (the
#   registry nixpkgs; no pin, so it is the current SwiftLint; the first run downloads it).
#   Neither `swiftlint` nor `nix`: exit 1 with a message (fail closed). Not in check.sh or CI.
set -euo pipefail

die() {
  echo "swiftlint-staged: $*" >&2
  exit 1
}

cd "$(git rev-parse --show-toplevel)"

staged=()
while IFS= read -r -d '' f; do staged+=("$f"); done \
  < <(git diff --cached --name-only -z --diff-filter=ACMR -- '*.swift')
[ "${#staged[@]}" -gt 0 ] || exit 0

git cat-file -e :.swiftlint.yml 2>/dev/null || die ".swiftlint.yml is not in the index"

dirs=()
while IFS= read -r d; do dirs+=("$d"); done < <(
  git show :.swiftlint.yml |
    awk '/^included:/ {on = 1; next} /^[^ #-]/ {on = 0} on && /^ *- / {sub(/^ *- */, ""); print}'
)
[ "${#dirs[@]}" -gt 0 ] || die "no 'included:' folders in .swiftlint.yml"

files=()
for f in "${staged[@]}"; do
  for d in "${dirs[@]}"; do
    case "$f" in "$d"/*) files+=("$f"); break ;; esac
  done
done
[ "${#files[@]}" -gt 0 ] || exit 0

if command -v swiftlint >/dev/null 2>&1; then
  runner=(swiftlint)
elif command -v nix >/dev/null 2>&1; then
  runner=(nix --extra-experimental-features 'nix-command flakes' shell nixpkgs#swiftlint -c swiftlint)
else
  die "neither 'swiftlint' nor 'nix' is installed. Install nix with the nix setup (~/git/github/setup/nix)."
fi

work="$(mktemp -d "${TMPDIR:-/tmp}/swiftlint-staged.XXXXXX")"
trap 'rm -rf "$work"' EXIT
work="$(cd "$work" && pwd -P)"
mkdir "$work/tree"
git show :.swiftlint.yml >"$work/tree/.swiftlint.yml"
for f in "${files[@]}"; do
  mkdir -p "$work/tree/$(dirname "$f")"
  git show ":$f" >"$work/tree/$f"
done

code=0
(cd "$work/tree" && "${runner[@]}" lint --quiet --strict --no-cache --force-exclude \
  "${files[@]}") >"$work/out" 2>&1 || code=$?
if [ "$code" -ne 0 ]; then
  sed "s|$work/tree/||g" "$work/out" >&2
  echo "swiftlint-staged: SwiftLint findings in the staged files (exit $code). Fix them." >&2
  exit 1
fi
