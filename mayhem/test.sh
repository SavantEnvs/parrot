#!/usr/bin/env bash
#
# mayhem/test.sh — run Parrot's own core test programs (t/op, t/pmc, t/oo: the PIR test files, which
# check results with Parrot's Test::More and emit TAP) against the normal-flags build that
# mayhem/build.sh left in mayhem/build-test/. Each test program is one CTRF test; a program passes
# only when every TAP assertion in it passes and its plan is complete.
set -uo pipefail
[ -n "${SOURCE_DATE_EPOCH:-}" ] || unset SOURCE_DATE_EPOCH
: "${MAYHEM_JOBS:=$(nproc)}"
: "${SRC:=/mayhem}"
cd "$SRC"

emit_ctrf() {
  local tool="$1" passed="$2" failed="$3" skipped="${4:-0}" pending="${5:-0}" other="${6:-0}"
  local tests=$(( passed + failed + skipped + pending + other ))
  cat > "${CTRF_REPORT:-$SRC/ctrf-report.json}" <<JSON
{
  "results": {
    "tool": { "name": "$tool" },
    "summary": {
      "tests": $tests,
      "passed": $passed,
      "failed": $failed,
      "pending": $pending,
      "skipped": $skipped,
      "other": $other
    }
  }
}
JSON
  printf 'CTRF {"results":{"tool":{"name":"%s"},"summary":{"tests":%d,"passed":%d,"failed":%d,"pending":%d,"skipped":%d,"other":%d}}}\n' \
    "$tool" "$tests" "$passed" "$failed" "$pending" "$skipped" "$other"
  [ "$failed" -eq 0 ]
}

T="$SRC/mayhem/build-test"
if [ ! -x "$T/parrot" ]; then
  echo "test.sh: $T/parrot missing — mayhem/build.sh must build it" >&2
  emit_ctrf "prove-parrot" 0 1
  exit 1
fi
cd "$T"

# Test programs left out (they need things the image does not have, or fail on this host):
SKIP_RE='^$'
[ -f "$SRC/mayhem/test-skip.txt" ] && SKIP_RE="$(grep -v '^#' "$SRC/mayhem/test-skip.txt" | grep . | paste -sd'|')"

LIST=()
for f in t/op/*.t t/pmc/*.t t/oo/*.t; do
  head -1 "$f" | grep -q '^#! *\./parrot' || continue
  echo "$f" | grep -Eqx "$SKIP_RE" && continue
  LIST+=("$f")
done

out="$(prove -j"$MAYHEM_JOBS" -e ./parrot "${LIST[@]}" 2>&1)"
echo "$out" | tail -40

files=${#LIST[@]}
# Each failing program gets one "t/<file>.t  (Wstat: ...)" line in prove's Test Summary Report.
failed=$(echo "$out" | sed -n '/^Test Summary Report/,$p' | grep -cE '^t/[^ ]+\.t +\(Wstat')
# A run that never reached the summary line (crashed harness) counts every program as failed.
echo "$out" | grep -q '^Result: ' || failed=$files
echo "$out" | grep -q '^Result: PASS' || [ "$failed" -gt 0 ] || failed=$files
emit_ctrf "prove-parrot" $(( files - failed )) "$failed"
