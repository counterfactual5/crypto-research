#!/usr/bin/env bash
# fundamentals/fundamentals.sh — the shell entry of the fundamentals stage: <run dir>
# [--llama <slug> --basis "<basis>"] or <run dir> --done. The entry has taken the run lock and verified
# the seal. Everything else happens in fundamentals_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" \
    "$here/scripts/fundamentals/fundamentals_calc.pl" "$@"
