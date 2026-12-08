#!/usr/bin/env bash
# crypto_research_ctl.sh — the one entry of the crypto-research skill. Scaffold: only `version` and `help` exist.
# Exit codes: 0 ok | 1 refused | 2 usage | 3 gate not met | 12 LEDGER TAMPER
# Self-contained: crypto-research is a standalone skill and loads no sibling skill's script.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
CR_VERSION=0.1.0

usage() { echo "usage: crypto_research_ctl.sh version | help"; }
die_usage() { usage >&2; exit 2; }

[[ $# -ge 1 ]] || die_usage
sub="$1"; shift
case "$sub" in
    version) [[ $# -eq 0 ]] || die_usage; echo "crypto-research $CR_VERSION" ;;
    help) usage ;;
    *) die_usage ;;
esac
