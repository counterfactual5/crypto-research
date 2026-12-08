#!/usr/bin/env bash
# smoke.sh — the live smoke command, outside the verification chain (docs/SPEC.md "Full Verify" is only
# `make verify`). A temporary research home, the real network, init -> next until the market stage completes,
# then the facts table. bash scripts/smoke.sh [ticker] (default HYPE).
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" # the skill root
ticker="${1:-HYPE}"

case "$ticker" in
    *[!A-Za-z0-9]*|'') echo "error: ticker 只能是字母或数字: $ticker" >&2; exit 2 ;;
esac

tmp="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-smoke.XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT
export CRYPTO_RESEARCH_HOME="$tmp/home" # a throwaway home: the real one is never touched
mkdir -p "$CRYPTO_RESEARCH_HOME"
unset CRYPTO_RESEARCH_FETCH # the default fetch command, i.e. the real network

cd "$here" || exit 2
out="$(bash scripts/crypto_research_ctl.sh init "冒烟：$ticker 的行情阶段连通性" --asset "$ticker")" || {
    echo "$out" >&2; exit 1;
}
run_id="$(printf '%s\n' "$out" | tail -n 1)"
echo "运行 $run_id（家目录 $CRYPTO_RESEARCH_HOME）"

step=0
done_reached=0
while [[ "$step" -lt 6 ]]; do
    step=$((step + 1))
    out="$(bash scripts/crypto_research_ctl.sh next "$run_id" 2>&1)" || { echo "$out" >&2; exit 1; }
    echo "$out"
    last="$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1)"
    case "$last" in
        DONE:*) done_reached=1; break ;;
        NEXT:*)
            # the NEXT line is always five words: bash <entry> <subcommand> <run id>
            read -r _ w2 w3 w4 w5 <<< "$last"
            out="$("$w2" "$w3" "$w4" "$w5" 2>&1)" || { echo "$out" >&2; exit 1; }
            echo "$out" ;;
        *) echo "smoke: unexpected last line: $last" >&2; exit 1 ;;
    esac
done
[[ "$done_reached" -eq 1 ]] || { echo "smoke: 6 步内没有走到 DONE" >&2; exit 1; }

bash scripts/crypto_research_ctl.sh facts "$run_id"
