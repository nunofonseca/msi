# shellcheck shell=bash
# =========================================================
# Copyright 2019-2026,  Nuno A. Fonseca (nuno dot fonseca at gmail dot com)
#
#
# This is free software: you can redistribute it and/or modify
# it under the terms of the GNU General Public License as published by
# the Free Software Foundation, either version 3 of the License, or
# (at your option) any later version.
#
# This is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
# 
# You should have received a copy of the GNU General Public License
# along with this file.  If not, see <http://www.gnu.org/licenses/>.
#
#
# =========================================================

num_failed=0
num_tests=0

function must_fail {
    local cmd="$*"
    local STATUS=PASSED
    local rc=0
    bash -c "$cmd" 2>/dev/null || rc=$?
    if [ "$rc" -eq 0 ]; then
        STATUS=FAILED
        num_failed=$((num_failed + 1))
    fi
    num_tests=$((num_tests + 1))
    echo "$STATUS $cmd"
}

function must_succeed {
    local cmd="$*"
    local STATUS=PASSED
    local rc=0
    local err_log
    err_log=$(mktemp)
    bash -c "$cmd" 2>"$err_log" || rc=$?
    if [ "$rc" -ne 0 ]; then
        STATUS=FAILED
        cat "$err_log" >&2
        num_failed=$((num_failed + 1))
    fi
    rm -f "$err_log"
    num_tests=$((num_tests + 1))
    echo "$STATUS $cmd"
}

