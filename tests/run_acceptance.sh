#!/usr/bin/env bash
# tests/run_acceptance.sh — runs every tests/acceptance/*.sh, stops at the first failure.
# Exit: 0 every probe passed | 1 a probe failed. The Makefile `test` target runs this after tests/run.sh;
# the probes themselves drive the entry end to end, so tests/run.sh must never call this file.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

failed=0
ran=0
for p in "$here"/acceptance/*.sh; do
    ran=$((ran + 1))
    name="$(basename "$p")"
    echo "== acceptance: $name"
    if bash "$p"; then
        echo "ok $name"
    else
        rc=$?
        echo "FAIL $name (exit $rc)"
        failed=$((failed + 1))
        break
    fi
done

if [[ "$ran" -eq 0 ]]; then
    echo "no acceptance probes in tests/acceptance/" >&2
    exit 2
fi
[[ "$failed" -eq 0 ]]
