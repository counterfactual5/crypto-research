#!/usr/bin/env bash
# claims/claims.sh — the shell entry of the claim command: <run dir> add --topic <t> --text "<x>"
# --source "<s>" [--date <d>] [--note "<n>"] or <run dir> list. The entry has taken the run lock,
# verified the seal and validated the arguments. Everything else happens in claims_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" "$here/scripts/claims/claims_calc.pl" "$@"
