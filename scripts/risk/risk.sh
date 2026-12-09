#!/usr/bin/env bash
# risk/risk.sh — the shell entry of the risk stage's commands: <run dir>
# add | cover | list | gate | sources. The entry crypto_research_ctl.sh
# has taken the run lock, verified the seal and validated the argument shapes. Everything else happens
# in risk_calc.pl (the sources table is this stage's to print).
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" \
    "$here/scripts/risk/risk_calc.pl" "$@"
