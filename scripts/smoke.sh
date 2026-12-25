#!/usr/bin/env bash
# smoke.sh — the live smoke command, outside the verification chain (docs/SPEC.md "Full Verify" is only
# `make verify`). A temporary research home and whatever fetch command the environment gives (the real network
# unless CRYPTO_RESEARCH_FETCH says otherwise): init, then next through the seven stages to DONE: 报告完成.
# The content a model would write at the thesis, valuation, risk and report stages is canned in this file: it
# exercises the pipeline for one real asset and is not a view of that asset.
# bash scripts/smoke.sh [ticker] [--llama <slug> --basis "<依据>"] [--peers <coingecko id:llama slug,...>]
# (default HYPE, slug hyperliquid, peers uniswap, aave and lido-dao). The research entry is pointed at a path that
# does not exist, so the thesis stage takes its 核验源不可用 degrade and the smoke says so.
# Exit: 0 the seven stages completed | 1 a stage command failed | 2 usage.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" # the skill root
BANNER="冒烟用的固定内容，不是投研结论。"
NOTE="冒烟固定内容（不是来源，不是投资观点）"
ticker="HYPE"
ticker_given=0
slug=""
basis=""
peers="uniswap:uniswap,aave:aave,lido-dao:lido"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --llama) [[ $# -ge 2 ]] || { echo "error: --llama 需要一个值" >&2; exit 2; }; slug="$2"; shift 2 ;;
        --llama=*) slug="${1#--llama=}"; shift ;;
        --basis) [[ $# -ge 2 ]] || { echo "error: --basis 需要一个值" >&2; exit 2; }; basis="$2"; shift 2 ;;
        --basis=*) basis="${1#--basis=}"; shift ;;
        --peers) [[ $# -ge 2 ]] || { echo "error: --peers 需要一个值" >&2; exit 2; }; peers="$2"; shift 2 ;;
        --peers=*) peers="${1#--peers=}"; shift ;;
        -*) echo "error: 未知选项: $1" >&2; exit 2 ;;
        *) if [[ "$ticker_given" -eq 0 ]]; then ticker="$1"; ticker_given=1; shift
           else echo "error: 只能给一个 ticker" >&2; exit 2; fi ;;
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
# every peer is <coingecko id>:<defillama slug>, both parts plain words
case "$peers" in
    ''|,*|*,|*,,*|*[[:space:]]*) echo "error: --peers 要写成 <CoinGecko id>:<协议标识>,…，不带空白: $peers" >&2; exit 2 ;;
    *[!A-Za-z0-9:,._-]*) echo "error: --peers 只能是字母、数字与 : , . _ -: $peers" >&2; exit 2 ;;
esac
peer_list=()
IFS=',' read -r -a peer_list <<< "$peers"
for pair in "${peer_list[@]}"; do
    [[ "$pair" == *:* && -n "${pair%%:*}" && -n "${pair#*:}" && "$pair" != *:*:* ]] \
        || { echo "error: --peers 里每一项都要写成 <CoinGecko id>:<协议标识>: $pair" >&2; exit 2; }
done

tmp="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-smoke.XXXXXX")" || exit 2
# the smoke ends with its banner whether it completed or failed, and the temporary home goes with it
finish() { rm -rf "$tmp"; echo "$BANNER"; }
trap finish EXIT
trap 'exit 130' INT TERM
home="$tmp/home" # a throwaway home: the one the user may have set is never touched
mkdir -p "$home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_RESEARCH="$tmp/no-such-dir/research_ctl.sh" # absent: the thesis stage degrades

ctl() { bash "$here/scripts/crypto_research_ctl.sh" "$@"; }
last_line() { printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | tail -n 1; }
fail() { echo "smoke: $*" >&2; exit 1; }
S_OUT=""
step() { # <entry arguments...>: one entry command; its output is printed and left in S_OUT, a non-zero exit ends the smoke
    local rc
    S_OUT="$(ctl "$@" 2>&1)"; rc=$?
    printf '%s\n' "$S_OUT"
    [[ "$rc" -eq 0 ]] || fail "退出码 $rc：$*"
}

cd "$here" || exit 2
echo "$BANNER"
echo "冒烟资产 $ticker；协议标识 ${slug:-未给}；同业 $peers"
echo "核验：research 入口指到不存在的路径（$CRYPTO_RESEARCH_RESEARCH），冒烟走「核验源不可用」的降级，主张停在未核验"
step init "冒烟：$ticker 的七阶段连通性" --asset "$ticker"
run_id="$(last_line "$S_OUT")"
echo "运行 $run_id（临时家目录 $home）"

# ---------------------------------------------------------------- the canned content of the four stages a model writes

c_inf=""; c_vc=""; supplied=""; ruled=""
has() { case " $supplied " in *" $1 "*) return 0 ;; esac; return 1; }
paprika_id() { # <CoinGecko id> -> the CoinPaprika id of the same coin, empty when the table has none
    # the two id spaces differ (ldo-lido-dao is neither the symbol nor CoinGecko's id), so this table is
    # checked by hand against /v1/tickers/<id>; deriving it from the symbol or the CoinGecko id is a guess
    case "$1" in
        uniswap)  echo uni-uniswap ;;
        aave)     echo aave-new ;;
        lido-dao) echo ldo-lido-dao ;;
    esac
}
peers_registered() { # a peer the data sources do not know is reported and left out: the valuation goes on without it
    local pair out rc cg pap
    for pair in "${peer_list[@]}"; do
        cg="${pair%%:*}"; pap="$(paprika_id "$cg")"
        out="$(ctl peer "$run_id" add --coingecko "$cg" --llama "${pair#*:}" --basis "$NOTE" 2>&1)"; rc=$?
        printf '%s\n' "$out"
        # a day that ran the smoke twice answers 429 on the free CoinGecko tier; the backup source is read only
        # then (peer add --paprika is ignored while /coins/markets answers), and its rows say CoinPaprika in the
        # source column with a derived FDV, which is the mix the valuation's row-level source column exists for
        if [[ "$rc" -ne 0 && -n "$pap" ]]; then
            echo "同业 $cg 在 CoinGecko 上没成（退出码 $rc），改用 CoinPaprika 备用源 $pap 重试"
            out="$(ctl peer "$run_id" add --coingecko "$cg" --llama "${pair#*:}" --basis "$NOTE" --paprika "$pap" 2>&1)"; rc=$?
            printf '%s\n' "$out"
        fi
        [[ "$rc" -eq 0 ]] || echo "同业 $pair 没有登记上（退出码 $rc）：取不到的同业数据记 n.d. 或 源不可用；一个同业都登记不上时估值阶段过不去，冒烟在那里停"
    done
}
claims_registered() {
    step claim "$run_id" add --topic inflation --text "冒烟固定主张：年化排放约为一成" --source "$NOTE"
    c_inf="$(last_line "$S_OUT")"
    step claim "$run_id" add --topic unlocks --text "冒烟固定主张：明年有一笔解锁" --source "$NOTE" --date 2030-01
    step claim "$run_id" add --topic value_capture --text "冒烟固定主张：费用的一部分用于回购" --source "$NOTE"
    c_vc="$(last_line "$S_OUT")"
}
thesis_registered() {
    step thesis "$run_id" add --text "冒烟固定论点：只用来验证流水线连通，不是投资观点" --claims "$c_inf,$c_vc"
    # signpost hard gates require a numeric threshold and a concrete date or recurring schedule (not 下个季度)
    step signpost "$run_id" add --thesis t01 --observe "日费用" --threshold "低于 100 万美元" --at "每月 5 日公布后"
    step catalyst "$run_id" add --date 2030-01-01 --source "$NOTE" --text "冒烟固定催化" --impact low
}
valuation_registered() {
    local b circ supply_12m
    # supply_12m is a token count, the denominator of both methods (references/valuation.md 四个假设).
    # Canned unlocks claim is substantive, so the value must move ≥2% off circ_supply (valuation --done
    # refuses supply≈circ when unlocks are not 检索范围内未发现). +10% is a fixed smoke stand-in for
    # planned unlocks — not a view of the asset. Absent/n.d. circ falls back to the old HYPE fixture.
    circ="$(awk -F'\t' '$1 == "circ_supply" && $2 != "" && $2 != "n.d." { print $2; exit }' "$home/$run_id/facts.tsv" 2>/dev/null || true)"
    if [[ -n "$circ" ]]; then
        supply_12m="$(perl -e 'printf "%.12g", $ARGV[0] * 1.1' -- "$circ")"
    else
        supply_12m="260000000"
    fi
    step assumption "$run_id" add --key supply_12m --value "$supply_12m" --basis "$NOTE"
    step assumption "$run_id" add --key revenue_growth --value 30 --basis "$NOTE" # +30%: far enough from method 1 to need the canned ruling
    step assumption "$run_id" add --key holder_share --value 50 --tier B --basis "$NOTE"
    step assumption "$run_id" add --key discount_rate --value 0.1 --basis "$NOTE"
    step scenario "$run_id" add --name bear --text "冒烟固定情景：收入与倍数都降两成" --revenue 0.8 --multiple 0.8 --facts price
    step scenario "$run_id" add --name base --text "冒烟固定情景：延续现状" --revenue 1 --multiple 1 --facts price
    step scenario "$run_id" add --name bull --text "冒烟固定情景：收入与倍数都升两成" --revenue 1.2 --multiple 1.2 --facts price
    for b in b01 b02 b03; do
        step signpost "$run_id" add --scenario "$b" --observe "日费用" --threshold "低于 100 万美元" --at "每月 5 日公布后"
    done
    step valuation "$run_id" # the gate refuses registrations that were not recalculated
    # fewer than two usable peers in the default window: book the short window the discipline allows
    # (references/valuation.md 短窗纪律) so the run is exercised with a rating, not with 无法评级
    local n
    n="$(awk -F'\t' '$1 == "valuation_peer_flow_n" && $2 ~ /^[0-9]+$/ { print $2; exit }' "$home/$run_id/facts.tsv" 2>/dev/null || true)"
    if [[ -n "$n" && "$n" -lt 2 ]]; then
        step valuation "$run_id" --window 90d
    fi
}
risks_registered() {
    local c
    for c in contracts concentration unlocks liquidity correlation; do
        step risk "$run_id" add --category "$c" --text "冒烟固定发现：只用来验证登记与覆盖" --source "$NOTE" --severity low --thesis t01
    done
    step risk "$run_id" cover --category regulatory --state 源不可用 --checked "冒烟未调用监管核验源"
    step risk "$run_id" cover --category dependency --state 源不可用 --checked "冒烟未调用依赖关系核验源"
}
report_registered() {
    step narrative "$run_id" set --chapter 1 --text "核心逻辑（冒烟固定文字）：{{judgments:t01}}"
    step narrative "$run_id" set --chapter 2 --text "资产与商业模式（冒烟固定文字）：现价 {{facts:price}}。"
    step narrative "$run_id" set --chapter 3 --text "代币经济学（冒烟固定文字）：{{claims:$c_inf}}"
    step narrative "$run_id" set --chapter 4 --text "行情与市场结构（冒烟固定文字）：BTC 现价 {{facts:btc_price}}。"
    step narrative "$run_id" set --chapter 5 --text "估值与目标价（冒烟固定文字）：目标价 {{facts:tp_target}}。"
    step narrative "$run_id" set --chapter 6 --text "情景与路标（冒烟固定文字）：{{judgments:b01}}"
    step narrative "$run_id" set --chapter 7 --text "风险扫描（冒烟固定文字）：beta {{facts:beta_90d}}。"
    # exe set refuses a card when tp_target is n.d. (无法评级); chapter 8 then renders （尚未登记执行卡）.
    local tp
    tp="$(awk -F'\t' '$1 == "tp_target" { print $2; exit }' "$home/$run_id/facts.tsv" 2>/dev/null || true)"
    case "$tp" in
        ''|n.d.) ;;
        *) step execution "$run_id" set --thesis t01 --entry "1-2" --entry-facts price --stop 0.5 --stop-facts price --recheck s01 ;;
    esac
}
supply() { # <subcommand> [its first option]: the canned content a stage needs, registered once, before its command runs
    case "$1" in
        fundamentals) if [[ "${2:-}" == --done ]] && ! has claims; then claims_registered; supplied="$supplied claims"; fi ;;
        thesis)       if [[ "${2:-}" == --done ]] && ! has thesis; then thesis_registered; supplied="$supplied thesis"; fi ;;
        valuation)    if [[ "${2:-}" == --done ]]; then
                          if ! has valuation; then valuation_registered; supplied="$supplied valuation"; fi
                      elif ! has peers; then peers_registered; supplied="$supplied peers"; fi ;;
        risk)         if [[ "${2:-}" == --done ]] && ! has risks; then risks_registered; supplied="$supplied risks"; fi ;;
        report)       if [[ "${2:-}" == --done ]] && ! has report; then report_registered; supplied="$supplied report"; fi ;;
    esac
    return 0
}

run_next_line() { # <NEXT: bash scripts/... ...>: one command next offered (market ∥ fundamentals may yield two)
    local line="$1"
    local -a words args
    read -r -a words <<< "${line#NEXT: }"
    args=("${words[@]:2}") # what follows "bash scripts/crypto_research_ctl.sh" on the NEXT line
    supply "${args[0]:-}" "${args[2]:-}"
    if [[ "${args[0]:-}" == fundamentals && "${args[2]:-}" != --done && -n "$slug" ]]; then
        args+=("--llama" "$slug" "--basis" "$basis")
    fi
    if [[ "${args[0]:-}" == valuation && "${args[2]:-}" == --done && -z "$ruled" ]]; then
        # the gate asks for a ruling when its two methods are more than 20% apart: the first refusal that
        # names one gets the canned ruling and a recalculation, then the gate runs once more
        S_OUT="$(ctl "${args[@]}" 2>&1)"; rc=$?
        printf '%s\n' "$S_OUT"
        if [[ "$rc" -eq 3 && "$S_OUT" == *裁定* ]]; then
            ruled=1
            step ruling "$run_id" add --follow 1 --reason "$NOTE"
            step valuation "$run_id"
            step "${args[@]}"
        elif [[ "$rc" -ne 0 ]]; then
            fail "退出码 $rc：${args[*]}"
        fi
    else
        step "${args[@]}"
    fi
}

# ---------------------------------------------------------------- init is done: follow next to DONE

last=""; steps=0
while [[ "$steps" -lt 60 ]]; do
    steps=$((steps + 1))
    step next "$run_id"
    last="$(last_line "$S_OUT")"
    case "$last" in
        DONE:*) break ;;
        NEXT:*)
            # after scope, next may print two NEXT lines (market ∥ fundamentals); run every one
            while IFS= read -r nline; do
                [[ -n "$nline" ]] || continue
                run_next_line "$nline"
            done <<EOF
$(printf '%s\n' "$S_OUT" | grep '^NEXT:')
EOF
            ;;
        *) fail "next 的末行不是 NEXT: 或 DONE:：$last" ;;
    esac
done
[[ "$last" == DONE:* ]] || fail "60 步内没有走到 DONE"

# ---------------------------------------------------------------- what the run left

ctl facts "$run_id"
n_facts="$(awk -F'\t' 'NF >= 8 { n++ } END { print n + 0 }' "$home/$run_id/facts.tsv" 2>/dev/null)"
n_chapters="$(grep -c '^## ' "$home/$run_id/REPORT.md" 2>/dev/null)"
report_last="$(tail -n 1 "$home/$run_id/REPORT.md" 2>/dev/null)"
echo "事实表 $n_facts 行；报告 $n_chapters 章；末行：$report_last"
