#!/usr/bin/env bash
# Runs the `filter` step of .github/workflows/ci.yml (the real run block) with a stub gh and several
# versions of scripts/ci-changes.sh. The step may write mac=false only when ci-changes.sh exits with 1
# and the file list is complete; every other case must write mac=true (mtt-zp3.62, review of PR 208).
# Run: scripts/tests/ci-filter-step.test.sh [ci.yml]
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$HERE/../.."
CI="${1:-$ROOT/.github/workflows/ci.yml}"
WORK="$(mktemp -d "${TMPDIR:-/tmp}/ci-filter-step.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
failed=0

# The run block of the filter step: the lines under "run: |" that are indented by 10 spaces.
awk '
  /- id: filter/ { in_step = 1; next }
  in_step && /^        run: \|/ { in_run = 1; next }
  in_run && /^          / { sub(/^          /, ""); print; next }
  in_run && !/^ *$/ { exit }
' "$CI" >"$WORK/step.sh"
[ -s "$WORK/step.sh" ] || { echo "FAIL: cannot find the run block of the filter step in $CI" >&2; exit 1; }

# Stub gh: the files call prints $GH_STUB_ROWS, the PR call prints $GH_STUB_TOTAL; GH_STUB_FAIL makes it fail.
mkdir -p "$WORK/bin"
cat >"$WORK/bin/gh" <<'STUB'
#!/usr/bin/env bash
[ -z "${GH_STUB_FAIL:-}" ] || { echo "gh: stub failure" >&2; exit 1; }
case "$*" in
  *"/files"*) cat "$GH_STUB_ROWS" ;;
  *) echo "$GH_STUB_TOTAL" ;;
esac
STUB
chmod +x "$WORK/bin/gh"

# run_step <name> <want: true|false|fail> <script: real|missing|exit:N> <rows file> [total|none|FAIL] [event]
run_step() {
  local name="$1" want="$2" script="$3" rows="$4" total="${5:-}" event="${6:-pull_request}"
  local dir="$WORK/case" rc=0 got
  rm -rf "$dir"
  mkdir -p "$dir/scripts" "$dir/tmp"
  case "$script" in
    real) cp "$ROOT/scripts/ci-changes.sh" "$dir/scripts/ci-changes.sh" ;;
    missing) ;;
    exit:*) printf '#!/usr/bin/env bash\ncat >/dev/null\nexit %s\n' "${script#exit:}" >"$dir/scripts/ci-changes.sh"; chmod +x "$dir/scripts/ci-changes.sh" ;;
    *) printf 'this is not a script (((\n' >"$dir/scripts/ci-changes.sh"; chmod +x "$dir/scripts/ci-changes.sh" ;;
  esac
  local stub_fail=""
  case "$total" in
    "") total="$(grep -c . "$rows" || true)" ;;
    none) total="" ;;
    FAIL) stub_fail=1; total=1 ;;
  esac
  (
    cd "$dir"
    PATH="$WORK/bin:$PATH" EVENT="$event" REPO=o/r PR_NUMBER=7 RUNNER_TEMP="$dir/tmp" \
      GITHUB_OUTPUT="$dir/out" GITHUB_STEP_SUMMARY="$dir/summary" GH_STUB_ROWS="$rows" GH_STUB_TOTAL="$total" GH_STUB_FAIL="$stub_fail" \
      bash -c "$(cat "$WORK/step.sh")" >"$dir/log" 2>&1
  ) || rc=$?
  got="$(grep -o 'mac=.*' "$dir/out" 2>/dev/null | tail -n 1 || true)"
  if [ "$want" = fail ]; then
    if [ "$rc" != 0 ] && [ "$got" != "mac=false" ]; then echo "ok   $name"; else echo "FAIL $name (step rc=$rc, output '$got')"; failed=1; fi
  elif [ "$rc" = 0 ] && [ "$got" = "mac=$want" ]; then
    echo "ok   $name"
  else
    echo "FAIL $name (step rc=$rc, output '$got', want mac=$want)"; sed 's/^/     /' "$dir/log" | head -n 8; failed=1
  fi
}

rows() { printf '%s\n' "$@" >"$WORK/rows.txt"; echo "$WORK/rows.txt"; }

run_step "docs only: skip" false real "$(rows 'docs/a.md' 'README.md')"
run_step "Swift file: run" true real "$(rows 'docs/a.md' 'minimalttab/A.swift')"
run_step "rename: the old path counts" true real "$(printf 'docs/new.md\tminimalttab/Old.swift\n' >"$WORK/rename.txt"; echo "$WORK/rename.txt")"
run_step "push (main): run" true real "$(rows 'docs/a.md')" 1 push

awk 'BEGIN { print "minimalttab/A.swift"; for (i = 0; i < 3500; i++) print "docs/some/long/path/number-" i "-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.md" }' >"$WORK/big.txt"
run_step "3500 paths, Swift first: run (no SIGPIPE)" true real "$WORK/big.txt"
tail -n +2 "$WORK/big.txt" >"$WORK/big-docs.txt"
run_step "3500 docs paths: skip" false real "$WORK/big-docs.txt"

run_step "ci-changes.sh missing (127): run" true missing "$(rows 'minimalttab/A.swift')"
run_step "ci-changes.sh broken (syntax error): run" true broken "$(rows 'docs/a.md')"
run_step "ci-changes.sh exits 2: run" true exit:2 "$(rows 'docs/a.md')"
run_step "ci-changes.sh exits 141: run" true exit:141 "$(rows 'docs/a.md')"
run_step "ci-changes.sh exits 126: run" true exit:126 "$(rows 'docs/a.md')"
run_step "ci-changes.sh exits 1: skip" false exit:1 "$(rows 'docs/a.md')"
run_step "ci-changes.sh exits 0: run" true exit:0 "$(rows 'docs/a.md')"

run_step "list shorter than changed_files: run" true real "$(rows 'docs/a.md')" 3001
run_step "changed_files empty: run" true real "$(rows 'docs/a.md')" none
run_step "gh fails: the step fails, it never says skip" fail real "$(rows 'docs/a.md')" FAIL
exit "$failed"
