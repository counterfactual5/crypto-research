#!/usr/bin/env bash
# scope/scope.sh — the shell entry of the scope stage: <run dir> [--id <coingecko id>]. The entry has taken
# the run lock and verified the seal. Everything else happens in scope_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" "$here/scripts/scope/scope_calc.pl" "$@"
