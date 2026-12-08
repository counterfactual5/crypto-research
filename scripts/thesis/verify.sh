#!/usr/bin/env bash
# thesis/verify.sh — the shell entry of the verify command: <run dir>. The entry has taken the run lock,
# verified the seal and resolved the research entry command once (CR_RESEARCH_CMD, from
# CRYPTO_RESEARCH_RESEARCH with the skill's default). Everything else happens in verify_calc.pl.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" "$here/scripts/thesis/verify_calc.pl" "$@"
