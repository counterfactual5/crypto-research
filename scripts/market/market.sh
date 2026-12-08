#!/usr/bin/env bash
# market/market.sh — the shell entry of the market stage: <run dir>. The entry has taken the run lock and
# verified the seal. Everything else happens in market_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" -I"$here/scripts/market" \
    "$here/scripts/market/market_calc.pl" "$@"
