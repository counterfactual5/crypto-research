#!/usr/bin/env bash
# report/report.sh — the shell entry of the report stage's commands: <run dir>
# narr set | narr list | exe set | render | check | gate | brief. The entry crypto_research_ctl.sh
# has taken the run lock, verified the seal and validated the argument shapes. Everything else happens
# in report_calc.pl (REPORT.md / BRIEF.md are rendered from the ledger; they are not sealed tables).
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" -I"$here/scripts/fetch" \
    "$here/scripts/report/report_calc.pl" "$@"
