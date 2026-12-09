#!/usr/bin/env bash
# valuation/valuation.sh — the shell entry of the valuation stage's commands: <run dir>
# peer add | assumption add | scenario add | ruling add | calc | gate. The entry crypto_research_ctl.sh
# has taken the run lock, verified the seal and validated the argument shapes. Everything else happens
# in valuation_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" \
    "$here/scripts/valuation/valuation_calc.pl" "$@"
