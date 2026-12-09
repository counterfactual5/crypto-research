#!/usr/bin/env bash
# tests/run_acceptance.sh — runs every tests/acceptance/*.sh, stops at the first failure.
# Exit: 0 every probe passed | 1 a probe failed or tripped a guard | 2 the runner itself could not run.
# The Makefile `test` target runs this after tests/run.sh; the probes themselves drive the entry end to
# end, so tests/run.sh must never call this file.
# A probe that passes counts for nothing on its own: it must end with its summary line
# "# <n> assertions, <f> failed", and its <n> must not be below the floor registered for it in floor_of
# (docs/design/pipeline.md §12). A new probe registers its floor there when it is written.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

floor_of() { # <probe file name> -> the fewest assertions it may run and still count; 0 = not registered
    case "$1" in
        r1_pipeline.sh) echo 300 ;;
        r2_fundamentals.sh) echo 200 ;;
        r3_thesis.sh) echo 250 ;;
        r4_valuation.sh) echo 1300 ;;
        r5_risk.sh) echo 350 ;;
        r6_report.sh) echo 300 ;;
        r7_skill_closure.sh) echo 70 ;;
        r8_smoke.sh) echo 40 ;;
        r9_closure.sh) echo 70 ;;
        *) echo 0 ;;
    esac
}

acceptance_main() {
    local p name out rc n f floor rest
    [[ -d "$here/acceptance" ]] || { echo "no acceptance probes in tests/acceptance/" >&2; return 2; }
    shopt -s nullglob
    local probes=("$here"/acceptance/*.sh)
    [[ ${#probes[@]} -gt 0 ]] || { echo "no acceptance probes in tests/acceptance/" >&2; return 2; }
    for p in "${probes[@]}"; do
        name="$(basename "$p")"
        echo "== acceptance: $name"
        out="$(bash "$p" 2>&1)"; rc=$?
        printf '%s\n' "$out" | grep -v '^ok '
        if [[ "$rc" -ne 0 ]]; then
            echo "FAIL $name (exit $rc)"
            return 1
        fi
        rest="$(printf '%s\n' "$out" | tail -n 1)"
        if [[ ! "$rest" =~ ^#\ ([0-9]+)\ assertions,\ ([0-9]+)\ failed$ ]]; then
            echo "FAIL $name: its last line is not the summary \"# <n> assertions, <f> failed\" (got: $rest)"
            return 1
        fi
        n="${BASH_REMATCH[1]}"; f="${BASH_REMATCH[2]}"
        if [[ "$f" -ne 0 ]]; then
            echo "FAIL $name ($f failed assertions with exit 0)"
            return 1
        fi
        floor="$(floor_of "$name")"
        if [[ "$floor" -eq 0 ]]; then
            echo "FAIL $name: no floor registered for its assertion count — add it to floor_of in tests/run_acceptance.sh"
            return 1
        fi
        if [[ "$n" -lt "$floor" ]]; then
            echo "FAIL $name: ran $n assertions, below its floor of $floor"
            return 1
        fi
        echo "ok $name"
    done
    return 0
}

if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
    acceptance_main
fi
