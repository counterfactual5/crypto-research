#!/usr/bin/env bash
# thesis/thesis.sh — the shell entry of the thesis stage's register commands and gate: <run dir>
# add|drop|list|done|signpost|catalyst [more]. The entry has taken the run lock, verified the seal and
# validated the arguments. Everything else happens in thesis_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" "$here/scripts/thesis/thesis_calc.pl" "$@"
