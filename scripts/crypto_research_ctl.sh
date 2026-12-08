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
       crypto_research_ctl.sh scope <运行编号> [--id <coingecko id>]
       crypto_research_ctl.sh market <运行编号>
       crypto_research_ctl.sh fundamentals <运行编号> [--llama <协议标识> --basis "<依据>"] | --done
       crypto_research_ctl.sh claim <运行编号> add --topic <inflation|unlocks|value_capture> --text "<主张>" --source "<URL 或文档名>" [--date <YYYY-MM 或 YYYY-MM-DD>] [--note "<备注>"]
       crypto_research_ctl.sh claim <运行编号> list
       crypto_research_ctl.sh verify <运行编号>
       crypto_research_ctl.sh thesis <运行编号> add --text "<论点>" --claims <c 编号,…> [--facts <事实 key,…>]
       crypto_research_ctl.sh thesis <运行编号> drop --thesis <t 编号> --reason "<原因>"
       crypto_research_ctl.sh thesis <运行编号> list | --done
       crypto_research_ctl.sh signpost <运行编号> add --thesis <t 编号> --observe "<观测量>" --threshold "<阈值>" --at "<时点>"
       crypto_research_ctl.sh catalyst <运行编号> add --date <YYYY-MM-DD> --source "<URL 或文档名>" --text "<事件>" --impact <high|medium|low>
       crypto_research_ctl.sh facts <运行编号>
       crypto_research_ctl.sh version | help
EOF
}
die_usage() { usage >&2; exit 2; }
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
    next|scope|market|facts|fundamentals|claim|verify|thesis|signpost|catalyst)
        case "$sub" in
            next|market|facts|verify) [[ $# -eq 1 ]] || die_usage ;;
            scope) [[ $# -ge 1 && $# -le 3 ]] || die_usage ;;
            fundamentals) [[ $# -ge 1 ]] || die_usage ;;
            claim|thesis|signpost|catalyst) [[ $# -ge 2 ]] || die_usage ;;
        esac
        run_id="$1"; shift
        run_dir_of "$run_id"
        lock_take "$RUN_DIR/.lock"
        seal_check "$RUN_DIR"
        case "$sub" in
            next)
                # the router: the implemented stages in order, one "name:说明" a row; a new stage is one
                # more row here. fundamentals has two steps: the script part, then claims and the gate.
                st="$(ledger_out state "$RUN_DIR")" || exit "$?"
                for row in "scope:范围（确认资产身份）" "market:行情（现价、市值、供应量、日线与 BTC 基准）"; do
                    if [[ "$(printf '%s\n' "$st" | awk -F'\t' -v k="${row%%:*}" '$1 == k { print $2; exit }')" == todo ]]; then
                        echo "阶段：${row#*:}"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh ${row%%:*} $run_id"
                        exit 0
                    fi
                done
                fst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "fundamentals" { print $2; exit }')"
                if [[ "$fst" != "done" ]]; then
                    if [[ "$fst" == todo || -z "$fst" ]]; then
                        echo "阶段：基本面（供应量差额、TVL、费用与收入）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh fundamentals $run_id"
                    else
                        echo "阶段：基本面（主张与完成闸门）"
                        echo "NEXT: bash scripts/crypto_research_ctl.sh fundamentals $run_id --done"
                    fi
                    exit 0
                fi
                # the thesis stage: verify first (and again while the verdict is 无已确认主张), then the
                # register commands and the gate; the verdict lives in state.tsv as thesis_verify
                tv="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "thesis_verify" { print $2; exit }')"
                if [[ -z "$tv" || "$tv" == 无已确认主张* ]]; then
                    echo "阶段：论点（经 research 核验主张）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh verify $run_id"
                    exit 0
                fi
                tst="$(printf '%s\n' "$st" | awk -F'\t' '$1 == "thesis" { print $2; exit }')"
                if [[ "$tst" != "done" ]]; then
                    echo "阶段：论点（论点、路标与催化日历，然后完成闸门）"
                    echo "NEXT: bash scripts/crypto_research_ctl.sh thesis $run_id --done"
                    exit 0
                fi
                # every implemented stage is done. The stop mark is a bare DONE: on the last line, the way
                # docs/design/pipeline.md §3 words it and the acceptance probe pins it; what it covers is
                # said on the line before
                echo "论点完成，R3 到此为止（估值、风险、报告尚未实现）"
                echo "DONE:" ;;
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
                    inflation|unlocks|value_capture) ;;
                    *) echo "error: --topic 只能是 inflation、unlocks 或 value_capture: $topic" >&2; exit 2 ;;
                esac
                case "$text" in ''|*$'\t'*|*$'\n'*) refused "主张文本为空或带制表符/换行，拒绝登记" ;; esac
                case "$source" in ''|*$'\t'*|*$'\n'*) refused "主张缺来源或来源带制表符/换行，拒绝登记" ;; esac
                case "$note" in *$'\t'*|*$'\n'*) refused "备注带制表符或换行，拒绝登记" ;; esac
                if [[ "$topic" == unlocks && -z "$cdate" ]]; then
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
                thesis="" observe="" threshold="" at=""
                while [[ $# -gt 0 ]]; do
                    case "$1" in
                        --thesis) [[ $# -ge 2 ]] || die_usage; thesis="$2"; shift 2 ;;
                        --thesis=*) thesis="${1#--thesis=}"; shift ;;
                        --observe) [[ $# -ge 2 ]] || die_usage; observe="$2"; shift 2 ;;
                        --observe=*) observe="${1#--observe=}"; shift ;;
                        --threshold) [[ $# -ge 2 ]] || die_usage; threshold="$2"; shift 2 ;;
                        --threshold=*) threshold="${1#--threshold=}"; shift ;;
                        --at) [[ $# -ge 2 ]] || die_usage; at="$2"; shift 2 ;;
                        --at=*) at="${1#--at=}"; shift ;;
                        *) die_usage ;;
                    esac
                done
                [[ -n "$thesis" ]] || die_usage
                for cell in "$observe" "$threshold" "$at"; do
                    case "$cell" in ''|*$'\t'*|*$'\n'*) refused "路标的观测量、阈值、时点缺一不可，且不能带制表符/换行，拒绝登记" ;; esac
                done
                exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" signpost --thesis "$thesis" --observe "$observe" --threshold "$threshold" --at "$at" ;;
            catalyst)
                action="${1:-}"; shift
                [[ "$action" == add ]] || die_usage
                cdate="" source="" text="" impact=""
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
                exec bash "$here/scripts/thesis/thesis.sh" "$RUN_DIR" catalyst --date "$cdate" --source "$source" --text "$text" --impact "$impact" ;;
        esac ;;
    *) die_usage ;;
esac
