#!/usr/bin/env bash
# smoke.sh — the live smoke command, outside the verification chain (docs/SPEC.md "Full Verify" is only
# `make verify`). A temporary research home, the real network: init -> next until the fundamentals stage
# completes; the thesis stage's verify needs a model driving research, so the smoke stops when next offers
# it, then prints the facts table. bash scripts/smoke.sh [ticker] [--llama <slug>] [--basis "<依据>"]
# (default HYPE; for HYPE the DefiLlama slug defaults to hyperliquid). The fundamentals script step takes
# the slug from these options; no claim is registered, so the gate writes the three 检索范围内未发现 rows.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" # the skill root
ticker="HYPE"
slug=""
basis=""

while [[ $# -gt 0 ]]; do
    case "$1" in
        --llama) [[ $# -ge 2 ]] || { echo "error: --llama 需要一个值" >&2; exit 2; }; slug="$2"; shift 2 ;;
        --llama=*) slug="${1#--llama=}"; shift ;;
        --basis) [[ $# -ge 2 ]] || { echo "error: --basis 需要一个值" >&2; exit 2; }; basis="$2"; shift 2 ;;
        --basis=*) basis="${1#--basis=}"; shift ;;
        -*) echo "error: 未知选项: $1" >&2; exit 2 ;;
        *) case "$ticker" in HYPE) ticker="$1"; shift ;; *) echo "error: 只能给一个 ticker" >&2; exit 2 ;; esac ;;
    esac
done

case "$ticker" in
    *[!A-Za-z0-9]*|'') echo "error: ticker 只能是字母或数字: $ticker" >&2; exit 2 ;;
esac

if [[ "$ticker" == HYPE && -z "$slug" ]]; then
    slug="hyperliquid"
    basis="DefiLlama 协议页 defillama.com/protocol/hyperliquid（TVL 与费用数据页）"
fi
if [[ -n "$slug" && -z "$basis" ]]; then
    echo "error: --llama 与 --basis 必须一起给" >&2; exit 2
fi

tmp="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-smoke.XXXXXX")" || exit 2
trap 'rm -rf "$tmp"' EXIT
export CRYPTO_RESEARCH_HOME="$tmp/home" # a throwaway home: the real one is never touched
mkdir -p "$CRYPTO_RESEARCH_HOME"
unset CRYPTO_RESEARCH_FETCH # the default fetch command, i.e. the real network

cd "$here" || exit 2
out="$(bash scripts/crypto_research_ctl.sh init "冒烟：$ticker 的行情与基本面阶段连通性" --asset "$ticker")" || {
    echo "$out" >&2; exit 1;
}
run_id="$(printf '%s\n' "$out" | tail -n 1)"
echo "运行 $run_id（家目录 $CRYPTO_RESEARCH_HOME）"

step=0
done_reached=0
while [[ "$step" -lt 8 ]]; do
    step=$((step + 1))
    out="$(bash scripts/crypto_research_ctl.sh next "$run_id" 2>&1)" || { echo "$out" >&2; exit 1; }
    echo "$out"
    last="$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1)"
    case "$last" in
        DONE:*) done_reached=1; break ;;
        NEXT:*)
            rest="${last#NEXT: }"
            # the thesis stage's verify needs a model to drive research (angles, sources, claims with
            # quotes, votes cast by independent subagents) — not something a script can smoke-test
            if [[ "$rest" == *" verify "* ]]; then
                echo "论点阶段需要模型驱动 research 核验主张（verify），冒烟不覆盖，到此为止。"
                # the facts table is the point of the smoke: it is printed after this stop as after DONE
                done_reached=1; break
            fi
            # the NEXT line is the command next gives; it may carry options (fundamentals --done), so the
            # whole line is split into words and run as-is instead of a fixed five-word split
            read -r -a words <<< "$rest"
            if [[ "${words[2]:-}" == fundamentals && "${words[4]:-}" != "--done" && -n "$slug" ]]; then
                words+=("--llama" "$slug" "--basis" "$basis")
            fi
            out="$("${words[@]}" 2>&1)" || { echo "$out" >&2; exit 1; }
            echo "$out" ;;
        *) echo "smoke: unexpected last line: $last" >&2; exit 1 ;;
    esac
done
[[ "$done_reached" -eq 1 ]] || { echo "smoke: 8 步内没有走到停点" >&2; exit 1; }

bash scripts/crypto_research_ctl.sh facts "$run_id"
