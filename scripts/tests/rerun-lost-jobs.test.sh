#!/usr/bin/env bash
# Tests for rerun-lost-jobs.sh with a stub gh: what it fetches, when it reruns, and how it treats failed reads.
# Run: scripts/tests/rerun-lost-jobs.test.sh
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
SCRIPT="$HERE/../rerun-lost-jobs.sh"
TMP="$(mktemp -d "${TMPDIR:-/tmp}/rerun-lost-jobs-test.XXXXXX")"
trap 'rm -rf "$TMP"' EXIT
fails=0
fail() { echo "FAIL: $1" >&2; fails=$((fails + 1)); }

mkdir "$TMP/bin"
cat >"$TMP/bin/gh" <<'FAKE'
#!/usr/bin/env bash
echo "gh $*" >>"$FAKE_LOG"
case "$*" in
  "api --paginate repos/o/r/actions/runs/99/attempts/"*"/jobs")
    [ -z "${FAKE_JOBS_FAIL:-}" ] || { echo "HTTP 500" >&2; exit 1; }
    cat "$FAKE_JOBS" ;;
  "api --paginate repos/o/r/check-runs/"*"/annotations")
    id="${3#repos/o/r/check-runs/}"; id="${id%/annotations}"
    if [ -f "$FAKE_DIR/ann-$id" ]; then cat "$FAKE_DIR/ann-$id"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  "run rerun 99 --failed -R o/r") ;;
  *) echo "fake gh: unexpected call $*" >&2; exit 99 ;;
esac
FAKE
chmod +x "$TMP/bin/gh"
export FAKE_DIR="$TMP" FAKE_LOG="$TMP/gh.log"

NA='[{"message":"The job was not acquired by Runner of type hosted even after multiple attempts"}]'
OTHER='[{"message":"Process completed with exit code 1."}]'
job() { printf '{"id":%s,"name":"%s","conclusion":"%s","steps":%s}' "$1" "$2" "$3" "$4"; }
page() { printf '{"total_count":1,"jobs":[%s]}\n' "$1"; }

# go <name> <attempt> <want-rc> <want-output-pattern> <want-rerun 0|1>; the pages are in $TMP/jobs
go() {
  local name="$1" attempt="$2" want_rc="$3" pat="$4" want_rerun="$5" rc=0 out reran=0
  : >"$TMP/gh.log"
  out="$(env PATH="$TMP/bin:$PATH" REPO=o/r RUN_ID=99 RUN_ATTEMPT="$attempt" FAKE_JOBS="$TMP/jobs" "$SCRIPT" 2>&1)" || rc=$?
  if grep -q '^gh run rerun' "$TMP/gh.log"; then reran=1; fi
  if [ "$rc" != "$want_rc" ]; then fail "$name: exit $rc, want $want_rc ($out)"; fi
  grep -q -- "$pat" <<<"$out" || fail "$name: output lacks '$pat' ($out)"
  if [ "$reran" != "$want_rerun" ]; then fail "$name: rerun called=$reran, want $want_rerun"; fi
}

echo "$NA" >"$TMP/ann-1"
echo "$OTHER" >"$TMP/ann-3"

page "$(job 1 check cancelled '[]'),$(job 2 lint success '[{"name":"x"}]')" >"$TMP/jobs"
go "lost job is rerun" 1 0 "attempt 1: rerun" 1
grep -q "^gh run rerun 99 --failed -R o/r$" "$TMP/gh.log" || fail "the rerun call is wrong: $(cat "$TMP/gh.log")"
if grep -q "check-runs/2/" "$TMP/gh.log"; then fail "the annotations of a passed job were read"; fi
go "last attempt is not rerun" 3 0 "skip: attempt 3" 0

page "$(job 3 check failure '[{"name":"Check"}]')" >"$TMP/jobs"
go "real failure is not rerun" 1 0 "skip: a failed job" 0

page "$(job 1 check cancelled '[]'),$(job 3 lint timed_out '[{"name":"x"}]')" >"$TMP/jobs"
go "a timed-out job blocks the rerun" 1 0 "skip: a failed job ran steps or has no not-acquired annotation: lint" 0
grep -q "check-runs/3/annotations" "$TMP/gh.log" || fail "the annotations of a timed-out job are not read"

# Two pages of jobs: the lost job is on the second page.
{ page "$(job 2 lint success '[{"name":"x"}]')"; page "$(job 1 check cancelled '[]')"; } >"$TMP/jobs"
go "jobs of the second page count" 1 0 "attempt 1: rerun" 1

# Two pages of annotations: the not-acquired text is on the second page.
printf '%s\n%s\n' "$OTHER" "$NA" >"$TMP/ann-5"
page "$(job 5 check cancelled '[]')" >"$TMP/jobs"
go "annotations of the second page count" 1 0 "attempt 1: rerun" 1

# A missing check run (404): warn, count the job as a real failure, skip, stay green.
page "$(job 7 check cancelled '[]')" >"$TMP/jobs"
go "404 on the annotations does not fail the workflow" 1 0 "warning: cannot read the annotations of job 7" 0
grep -q "skip: a failed job" <<<"$(env PATH="$TMP/bin:$PATH" REPO=o/r RUN_ID=99 RUN_ATTEMPT=1 FAKE_JOBS="$TMP/jobs" "$SCRIPT" 2>&1)" || fail "a 404 must give skip"

# A failed read of the job list fails loudly and reruns nothing.
page "$(job 1 check cancelled '[]')" >"$TMP/jobs"
: >"$TMP/gh.log"
rc=0
env PATH="$TMP/bin:$PATH" REPO=o/r RUN_ID=99 RUN_ATTEMPT=1 FAKE_JOBS="$TMP/jobs" FAKE_JOBS_FAIL=1 "$SCRIPT" >/dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || fail "a failed job-list read must fail the script"
if grep -q '^gh run rerun' "$TMP/gh.log"; then fail "a failed job-list read must not rerun"; fi

# Missing env
rc=0
env PATH="$TMP/bin:$PATH" REPO=o/r RUN_ID=99 "$SCRIPT" >/dev/null 2>&1 || rc=$?
[ "$rc" != 0 ] || fail "a missing RUN_ATTEMPT must fail"

if [ "$fails" -eq 0 ]; then echo "rerun-lost-jobs tests ok"; fi
exit "$fails"
