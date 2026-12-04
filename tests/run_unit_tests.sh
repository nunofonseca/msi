#!/usr/bin/env bash
# =========================================================
# Copyright 2026,  Nuno A. Fonseca (nuno dot fonseca at gmail dot com)
#
# Unit tests for MSI scripts and test harness.
# Runs standalone without requiring external bioinformatics tools.
# =========================================================

set -uo pipefail

PATH2SCRIPT=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
REPO_ROOT=$(cd "$PATH2SCRIPT/.." && pwd)

UNIT_FAILED=0
UNIT_TOTAL=0

run_unit_test() {
    local name=$1
    local fn=$2
    UNIT_TOTAL=$((UNIT_TOTAL + 1))
    local err_log
    err_log=$(mktemp)
    if "$fn" 2>"$err_log"; then
        echo "PASSED [unit] $name"
    else
        echo "FAILED [unit] $name"
        cat "$err_log" >&2
        UNIT_FAILED=$((UNIT_FAILED + 1))
    fi
    rm -f "$err_log"
}

# ---------------------------------------------------------
# Tests for tests/tests_aux.sh and tests/run_tests.sh
# ---------------------------------------------------------

# Bug 1: tests_aux.sh failed under `set -e` because `let num_failed=0` returns exit status 1.
test_aux_works_under_set_e() {
    bash -c "set -e; source \"$PATH2SCRIPT/tests_aux.sh\"; [ \"\$num_failed\" -eq 0 ] && [ \"\$num_tests\" -eq 0 ]"
}

# Bug 2: must_succeed re-executed a failing command a second time to display stderr.
test_must_succeed_runs_once_on_failure() {
    local counter_file
    counter_file=$(mktemp)
    echo 0 > "$counter_file"
    bash -c "
        source \"$PATH2SCRIPT/tests_aux.sh\"
        must_succeed 'c=\$(cat \"$counter_file\"); echo \$((c + 1)) > \"$counter_file\"; exit 1' >/dev/null 2>&1
    "
    local count
    count=$(cat "$counter_file")
    rm -f "$counter_file"
    if [ "$count" -ne 1 ]; then
        echo "Expected failing command to run once, but it ran $count times" >&2
        return 1
    fi
}

# Bug 3: tests/run_tests.sh had a tautological `zdiff -q file file` on t2.
test_run_tests_no_tautological_zdiff() {
    local bad_line
    bad_line=$(awk '
        /zdiff/ {
            for (i = 1; i <= NF; i++) {
                if ($i ~ /running\.stats\.tsv\.gz/ && $(i+1) ~ /running\.stats\.tsv\.gz/) {
                    a = $i; b = $(i+1)
                    gsub(/"/, "", a); gsub(/"/, "", b)
                    if (a == b) { print NR ": " $0 }
                }
            }
        }
    ' "$PATH2SCRIPT/run_tests.sh")
    if [ -n "$bad_line" ]; then
        echo "Found tautological zdiff comparing a file to itself: $bad_line" >&2
        return 1
    fi
}

# Bug 4: tests/run_tests.sh had a bare `exit` before `exit $num_failed`,
# causing it to exit 0 even when tests fail.
test_run_tests_exits_nonzero_on_failure() {
    # Check there is no bare `exit` (without argument) before the end of run_tests.sh
    if grep -Eq '^[[:space:]]*exit[[:space:]]*$' "$PATH2SCRIPT/run_tests.sh"; then
        echo "Found bare 'exit' in tests/run_tests.sh that masks test failures" >&2
        return 1
    fi
    # Also verify dynamically: run tests_aux.sh with a failing test and check exit logic
    local rc=0
    bash -c "
        source \"$PATH2SCRIPT/tests_aux.sh\"
        must_succeed 'false' >/dev/null 2>&1
        [ \"\$num_failed\" -gt 0 ]
    " || rc=$?
    return "$rc"
}

# Bug 5: tests/run_tests.sh evaluated $(zcat ...) prematurely in double quotes,
# so comparing two missing files evaluated `[ 0 == 0 ]` and falsely passed.
test_run_tests_no_premature_zcat_expansion() {
    if grep -Eq 'must_succeed[[:space:]]+"[^"]*\$\(zcat' "$PATH2SCRIPT/run_tests.sh"; then
        echo "Found unescaped \$(zcat ...) inside double-quoted must_succeed in tests/run_tests.sh" >&2
        return 1
    fi
}

run_unit_test "tests_aux.sh loads cleanly under set -e" test_aux_works_under_set_e
run_unit_test "must_succeed executes failing command only once" test_must_succeed_runs_once_on_failure
run_unit_test "run_tests.sh has no tautological zdiff" test_run_tests_no_tautological_zdiff
run_unit_test "run_tests.sh has no bare exit masking failures" test_run_tests_exits_nonzero_on_failure
run_unit_test "run_tests.sh defers zcat expansion inside must_succeed" test_run_tests_no_premature_zcat_expansion

echo "Unit tests failed: $UNIT_FAILED / $UNIT_TOTAL"
if [ "$UNIT_FAILED" -ne 0 ]; then
    exit 1
fi
exit 0
