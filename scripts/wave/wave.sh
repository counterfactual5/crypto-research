#!/usr/bin/env bash
# wave/wave.sh — read-only orchestration hint: <run dir>. Prints READY packets for the current wave
# (docs/design/orchestration.md). The entry has taken the run lock and verified the seal.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)" # the skill root

exec perl -I"$here/scripts/ledger" "$here/scripts/wave/wave_calc.pl" "$@"
