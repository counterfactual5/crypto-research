#!/usr/bin/env bash
# crypto_research_ctl.sh — the one entry of the crypto-research skill: parses arguments, takes the lock,
# has the seal verified, hands over. `next` is the router over the ordered list of implemented stages.
# Exit codes: 0 ok | 1 refused | 2 usage | 3 gate not met | 12 LEDGER TAMPER
# Self-contained: crypto-research is a standalone skill and loads no sibling skill's script.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
here="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)" # the skill root
CR_VERSION=0.1.0
LEDGER_PL="$here/scripts/ledger/ledger.pl"
LEDGER_INC="$here/scripts/ledger"

usage() {
    cat <<EOF
usage: crypto_research_ctl.sh init "<问题>" --asset <ticker>
       crypto_research_ctl.sh next <运行编号>
       crypto_research_ctl.sh wave <运行编号>
       crypto_research_ctl.sh scope <运行编号> [--id <coingecko id>]
       crypto_research_ctl.sh market <运行编号>
       crypto_research_ctl.sh fundamentals <运行编号> [--llama <协议标识> --basis "<依据>"] | --done
       crypto_research_ctl.sh claim <运行编号> add --topic <inflation|unlocks|value_capture|buyback_execution|event_approval|event_execution|event_impact> --text "<主张>" --source "<URL 或文档名>" [--date <YYYY-MM 或 YYYY-MM-DD>] [--note "<备注>"]
       crypto_research_ctl.sh claim <运行编号> list
       crypto_research_ctl.sh verify <运行编号>
       crypto_research_ctl.sh thesis <运行编号> add --text "<论点>" --claims <c 编号,…> [--facts <事实 key,…>]
       crypto_research_ctl.sh thesis <运行编号> drop --thesis <t 编号> --reason "<原因>"
       crypto_research_ctl.sh thesis <运行编号> list | --done
       crypto_research_ctl.sh signpost <运行编号> add (--thesis <t 编号> | --scenario <b 编号>) --observe "<观测量>" --threshold "<阈值>" --at "<时点>"
       crypto_research_ctl.sh catalyst <运行编号> add --date <YYYY-MM-DD> --source "<URL 或文档名>" --text "<事件>" --impact <high|medium|low>
       crypto_research_ctl.sh peer <运行编号> add --coingecko <id> --llama <协议标识> --basis "<依据>" [--paprika <CoinPaprika id>]   (the three options repeat, in that order, for several peers)
       crypto_research_ctl.sh peer <运行编号> exclude --peer <编号或id> --reason "<口径不可比原因>" --reason-code <yield_interest|gross_vs_burn|subsidy|double_count|other> (--facts <事实 key,…> | --claims <c 编号,…>) | include --peer <编号或id> [--reason "<原因>"]
       crypto_research_ctl.sh assumption <运行编号> add --key <supply_12m|revenue_growth|holder_share|discount_rate> --value <数> --basis "<依据>" [--evidence <事实 key 或 c 编号>] [--tier <A|B|C|D>，holder_share 必填]
       crypto_research_ctl.sh scenario <运行编号> add --name <bear|base|bull> --text "<经营假设>" --revenue <比例> --multiple <比例> (--facts <事实 key,…> | --claims <c 编号,…>)
       crypto_research_ctl.sh ruling <运行编号> add --follow <1|2> --reason "<另一法为什么折价>"
       crypto_research_ctl.sh valuation <运行编号> [--window <30d|90d|365d>] | --done
       crypto_research_ctl.sh risk <运行编号> add --category <contracts|regulatory|concentration|unlocks|liquidity|dependency|correlation> --text "<发现>" --source "<URL 或文档名>" --severity <high|medium|low> --thesis <t 编号,…> [--facts <事实 key,…>] [--claims <c 编号,…>]
       crypto_research_ctl.sh risk <运行编号> cover --category <类别> --state <检索范围内未发现|源不可用> --checked "<实际查过的来源>"
       crypto_research_ctl.sh risk <运行编号> | --done
       crypto_research_ctl.sh sources <运行编号>
       crypto_research_ctl.sh narrative <运行编号> set --chapter <1-7> --text "<文字>"
       crypto_research_ctl.sh narrative <运行编号>
       crypto_research_ctl.sh execution <运行编号> set --thesis <t 编号> --entry "<价格区间>" --entry-facts <事实 key,…> --stop <止损价> --stop-facts <事实 key 或 s 编号,…> --recheck <e 编号或 s 编号>
       crypto_research_ctl.sh report <运行编号> [--check | --done]
       crypto_research_ctl.sh brief <运行编号>
       crypto_research_ctl.sh facts <运行编号>
       crypto_research_ctl.sh version | help
EOF
}
die_usage() { usage >&2; exit 2; }
# <token after run id> <next token>: valuation register verbs are top-level commands; nested calls fail
# either in the arity precheck or in the valuation branch, so both share this one hint before usage
valuation_usage() {
    case "${1:-}" in
        peer|assumption|scenario|ruling)
            printf '用法提示：crypto_research_ctl.sh %s <运行编号> %s ...（%s 是顶层命令，不要嵌在 valuation 后面）\n' "$1" "${2:-add}" "$1" >&2 ;;
    esac
    die_usage
}
refused() { echo "REFUSED: $1" >&2; exit 1; }

[[ -f "$LEDGER_PL" ]] || { echo "error: $LEDGER_PL not found next to the entry" >&2; exit 2; }

# The research home, the fetch command and the research entry are read here and nowhere else (AGENTS.md
# "Read configuration in one place only"). CRYPTO_RESEARCH_FETCH is one command split on whitespace with
# <url> <outfile> appended; CRYPTO_RESEARCH_RESEARCH is one command split on whitespace with the research
# subcommand and its arguments appended.
home="${CRYPTO_RESEARCH_HOME:-$here/workspace}"
fetch_cmd="${CRYPTO_RESEARCH_FETCH:-$here/scripts/fetch/curl_fetch.sh}"
export CR_FETCH_CMD="$fetch_cmd"
research_cmd="${CRYPTO_RESEARCH_RESEARCH:-$HOME/.agents/skills/research/scripts/research_ctl.sh}"
export CR_RESEARCH_CMD="$research_cmd"

# One lock for the whole life of a command: perl flocks fd 9 (a dup of the bash descriptor, so the open file
# description stays alive for this process and the lock is dropped however the process ends). A second
# command on the same file waits at most 120 s and never interleaves.
lock_take() { # <lock file>
    mkdir -p "${1%/*}" && exec 9>>"$1" || exit 2
    perl -e 'use Fcntl qw(:flock); open(my $f, ">>&=", 9) or exit 2; $SIG{ALRM} = sub { exit 1 }; alarm 120; flock($f, LOCK_EX) or exit 1' || {
        exec 9>&-
        echo "BUSY: another crypto_research_ctl.sh holds the lock of $1; nothing was read or written — run the same command again" >&2
        exit 1
    }
    return 0
}

# Before any read or write of a run: the seal decides whether the ledger may be touched at all.
seal_check() { # <run dir>
    local s rc
    s="$(perl -I"$LEDGER_INC" "$LEDGER_PL" seal "$1" 2>/dev/null)"; rc=$?
    case "$s" in
        ok) return 0 ;;
        none) refused "运行 $run_id 的账本还没有封条（init 未完成），拒绝读写" ;;
        tamper)
            echo "LEDGER TAMPER: 运行 $run_id 的账本被改动过；只有脚本写账本，运行里的任何内容都不可信。不要修复，另起一个新运行。" >&2
            exit 12 ;;
        *)
            echo "LEDGER TAMPER: 运行 $run_id 的账本读不出来；运行里的任何内容都不可信。" >&2
            exit 12 ;;
    esac
}

# Sets RUN_DIR; a malformed id is a usage error, a missing run is refused (exits the shell: no subshell).
run_dir_of() { # <run id>
    case "$1" in
        r[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]) ;;
        *) die_usage ;;
    esac
    RUN_DIR="$home/$1"
    [[ -d "$RUN_DIR" ]] || refused "运行目录不存在: $RUN_DIR"
    return 0
}

# ledger.pl arguments -> stdout; when the ledger itself refuses, REFUSED with its reason. Callers that take
# the output in a command substitution must append || exit "$?" so the subshell's exit code is not swallowed.
ledger_out() {
    local out rc
    out="$(perl -I"$LEDGER_INC" "$LEDGER_PL" "$@" 2>&1)"; rc=$?
    if [[ "$rc" -ne 0 ]]; then
        out="$(printf '%s\n' "$out" | sed 's/ at .*line [0-9]*.*$//')"
        refused "$out"
    fi
    printf '%s\n' "$out"
}

[[ $# -ge 1 ]] || die_usage
sub="$1"; shift

case "$sub" in
    version)
        [[ $# -eq 0 ]] || die_usage
        echo "crypto-research $CR_VERSION" ;;
    help) usage ;;
    init)
        q="" ticker="" have_q=0
        while [[ $# -gt 0 ]]; do
            case "$1" in
                --asset) [[ $# -ge 2 ]] || die_usage; ticker="$2"; shift 2 ;;
                --asset=*) ticker="${1#--asset=}"; shift ;;
                -*) die_usage ;;
                *) [[ "$have_q" -eq 0 ]] || die_usage; q="$1"; have_q=1; shift ;;
            esac
        done
        [[ "$have_q" -eq 1 && -n "$q" && -n "$ticker" ]] || die_usage
        case "$ticker" in
            *[!A-Za-z0-9]*|'') echo "error: ticker 只能是 1-20 个字母或数字: $ticker" >&2; exit 2 ;;
        esac
        [[ "${#ticker}" -le 20 ]] || { echo "error: ticker 只能是 1-20 个字母或数字: $ticker" >&2; exit 2; }
        lock_take "$home/.lock" # the home lock guards the run id allocation
        ledger_out init "$home" "$q" "$ticker" ;;
    next|wave|scope|market|facts|fundamentals|claim|verify|thesis|signpost|catalyst|peer|assumption|scenario|ruling|valuation|risk|narrative|execution|report|brief|sources)
        case "$sub" in
            next|wave|market|facts|verify|brief) [[ $# -eq 1 ]] || die_usage ;;
            scope) [[ $# -ge 1 && $# -le 3 ]] || die_usage ;;
            fundamentals) [[ $# -ge 1 ]] || die_usage ;;
            valuation) [[ $# -ge 1 && $# -le 3 ]] || valuation_usage "${2:-}" "${3:-}" ;;
            report) [[ $# -ge 1 && $# -le 2 ]] || die_usage ;;
            risk|narrative) [[ $# -ge 1 ]] || die_usage ;;
            sources) [[ $# -eq 1 ]] || die_usage ;;
            claim|thesis|signpost|catalyst|peer|assumption|scenario|ruling|execution) [[ $# -ge 2 ]] || die_usage ;;
        esac
        run_id="$1"; shift
        run_dir_of "$run_id"
        lock_take "$RUN_DIR/.lock"
        seal_check "$RUN_DIR"
        case "$sub" in
            next)
                # the router: scope first; after scope, market ∥ fundamentals until both are done;
                # thesis and later stages stay serial (pipeline.md §3). fundamentals is two steps
                # (script, then --done); --done waits until market is done so non_circulating can derive.
                st="$(ledger_out state "$RUN_DIR")" || exit "$?"
                sst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "scope" { print $2; exit }')"
                if [[ "$sst" == todo ]]; then
                    echo "阶段：范围（确认资产身份）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh scope $run_id"
                    exit 0
                fi
                mst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "market" { print $2; exit }')"
                fst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "fundamentals" { print $2; exit }')"
                if [[ "$mst" != "done" || "$fst" != "done" ]]; then
                    market_todo=0; fund_script=0; fund_done_gate=0
                    [[ "$mst" != "done" ]] && market_todo=1
                    if [[ "$fst" != "done" ]]; then
                        if [[ "$fst" == todo || -z "$fst" ]]; then fund_script=1
                        elif [[ "$mst" == "done" ]]; then fund_done_gate=1
                        fi
                        # script done but market still open: only offer market; --done needs supply rows
                    fi
                    if [[ "$market_todo" -eq 1 && "$fund_script" -eq 1 ]]; then
                        echo "阶段：行情 ∥ 基本面 ∥ 同业短名单（可并行）"
                        echo "NOTE: 本波可并行包见 wave $run_id（READY / PACKET）"
                        echo "NOTE: market 与 fundamentals 可并行；两边都完成后才进论点"
                        echo "NOTE: 同业短名单可与上两项并行：只选题（CoinGecko id + llama slug + 可比依据），不对竞品跑完整投研；peer add 取数仍在论点完成后"
                        echo "NOTE: fundamentals 若尚无 llama_slug，须加 --llama <协议标识> --basis \"<依据>\""
                        echo "NEXT: bash scripts/crypto_research_ctl.sh wave $run_id"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh market $run_id"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh fundamentals $run_id"
                        exit 0
                    fi
                    if [[ "$market_todo" -eq 1 ]]; then
                        echo "阶段：行情（现价、市值、供应量、日线与 BTC 基准）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh market $run_id"
                        exit 0
                    fi
                    if [[ "$fund_script" -eq 1 ]]; then
                        echo "阶段：基本面（供应量差额、TVL、费用与收入）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh fundamentals $run_id"
                        exit 0
                    fi
                    if [[ "$fund_done_gate" -eq 1 ]]; then
                        echo "阶段：基本面（主张与完成闸门）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh fundamentals $run_id --done"
                        exit 0
                    fi
                fi
                # the thesis stage: verify first (and again while the verdict is still incomplete),
                # then the register commands and the gate; the verdict lives in state.tsv as thesis_verify
                tv="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "thesis_verify" { print $2; exit }')"
                if [[ -z "$tv" || "$tv" == 无已确认主张* || "$tv" == 核验未完成* ]]; then
                    echo "阶段：论点（经 research 核验主张）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh verify $run_id"
                    exit 0
                fi
                tst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "thesis" { print $2; exit }')"
                if [[ "$tst" != "done" ]]; then
                    echo "阶段：论点（论点、路标与催化日历，然后完成闸门）"
                    cs="$(awk -F'\t' '$1 == "circ_supply" { print $2; exit }' "$RUN_DIR/facts.tsv" 2>/dev/null || true)"
                    if [[ "$cs" == "n.d." ]]; then
                        echo "提示：circ_supply 仍为 n.d.（供应比值闸会被跳过）；论点完成前可重跑 market $run_id 补数（thesis --done 后行情锁定）"
                    fi
                    echo "NEXT: bash scripts/crypto_research_ctl.sh thesis $run_id --done"
                    exit 0
                fi
                # the valuation stage: the script part first, then the register commands and the gate;
                # whether the script part has run lives in state.tsv as valuation_calc
                vst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "valuation" { print $2; exit }')"
                if [[ "$vst" != "done" ]]; then
                    vc="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "valuation_calc" { print $2; exit }')"
                    if [[ "$vc" != "ok" ]]; then
                        echo "阶段：估值（同业集、倍数、两法、三情景、评级）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh valuation $run_id"
                    else
                        echo "阶段：估值（同业集、倍数、两法、三情景、评级）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh valuation $run_id --done"
                    fi
                    exit 0
                fi
                # the risk stage: the findings and coverage rows of seven categories, then the gate
                rst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "risk" { print $2; exit }')"
                if [[ "$rst" != "done" ]]; then
                    echo "阶段：风险（七类逐类的发现与三态覆盖）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh risk $run_id --done"
                    exit 0
                fi
                # the report stage: the chapters' narrative, the execution card, then the gate that
                # renders and checks in one command
                rep="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "report" { print $2; exit }')"
                if [[ "$rep" != "done" ]]; then
                    echo "阶段：报告（十章报告与执行卡）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh report $run_id --done"
                    exit 0
                fi
                # every implemented stage is done: the pipeline is complete
                echo "DONE: 报告完成，七个阶段都已过闸" ;;
            wave)
                # read-only orchestration hint: READY packets for parallel subagent dispatch
                exec bash "$here/scripts/wave/wave.sh" "$RUN_DIR" ;;
            scope)
                opt_id=""
                if [[ $# -eq 2 && "$1" == "--id" ]]; then opt_id="$2"
                elif [[ $# -eq 1 && "$1" == --id=* ]]; then opt_id="${1#--id=}"
                elif [[ $# -ne 0 ]]; then die_usage
                fi
                if [[ -n "$opt_id" && "$opt_id" == *[!A-Za-z0-9_-]* ]]; then
                    echo "error: --id 只能是字母、数字、- 或 _: $opt_id" >&2
                    exit 2
                fi
                args=("$RUN_DIR")
                [[ -n "$opt_id" ]] && args+=(--id "$opt_id")
                exec bash "$here/scripts/scope/scope.sh" "${args[@]}" ;;
            market) exec bash "$here/scripts/market/market.sh" "$RUN_DIR" ;;
            facts) ledger_out facts "$RUN_DIR" ;;
            fundamentals)
                opt_llama="" opt_basis="" opt_done=0
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --llama) [[ $# -ge 2 ]] || die_usage; opt_llama="$2"; shift 2 ;;
                        --llama=*) opt_llama="${1#--llama=}"; shift ;;
                        --basis) [[ $# -ge 2 ]] || die_usage; opt_basis="$2"; shift 2 ;;
                        --basis=*) opt_basis="${1#--basis=}"; shift ;;
                        --done) opt_done=1; shift ;;
                        *) die_usage ;;
                    esac
                done
                if [[ "$opt_done" -eq 1 ]]; then
                    [[ -z "$opt_llama" && -z "$opt_basis" ]] || die_usage
                    exec bash "$here/scripts/fundamentals/fundamentals.sh" "$RUN_DIR" --done
                fi
                if [[ -n "$opt_llama" || -n "$opt_basis" ]]; then
                    [[ -n "$opt_llama" && -n "$opt_basis" ]] || die_usage
                    case "$opt_llama" in
                        *[!A-Za-z0-9_-]*|'') echo "error: --llama 只能是字母、数字、- 或 _: $opt_llama" >&2; exit 2 ;;
                    esac
                    case "$opt_basis" in
                        *$'\t'*|*$'\n'*|'') echo "error: --basis 不能为空，也不能含制表符或换行" >&2; exit 2 ;;
                    esac
                    exec bash "$here/scripts/fundamentals/fundamentals.sh" "$RUN_DIR" --llama "$opt_llama" --basis "$opt_basis"
                fi
                exec bash "$here/scripts/fundamentals/fundamentals.sh" "$RUN_DIR" ;;
            claim)
                action="${1:-}"; shift
                case "$action" in
                    add) ;;
                    list) [[ $# -eq 0 ]] || die_usage
                          exec bash "$here/scripts/claims/claims.sh" "$RUN_DIR" list ;;
                    *) die_usage ;;
                esac
                topic="" text="" source="" cdate="" note=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --topic) [[ $# -ge 2 ]] || die_usage; topic="$2"; shift 2 ;;
                        --topic=*) topic="${1#--topic=}"; shift ;;
                        --text) [[ $# -ge 2 ]] || die_usage; text="$2"; shift 2 ;;
                        --text=*) text="${1#--text=}"; shift ;;
                        --source) [[ $# -ge 2 ]] || die_usage; source="$2"; shift 2 ;;
                        --source=*) source="${1#--source=}"; shift ;;
                        --date) [[ $# -ge 2 ]] || die_usage; cdate="$2"; shift 2 ;;
                        --date=*) cdate="${1#--date=}"; shift ;;
                        --note) [[ $# -ge 2 ]] || die_usage; note="$2"; shift 2 ;;
                        --note=*) note="${1#--note=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                case "$topic" in
                    inflation|unlocks|value_capture|buyback_execution|event_approval|event_execution|event_impact) ;;
                    *) echo "error: --topic 不在支持清单（见 help）： $topic" >&2; exit 2 ;;
                esac
                case "$text" in ''|*$'\t'*|*$'\n'*) refused "主张文本为空或带制表符/换行，拒绝登记" ;; esac
                case "$source" in ''|*$'\t'*|*$'\n'*) refused "主张缺来源或来源带制表符/换行，拒绝登记" ;; esac
                case "$note" in *$'\t'*|*$'\n'*) refused "备注带制表符或换行，拒绝登记" ;; esac
                # 检索范围内未发现 = no schedule found; do not invent a month
                if [[ "$topic" == unlocks && -z "$cdate" && "$text" != "检索范围内未发现" ]]; then
                    refused "解锁主张缺月份：加 --date <YYYY-MM 或 YYYY-MM-DD>"
                fi
                if [[ -n "$cdate" ]]; then
                    case "$cdate" in
                        [0-9][0-9][0-9][0-9]-[0-9][0-9]|[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
                        *) echo "error: --date 只能是 YYYY-MM 或 YYYY-MM-DD: $cdate" >&2; exit 2 ;;
                    esac
                fi
                exec bash "$here/scripts/claims/claims.sh" "$RUN_DIR" add --topic "$topic" --text "$text" --source "$source" --date "$cdate" --note "$note" ;;
            verify)
                exec bash "$here/scripts/thesis/verify.sh" "$RUN_DIR" ;;
            thesis)
                action="${1:-}"; shift
                case "$action" in
                    list) [[ $# -eq 0 ]] || die_usage
                          exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" list ;;
                    --done) [[ $# -eq 0 ]] || die_usage
                          exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" gate ;;
                    add|drop) ;;
                    *) die_usage ;;
                esac
                if [[ "$action" == add ]]; then
                    text="" claims="" facts=""
                    while [[ $# -gt 0 ]]; do
                        case "$1" in
                            --text) [[ $# -ge 2 ]] || die_usage; text="$2"; shift 2 ;;
                            --text=*) text="${1#--text=}"; shift ;;
                            --claims) [[ $# -ge 2 ]] || die_usage; claims="$2"; shift 2 ;;
                            --claims=*) claims="${1#--claims=}"; shift ;;
                            --facts) [[ $# -ge 2 ]] || die_usage; facts="$2"; shift 2 ;;
                            --facts=*) facts="${1#--facts=}"; shift ;;
                            *) die_usage ;;
                        esac
                    done
                    [[ -n "$claims" || -n "$facts" ]] || die_usage
                    case "$text" in ''|*$'\t'*|*$'\n'*) refused "论点文本为空或带制表符/换行，拒绝登记" ;; esac
                    case "$claims$facts" in *$'\t'*|*$'\n'*) refused "引用清单带制表符或换行，拒绝登记" ;; esac
                    exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" add --text "$text" --claims "$claims" --facts "$facts"
                fi
                thesis="" reason=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --thesis) [[ $# -ge 2 ]] || die_usage; thesis="$2"; shift 2 ;;
                        --thesis=*) thesis="${1#--thesis=}"; shift ;;
                        --reason) [[ $# -ge 2 ]] || die_usage; reason="$2"; shift 2 ;;
                        --reason=*) reason="${1#--reason=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                [[ -n "$thesis" ]] || die_usage
                case "$reason" in ''|*$'\t'*|*$'\n'*) refused "撤回缺原因，或原因带制表符/换行，拒绝撤回" ;; esac
                exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" drop --thesis "$thesis" --reason "$reason" ;;
            signpost)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                thesis="" scenario="" observe="" threshold="" at=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --thesis) [[ $# -ge 2 ]] || die_usage; thesis="$2"; shift 2 ;;
                        --thesis=*) thesis="${1#--thesis=}"; shift ;;
                        --scenario) [[ $# -ge 2 ]] || die_usage; scenario="$2"; shift 2 ;;
                        --scenario=*) scenario="${1#--scenario=}"; shift ;;
                        --observe) [[ $# -ge 2 ]] || die_usage; observe="$2"; shift 2 ;;
                        --observe=*) observe="${1#--observe=}"; shift ;;
                        --threshold) [[ $# -ge 2 ]] || die_usage; threshold="$2"; shift 2 ;;
                        --threshold=*) threshold="${1#--threshold=}"; shift ;;
                        --at) [[ $# -ge 2 ]] || die_usage; at="$2"; shift 2 ;;
                        --at=*) at="${1#--at=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                # --thesis and --scenario: given and only one given is the only accepted shape
                [[ -n "$thesis" || -n "$scenario" ]] || die_usage
                [[ -z "$thesis" || -z "$scenario" ]] || die_usage
                case "$scenario" in
                    ''|b[0-9][0-9]) ;;
                    *) echo "error: --scenario 只能是 b 加两位数字: $scenario" >&2; exit 2 ;;
                esac
                for cell in "$observe" "$threshold" "$at"; do
                    case "$cell" in ''|*$'\t'*|*$'\n'*) refused "路标的观测量、阈值、时点缺一不可，且不能带制表符/换行，拒绝登记" ;; esac
                done
                if [[ -n "$thesis" ]]; then
                    exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" signpost --thesis "$thesis" --observe "$observe" --threshold "$threshold" --at "$at"
                fi
                exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" signpost --scenario "$scenario" --observe "$observe" --threshold "$threshold" --at "$at" ;;
            catalyst)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                cdate="" source="" text="" impact="" progress="unknown" evidence="" observe=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --date) [[ $# -ge 2 ]] || die_usage; cdate="$2"; shift 2 ;;
                        --date=*) cdate="${1#--date=}"; shift ;;
                        --source) [[ $# -ge 2 ]] || die_usage; source="$2"; shift 2 ;;
                        --source=*) source="${1#--source=}"; shift ;;
                        --text) [[ $# -ge 2 ]] || die_usage; text="$2"; shift 2 ;;
                        --text=*) text="${1#--text=}"; shift ;;
                        --impact) [[ $# -ge 2 ]] || die_usage; impact="$2"; shift 2 ;;
                        --impact=*) impact="${1#--impact=}"; shift ;;
                        --progress|--evidence|--observe)
                            [[ $# -ge 2 ]] || die_usage
                            case "$1" in --progress) progress="$2" ;; --evidence) evidence="$2" ;; --observe) observe="$2" ;; esac
                            shift 2 ;;
                        *) die_usage ;;
                    esac
                done
                # a missing date/source/text is a refusal; a malformed date or an impact outside the
                # three grades is a usage error (docs/design/pipeline.md §3)
                case "$cdate" in ''|*$'\t'*|*$'\n'*) refused "催化缺日期或日期带制表符/换行，拒绝登记" ;; esac
                case "$impact" in
                    high|medium|low) ;;
                    *) echo "error: --impact 只能是 high、medium 或 low: $impact" >&2; exit 2 ;;
                esac
                case "$cdate" in
                    [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]) ;;
                    *) echo "error: --date 只能是 YYYY-MM-DD: $cdate" >&2; exit 2 ;;
                esac
                case "$source" in ''|*$'\t'*|*$'\n'*) refused "催化缺来源或来源带制表符/换行，拒绝登记" ;; esac
                case "$text" in ''|*$'\t'*|*$'\n'*) refused "催化缺事件文本或文本带制表符/换行，拒绝登记" ;; esac
                exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" catalyst --date "$cdate" --source "$source" --text "$text" --impact "$impact" --progress "$progress" --evidence "$evidence" --observe "$observe" ;;
            peer)
                action="${1:-}"; shift
                if [[ "$action" == exclude || "$action" == include ]]; then
                    p_args=() rsn="" have_rsn=0 rc="" have_rc=0 efacts="" have_efacts=0 eclaims="" have_eclaims=0
                    while [[ $# -gt 0 ]]; do
                        case "$1" in
                            --peer) [[ $# -ge 2 ]] || die_usage; p_args+=(--peer "$2"); shift 2 ;;
                            --peer=*) p_args+=(--peer "${1#--peer=}"); shift ;;
                            --reason) [[ $# -ge 2 ]] || die_usage; rsn="$2"; have_rsn=1; shift 2 ;;
                            --reason=*) rsn="${1#--reason=}"; have_rsn=1; shift ;;
                            --reason-code) [[ $# -ge 2 ]] || die_usage; [[ "$have_rc" -eq 0 ]] || die_usage; rc="$2"; have_rc=1; shift 2 ;;
                            --reason-code=*) [[ "$have_rc" -eq 0 ]] || die_usage; rc="${1#--reason-code=}"; have_rc=1; shift ;;
                            --facts) [[ $# -ge 2 ]] || die_usage; [[ "$have_efacts" -eq 0 ]] || die_usage; efacts="$2"; have_efacts=1; shift 2 ;;
                            --facts=*) [[ "$have_efacts" -eq 0 ]] || die_usage; efacts="${1#--facts=}"; have_efacts=1; shift ;;
                            --claims) [[ $# -ge 2 ]] || die_usage; [[ "$have_eclaims" -eq 0 ]] || die_usage; eclaims="$2"; have_eclaims=1; shift 2 ;;
                            --claims=*) [[ "$have_eclaims" -eq 0 ]] || die_usage; eclaims="${1#--claims=}"; have_eclaims=1; shift ;;
                            *) die_usage ;;
                        esac
                    done
                    [[ ${#p_args[@]} -gt 0 ]] || die_usage
                    if [[ "$action" == include ]]; then
                        if [[ "$have_rc" -eq 1 || "$have_efacts" -eq 1 || "$have_eclaims" -eq 1 ]]; then
                            echo "error: --reason-code/--facts/--claims 只用于 peer exclude，include 不收" >&2; exit 2
                        fi
                        if [[ "$have_rsn" -eq 1 ]]; then
                            exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer include "${p_args[@]}" --reason "$rsn"
                        fi
                        exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer include "${p_args[@]}"
                    fi
                    if [[ "$have_rc" -eq 0 || -z "$rc" ]]; then
                        echo "error: peer exclude 须指定 --reason-code <yield_interest|gross_vs_burn|subsidy|double_count|other>" >&2; exit 2
                    fi
                    case "$rc" in
                        yield_interest|gross_vs_burn|subsidy|double_count|other) ;;
                        *) echo "error: 未知 --reason-code $rc（只限 yield_interest|gross_vs_burn|subsidy|double_count|other）" >&2; exit 2 ;;
                    esac
                    if [[ "$have_efacts" -eq 0 && "$have_eclaims" -eq 0 ]]; then
                        echo "error: peer exclude 须挂证据：--facts <事实 key,...> 或 --claims <c 编号,...> 至少给一个" >&2; exit 2
                    fi
                    [[ "$have_rsn" -eq 1 ]] || { echo "error: peer exclude 须写明 --reason 口径不可比原因" >&2; exit 2; }
                    x_args=(--reason "$rsn" --reason-code "$rc")
                    [[ "$have_efacts" -eq 1 ]] && x_args+=(--facts "$efacts")
                    [[ "$have_eclaims" -eq 1 ]] && x_args+=(--claims "$eclaims")
                    # p_args is non-empty, so the combined array expansion is safe under bash 3.2 set -u
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer exclude "${p_args[@]}" "${x_args[@]}"
                fi
                [[ "$action" == add ]] || die_usage
                # several peers in one command: --coingecko <id> --llama <协议标识> --basis "<依据>" repeated in
                # that order, and one /coins/markets request carries every id. Pairing by position would
                # register one coin's id with another coin's slug, so the order is enforced and an option out
                # of place is a usage error. A single group keeps the order-free parsing below, unchanged.
                n_cg=0
                for p_a in "$@"; do case "$p_a" in --coingecko|--coingecko=*) n_cg=$((n_cg + 1)) ;; esac; done
                if [[ "$n_cg" -gt 1 ]]; then
                    p_args=(); n_groups=0; p_have_paprika=0
                    while [[ $# -gt 0 ]]; do
                        p_cg="" p_slug="" p_basis="" p_paprika=""
                        for p_name in --coingecko --llama --basis; do
                            [[ $# -ge 1 ]] || die_usage
                            case "$1" in
                                "$p_name") [[ $# -ge 2 ]] || die_usage; p_val="$2"; shift 2 ;;
                                "$p_name"=*) p_val="${1#$p_name=}"; shift ;;
                                *) die_usage ;;
                            esac
                            case "$p_name" in
                                --coingecko) p_cg="$p_val" ;;
                                --llama) p_slug="$p_val" ;;
                                --basis) p_basis="$p_val" ;;
                            esac
                        done
                        case "$p_cg" in *[!A-Za-z0-9_-]*) echo "error: --coingecko 只能是字母、数字、- 或 _: $p_cg" >&2; exit 2 ;; esac
                        case "$p_slug" in *[!A-Za-z0-9_-]*) echo "error: --llama 只能是字母、数字、- 或 _: $p_slug" >&2; exit 2 ;; esac
                        case "$p_basis" in ''|*$'\t'*|*$'\n'*) refused "依据为空或带制表符/换行，拒绝登记" ;; esac
                        p_args+=(--coingecko "$p_cg" --llama "$p_slug" --basis "$p_basis")
                        n_groups=$((n_groups + 1))
                        if [[ $# -gt 0 ]]; then
                            case "$1" in
                                --paprika) [[ $# -ge 2 ]] || die_usage; p_paprika="$2"; shift 2 ;;
                                --paprika=*) p_paprika="${1#--paprika=}"; shift ;;
                                *) p_paprika="" ;;
                            esac
                            if [[ -n "$p_paprika" ]]; then
                                case "$p_paprika" in *[!A-Za-z0-9_-]*) echo "error: --paprika 只能是字母、数字、- 或 _: $p_paprika" >&2; exit 2 ;; esac
                                p_have_paprika=1
                                p_args+=(--paprika "$p_paprika")
                            fi
                        fi
                    done
                    [[ "$n_groups" -ge 1 ]] || die_usage
                    if [[ "$p_have_paprika" -eq 1 ]]; then
                        echo "error: --paprika 只在一次登记一个同业时给：一次给多组时整批走 CoinGecko 的一个请求" >&2; exit 2
                    fi
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer add "${p_args[@]}"
                fi
                cg="" slug="" basis="" paprika="" have_cg=0 have_slug=0 have_basis=0 have_paprika=0
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --coingecko) [[ $# -ge 2 ]] || die_usage; cg="$2"; have_cg=1; shift 2 ;;
                        --coingecko=*) cg="${1#--coingecko=}"; have_cg=1; shift ;;
                        --llama) [[ $# -ge 2 ]] || die_usage; slug="$2"; have_slug=1; shift 2 ;;
                        --llama=*) slug="${1#--llama=}"; have_slug=1; shift ;;
                        --basis) [[ $# -ge 2 ]] || die_usage; basis="$2"; have_basis=1; shift 2 ;;
                        --basis=*) basis="${1#--basis=}"; have_basis=1; shift ;;
                        --paprika) [[ $# -ge 2 ]] || die_usage; paprika="$2"; have_paprika=1; shift 2 ;;
                        --paprika=*) paprika="${1#--paprika=}"; have_paprika=1; shift ;;
                        *) die_usage ;;
                    esac
                done
                # both identifiers and the basis are mandatory; an identifier outside the letter/digit/-
                # /_ set is a usage error, an empty or tab-bearing basis is a refusal (pipeline.md §3).
                # --paprika is optional: the CoinPaprika id of the same coin, read only when CoinGecko
                # does not answer.
                [[ "$have_cg" -eq 1 && "$have_slug" -eq 1 && "$have_basis" -eq 1 ]] || die_usage
                case "$cg" in *[!A-Za-z0-9_-]*) echo "error: --coingecko 只能是字母、数字、- 或 _: $cg" >&2; exit 2 ;; esac
                case "$slug" in *[!A-Za-z0-9_-]*) echo "error: --llama 只能是字母、数字、- 或 _: $slug" >&2; exit 2 ;; esac
                case "$paprika" in *[!A-Za-z0-9_-]*) echo "error: --paprika 只能是字母、数字、- 或 _: $paprika" >&2; exit 2 ;; esac
                case "$basis" in ''|*$'\t'*|*$'\n'*) refused "依据为空或带制表符/换行，拒绝登记" ;; esac
                if [[ "$have_paprika" -eq 1 ]]; then
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer add --coingecko "$cg" --llama "$slug" --basis "$basis" --paprika "$paprika"
                fi
                exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" peer add --coingecko "$cg" --llama "$slug" --basis "$basis" ;;
            assumption)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                key="" value="" basis="" ev="" tier="" have_tier=0
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --key) [[ $# -ge 2 ]] || die_usage; key="$2"; shift 2 ;;
                        --key=*) key="${1#--key=}"; shift ;;
                        --value) [[ $# -ge 2 ]] || die_usage; value="$2"; shift 2 ;;
                        --value=*) value="${1#--value=}"; shift ;;
                        --basis) [[ $# -ge 2 ]] || die_usage; basis="$2"; shift 2 ;;
                        --basis=*) basis="${1#--basis=}"; shift ;;
                        --evidence) [[ $# -ge 2 ]] || die_usage; ev="$2"; shift 2 ;;
                        --evidence=*) ev="${1#--evidence=}"; shift ;;
                        --tier) [[ $# -ge 2 ]] || die_usage; [[ "$have_tier" -eq 0 ]] || die_usage; tier="$2"; have_tier=1; shift 2 ;;
                        --tier=*) [[ "$have_tier" -eq 0 ]] || die_usage; tier="${1#--tier=}"; have_tier=1; shift ;;
                        *) die_usage ;;
                    esac
                done
                # the key set, the number shape and the per-key ranges are usage errors here; the
                # existence of --evidence is the perl layer's refusal (it reads the ledger)
                case "$key" in
                    supply_12m|revenue_growth|holder_share|discount_rate) ;;
                    *) echo "error: --key 只能是 supply_12m、revenue_growth、holder_share 或 discount_rate: $key" >&2; exit 2 ;;
                esac
                # a number with the shape the ledger stores, plus the per-key range: one perl check
                # for both, because the shell patterns cannot say "a decimal, maybe signed"
                perl -e 'my ($k, $v) = @ARGV;
                    exit 1 unless defined $v && $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
                    exit 2 if $k eq "supply_12m" && $v + 0 <= 0;
                    exit 2 if $k eq "holder_share" && ($v + 0 < 0 || $v + 0 > 100);
                    exit 2 if $k eq "discount_rate" && $v + 0 <= 0;
                    exit 0' "$key" "$value"
                rc=$?
                if [[ "$rc" -eq 1 ]]; then echo "error: --value 不是数: $value" >&2; exit 2
                elif [[ "$rc" -eq 2 ]]; then echo "error: --value 超出 $key 的取值范围: $value" >&2; exit 2
                fi
                if [[ "$key" == holder_share ]]; then
                    case "$tier" in
                        A|B|C|D) [[ "$have_tier" -eq 1 ]] || { echo "error: holder_share 必须带 --tier A|B|C|D（A 合约硬约束 75%–100% / B 承诺比例但可调 40%–75% / C 纯自由裁量 10%–40% / D 无捕获路径 0%）" >&2; exit 2; } ;;
                        *) echo "error: holder_share 必须带 --tier A|B|C|D（A 合约硬约束 75%–100% / B 承诺比例但可调 40%–75% / C 纯自由裁量 10%–40% / D 无捕获路径 0%）" >&2; exit 2 ;;
                    esac
                elif [[ "$have_tier" -eq 1 ]]; then
                    echo "error: --tier 只用于 --key holder_share，$key 不收" >&2; exit 2
                fi
                case "$basis" in ''|*$'\t'*|*$'\n'*) refused "缺依据，或依据带制表符/换行，拒绝登记" ;; esac
                if [[ "$have_tier" -eq 1 ]]; then
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" assumption add --key "$key" --value "$value" --basis "$basis" --evidence "$ev" --tier "$tier"
                fi
                exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" assumption add --key "$key" --value "$value" --basis "$basis" --evidence "$ev" ;;
            scenario)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                sname="" stext="" rev="" mult="" sfacts="" sclaims=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --name) [[ $# -ge 2 ]] || die_usage; sname="$2"; shift 2 ;;
                        --name=*) sname="${1#--name=}"; shift ;;
                        --text) [[ $# -ge 2 ]] || die_usage; stext="$2"; shift 2 ;;
                        --text=*) stext="${1#--text=}"; shift ;;
                        --revenue) [[ $# -ge 2 ]] || die_usage; rev="$2"; shift 2 ;;
                        --revenue=*) rev="${1#--revenue=}"; shift ;;
                        --multiple) [[ $# -ge 2 ]] || die_usage; mult="$2"; shift 2 ;;
                        --multiple=*) mult="${1#--multiple=}"; shift ;;
                        --facts) [[ $# -ge 2 ]] || die_usage; sfacts="$2"; shift 2 ;;
                        --facts=*) sfacts="${1#--facts=}"; shift ;;
                        --claims) [[ $# -ge 2 ]] || die_usage; sclaims="$2"; shift 2 ;;
                        --claims=*) sclaims="${1#--claims=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                case "$sname" in
                    bear|base|bull) ;;
                    *) echo "error: --name 只能是 bear、base 或 bull: $sname" >&2; exit 2 ;;
                esac
                # the ratios are positive numbers (a base scenario pins both at 1) and one citation
                # list must be given; those are usage errors, a missing or tab-bearing text is a refusal
                perl -e 'my ($rev, $mult, $name) = @ARGV;
                    for my $v ($rev, $mult) { exit 2 unless defined $v && $v =~ /\A[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/ && $v + 0 > 0 }
                    exit 2 if $name eq "base" && ($rev + 0 != 1 || $mult + 0 != 1);
                    exit 0' "$rev" "$mult" "$sname" || { echo "error: --revenue/--multiple 要是正数（中性情景两个都是 1）: $rev $mult" >&2; exit 2; }
                [[ -n "$sfacts" || -n "$sclaims" ]] || die_usage
                case "$stext" in ''|*$'\t'*|*$'\n'*) refused "缺经营假设，或假设带制表符/换行，拒绝登记" ;; esac
                case "$sfacts$sclaims" in *$'\t'*|*$'\n'*) refused "引用清单带制表符/换行，拒绝登记" ;; esac
                exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" scenario add --name "$sname" --text "$stext" --revenue "$rev" --multiple "$mult" --facts "$sfacts" --claims "$sclaims" ;;
            ruling)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                follow="" reason=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --follow) [[ $# -ge 2 ]] || die_usage; follow="$2"; shift 2 ;;
                        --follow=*) follow="${1#--follow=}"; shift ;;
                        --reason) [[ $# -ge 2 ]] || die_usage; reason="$2"; shift 2 ;;
                        --reason=*) reason="${1#--reason=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                case "$follow" in
                    1|2) ;;
                    *) echo "error: --follow 只能是 1 或 2: $follow" >&2; exit 2 ;;
                esac
                case "$reason" in ''|*$'\t'*|*$'\n'*) refused "缺原因，或原因带制表符/换行，拒绝登记" ;; esac
                exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" ruling add --follow "$follow" --reason "$reason" ;;
            valuation)
                # the run id is shifted off already: nothing left is the calc, a --done left is the gate
                if [[ $# -eq 0 ]]; then
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" calc
                elif [[ $# -eq 2 && "$1" == "--window" ]]; then
                    case "$2" in 30d|90d|365d) ;; *) die_usage ;; esac
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" calc --window "$2"
                elif [[ $# -eq 1 && "$1" == "--done" ]]; then
                    exec bash "$here/scripts/valuation/valuation.sh" "$RUN_DIR" gate
                else
                    valuation_usage "${1:-}" "${2:-}"
                fi ;;
            risk)
                # the run id is shifted off already: nothing left is the list, a --done left is the gate.
                # The vocabulary and the empty-or-broken fields are checked here and again in the perl
                # (two layers validate); which theses exist is the perl's to say.
                if [[ $# -eq 0 ]]; then
                    exec bash "$here/scripts/risk/risk.sh" "$RUN_DIR" list
                elif [[ $# -eq 1 && "$1" == "--done" ]]; then
                    exec bash "$here/scripts/risk/risk.sh" "$RUN_DIR" gate
                else
                    ract="${1:-}"; shift
                    case "$ract" in add|cover) ;; *) die_usage ;; esac
                    rcat="" rtext="" rsource="" rsev="" rtheses="" rstate="" rchecked="" rfacts="" rclaims=""
                    while [[ $# -gt 0 ]]; do
                        case "$1" in
                            --category) [[ $# -ge 2 ]] || die_usage; rcat="$2"; shift 2 ;;
                            --category=*) rcat="${1#--category=}"; shift ;;
                            --text) [[ $# -ge 2 ]] || die_usage; rtext="$2"; shift 2 ;;
                            --text=*) rtext="${1#--text=}"; shift ;;
                            --source) [[ $# -ge 2 ]] || die_usage; rsource="$2"; shift 2 ;;
                            --source=*) rsource="${1#--source=}"; shift ;;
                            --severity) [[ $# -ge 2 ]] || die_usage; rsev="$2"; shift 2 ;;
                            --severity=*) rsev="${1#--severity=}"; shift ;;
                            --thesis) [[ $# -ge 2 ]] || die_usage; rtheses="$2"; shift 2 ;;
                            --thesis=*) rtheses="${1#--thesis=}"; shift ;;
                            --facts) [[ $# -ge 2 ]] || die_usage; rfacts="$2"; shift 2 ;;
                            --facts=*) rfacts="${1#--facts=}"; shift ;;
                            --claims) [[ $# -ge 2 ]] || die_usage; rclaims="$2"; shift 2 ;;
                            --claims=*) rclaims="${1#--claims=}"; shift ;;
                            --state) [[ $# -ge 2 ]] || die_usage; rstate="$2"; shift 2 ;;
                            --state=*) rstate="${1#--state=}"; shift ;;
                            --checked) [[ $# -ge 2 ]] || die_usage; rchecked="$2"; shift 2 ;;
                            --checked=*) rchecked="${1#--checked=}"; shift ;;
                            *) die_usage ;;
                        esac
                    done
                    case "$rcat" in
                        contracts|regulatory|concentration|unlocks|liquidity|dependency|correlation) ;;
                        *) echo "error: --category 只能是 contracts|regulatory|concentration|unlocks|liquidity|dependency|correlation: $rcat" >&2; exit 2 ;;
                    esac
                    if [[ "$ract" == add ]]; then
                        case "$rsev" in
                            high|medium|low) ;;
                            '') refused "发现缺严重度（--severity high、medium 或 low），拒绝登记" ;;
                            *) echo "error: --severity 只能是 high、medium 或 low: $rsev" >&2; exit 2 ;;
                        esac
                        case "$rtext" in ''|*$'\t'*|*$'\n'*) refused "发现缺文本，或文本带制表符/换行，拒绝登记" ;; esac
                        case "$rsource" in ''|*$'\t'*|*$'\n'*) refused "发现缺来源，或来源带制表符/换行，拒绝登记" ;; esac
                        [[ -n "$rtheses" ]] || refused "发现要点名所影响的论点：--thesis <t 编号,…>"
                        case "$rtheses" in ,*|*,|*,,*) refused "论点清单里有空项：$rtheses" ;; esac
                        exec bash "$here/scripts/risk/risk.sh" "$RUN_DIR" add --category "$rcat" --text "$rtext" \
                            --source "$rsource" --severity "$rsev" --thesis "$rtheses" \
                            --facts "$rfacts" --claims "$rclaims"
                    else
                        case "$rstate" in
                            检索范围内未发现|源不可用) ;;
                            *) echo "error: --state 只能是 检索范围内未发现 或 源不可用: $rstate" >&2; exit 2 ;;
                        esac
                        case "$rchecked" in ''|*$'\t'*|*$'\n'*) refused "覆盖行缺 --checked（实际查过的来源），或它带制表符/换行，拒绝登记" ;; esac
                        exec bash "$here/scripts/risk/risk.sh" "$RUN_DIR" cover --category "$rcat" --state "$rstate" \
                            --checked "$rchecked"
                    fi
                fi ;;
            sources)
                # the sources table as the ledger holds it (nothing printed when it does not exist yet)
                exec bash "$here/scripts/risk/risk.sh" "$RUN_DIR" sources ;;
            narrative)
                # nothing left is the list, a `set` left writes one chapter. The chapter range and the
                # empty-or-broken text are checked here and again in the perl (two layers validate);
                # whether the placeholders point at anything is the perl's to say.
                if [[ $# -eq 0 ]]; then
                    exec bash "$here/scripts/report/report.sh" "$RUN_DIR" narr list
                fi
                [[ "${1:-}" == set ]] || die_usage
                shift
                nch="" ntext=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --chapter) [[ $# -ge 2 ]] || die_usage; nch="$2"; shift 2 ;;
                        --chapter=*) nch="${1#--chapter=}"; shift ;;
                        --text) [[ $# -ge 2 ]] || die_usage; ntext="$2"; shift 2 ;;
                        --text=*) ntext="${1#--text=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                case "$nch" in
                    [1-7]) ;;
                    *) echo "error: --chapter 只能是 1 到 7（第 8 到 10 章由脚本渲染）: $nch" >&2; exit 2 ;;
                esac
                case "$ntext" in ''|*$'\t'*|*$'\n'*) refused "章文字为空或带制表符/换行，拒绝登记" ;; esac
                exec bash "$here/scripts/report/report.sh" "$RUN_DIR" narr set --chapter "$nch" --text "$ntext" ;;
            execution)
                [[ "${1:-}" == set ]] || die_usage
                shift
                xth="" xentry="" xef="" xstop="" xsf="" xre=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --thesis) [[ $# -ge 2 ]] || die_usage; xth="$2"; shift 2 ;;
                        --thesis=*) xth="${1#--thesis=}"; shift ;;
                        --entry) [[ $# -ge 2 ]] || die_usage; xentry="$2"; shift 2 ;;
                        --entry=*) xentry="${1#--entry=}"; shift ;;
                        --entry-facts) [[ $# -ge 2 ]] || die_usage; xef="$2"; shift 2 ;;
                        --entry-facts=*) xef="${1#--entry-facts=}"; shift ;;
                        --stop) [[ $# -ge 2 ]] || die_usage; xstop="$2"; shift 2 ;;
                        --stop=*) xstop="${1#--stop=}"; shift ;;
                        --stop-facts) [[ $# -ge 2 ]] || die_usage; xsf="$2"; shift 2 ;;
                        --stop-facts=*) xsf="${1#--stop-facts=}"; shift ;;
                        --recheck) [[ $# -ge 2 ]] || die_usage; xre="$2"; shift 2 ;;
                        --recheck=*) xre="${1#--recheck=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                # the shapes of --entry, --stop and --thesis are usage errors here; which keys and ids
                # exist is the perl layer's refusal (it reads the ledger)
                [[ -n "$xth" && -n "$xentry" && -n "$xef" && -n "$xstop" && -n "$xsf" && -n "$xre" ]] || die_usage
                perl -e 'my ($e, $s, $t) = @ARGV;
                    exit 1 unless defined $e && $e =~ /\A-?[0-9]+(\.[0-9]+)?(--?[0-9]+(\.[0-9]+)?)?\z/;
                    exit 1 unless defined $s && $s =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
                    exit 1 unless defined $t && $t =~ /\At[0-9]{2}\z/;
                    exit 0' "$xentry" "$xstop" "$xth" \
                    || { echo "error: --entry 要是 数 或 数-数、--stop 要是数、--thesis 要是 t 加两位数字: $xentry $xstop $xth" >&2; exit 2; }
                exec bash "$here/scripts/report/report.sh" "$RUN_DIR" exe set --thesis "$xth" --entry "$xentry" \
                    --entry-facts "$xef" --stop "$xstop" --stop-facts "$xsf" --recheck "$xre" ;;
            report)
                # the run id is shifted off already: nothing left is a render, --check checks the file
                # on disk, --done renders, checks and completes the stage
                if [[ $# -eq 0 ]]; then
                    exec bash "$here/scripts/report/report.sh" "$RUN_DIR" render
                elif [[ $# -eq 1 && "$1" == "--check" ]]; then
                    exec bash "$here/scripts/report/report.sh" "$RUN_DIR" check
                elif [[ $# -eq 1 && "$1" == "--done" ]]; then
                    exec bash "$here/scripts/report/report.sh" "$RUN_DIR" gate
                else
                    die_usage
                fi ;;
            brief)
                exec bash "$here/scripts/report/report.sh" "$RUN_DIR" brief ;;
        esac ;;
    *) die_usage ;;
esac
