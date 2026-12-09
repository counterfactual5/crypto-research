#!/usr/bin/env bash
# tests/run.sh — the test entry of the repository (Makefile target `test`; `make verify` runs lint first).
# Runs every tests/cases/*.sh in its own subshell with tests/lib.sh sourced, then every tests/perl/*.t with perl.
# No case may reach the network or the real research home: fetches go through the fetch stub the entry script
# honours, and HOME / the research home are pointed at temp directories by the case.
# Exit: 0 all passed | 1 a case failed (its output is printed) | 2 the tests themselves could not run.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"
CR_ROOT="$(cd "$here/.." && pwd -P)"
export CR_ROOT
CR_TEST_HOME="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-tests.XXXXXX")" || exit 2
export CR_TEST_HOME
export HOME="$CR_TEST_HOME" # a case that needs a home makes its own with cr_tmp
cleanup() { rm -rf "$CR_TEST_HOME"; }
trap cleanup EXIT
trap 'cleanup; exit 130' INT TERM

run_case() { # <case file>: exit 1 (after printing its output) when one of its assertions failed, when
    # the case ran no assertion at all, or when one assertion name sits on two assertions (a name that
    # describes two different checks is how a misnamed assertion hides; pipeline.md §12)
    local c="$1" name out rc n_ok dups
    name="$(basename "$c" .sh)"
    out="$(
        export CR_CASE="$name"
        export CR_TMPDIRS_FILE="$CR_TEST_HOME/tmpdirs.$name" # what cr_tmp made in subshells of this case
        cr_cleanup() { # removes what cr_tmp made: the array of this shell and the manifest the subshells wrote;
                       # an empty array must not be expanded under set -u (bash 3.2)
            local d
            [[ ${#CR_TMPDIRS[@]} -gt 0 ]] && rm -rf "${CR_TMPDIRS[@]}"
            if [[ -n "${CR_TMPDIRS_FILE:-}" && -f "$CR_TMPDIRS_FILE" ]]; then
                while IFS= read -r d; do [[ -n "$d" ]] && rm -rf "$d"; done < "$CR_TMPDIRS_FILE"
            fi
            return 0
        }
        trap cr_cleanup EXIT
        . "$here/lib.sh"
        # shellcheck disable=SC1090 # the case is a file chosen at run time
        . "$c"
    )"; rc=$?
    if [[ "$rc" -eq 0 ]]; then
        n_ok="$(printf '%s\n' "$out" | grep -c '^ok   ')"
        if [[ "$n_ok" -eq 0 ]]; then
            printf 'FAIL %s (no assertion ran)\n' "$name"
            return 1
        fi
        dups="$(printf '%s\n' "$out" | grep '^ok   ' | sed 's/^ok   //' | sort | uniq -d | paste -sd'|' -)"
        if [[ -n "$dups" ]]; then
            printf 'FAIL %s (one assertion name on two assertions: %s)\n' "$name" "$dups"
            return 1
        fi
        printf 'pass %s (%s assertions)\n' "$name" "$n_ok"
    else
        printf 'FAIL %s\n' "$name"
        printf '%s\n' "$out" | grep -v '^ok   '
    fi
    return "$rc"
}

run_perl() { # <.t file>: a perl unit test; it loads the module it tests with `use lib "$ENV{CR_ROOT}/scripts/..."`
    local t="$1"
    if perl "$t"; then printf 'pass perl/%s\n' "$(basename "$t")"
    else printf 'FAIL perl/%s\n' "$(basename "$t")"; return 1; fi
}

failed=0
shopt -s nullglob
cases=("$here"/cases/*.sh)
[[ ${#cases[@]} -gt 0 ]] || { echo "no test cases in tests/cases/" >&2; exit 2; }
for c in "${cases[@]}"; do run_case "$c" || failed=$((failed + 1)); done
for t in "$here"/perl/*.t; do run_perl "$t" || failed=$((failed + 1)); done

if [[ "$failed" -gt 0 ]]; then
    echo "FAILED: $failed case(s)"
    exit 1
fi
echo "all tests passed"
