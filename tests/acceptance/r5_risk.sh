#!/usr/bin/env bash
# tests/acceptance/r5_risk.sh — the acceptance probe of roadmap stage R5 (风险阶段与来源表).
#   bash tests/acceptance/r5_risk.sh              run from any directory
#   bash tests/acceptance/r5_risk.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 to R4 probes read-only: sourcing tests/acceptance/r4_valuation.sh with CR_R4_LIB=1 gives their
# assertion helpers, entry runners, ledger readers, fixtures, fetch stubs, oracles and the research stand-in, and
# with them the walk through the valuation stage. This file adds readers for risks.tsv and sources.tsv and works the
# coverage table out from the ledger on its own; it shares nothing with scripts/.
# Scenarios (the scope, market, fundamentals, thesis and valuation stages run first every time, unless said):
#   K1 main path        after 估值完成 next gives the risk gate; the list shows the two script-backed categories
#                       as 有记录 and the other five as 未覆盖 without writing; the gate refuses, names the five
#                       with the cover command and says that it does not write for the model; refusals and
#                       usage errors leave the ledger alone; the script rows for
#                       correlation and liquidity appear on the first write and name their fact keys; cover on a
#                       category that has a script row is refused; seven findings land as registered; the list
#                       shows seven lines of 有记录; the gate passes, prints 风险完成, the stage is done; after
#                       that no risk command writes any more
#   K2 mixed coverage  findings for three categories, cover rows for two, script rows for two: the gate passes
#                       and counts the three states
#   K3 one left        six categories covered, one left: the gate refuses naming that one, nothing written
#   K4 short history   beta is n.d.: no script row for correlation, its cover row is accepted
#   K5 sources         sources.tsv: ids in a row, no source twice, no 测算 row, the sources command prints the
#                       file; with DefiLlama down the n.d. rows leave no source row
#   K6 tamper          one byte changed in risks.tsv, then in sources.tsv: risk, sources and next exit 12
#   K7 rest            SKILL.md, references/risk.md, unit cases, version
shopt -s nullglob
export LC_ALL=C
# CR_R4_LIB=1 makes the R4 probe (and through it the earlier ones) define its functions and stop before its scenarios
# shellcheck source=r4_valuation.sh
CR_R4_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r4_valuation.sh"
unset CR_R4_LIB

# ---------------------------------------------------------------- this stage's own readers

CATS='contracts regulatory concentration unlocks liquidity dependency correlation'
R_F=""; K1_RUN=""

rcat() { awk -F'\t' -v c="$2" '$1 == c' "$1/risks.tsv" 2>/dev/null; }                          # <run dir> <category>: its rows
script_row() { rcat "$1" "$2" | awk -F'\t' '$2 == "有记录" && index($4, "facts:") == 1'; }   # <run dir> <category>: its script row
num_p() { [[ "${1:-}" =~ ^-?[0-9]+([.][0-9]+)?([eE][-+]?[0-9]+)?$ ]]; }
scriptable() { # <run dir> <category>: yes when the ledger's facts carry the numbers a script row needs
    case "$2" in
        correlation) num_p "$(ff "$1" beta_90d 2)" && num_p "$(ff "$1" corr_90d 2)" ;;
        liquidity) num_p "$(ff "$1" volume_24h 2)" ;;
        *) return 1 ;;
    esac
}
cov_of() { # <run dir> <category> -> 有记录 | 检索范围内未发现 | 源不可用 | 未覆盖, worked out from the ledger on
    # its own: the rows of risks.tsv, and 有记录 for a category whose script row the facts can support (the
    # gate counts that row, so the coverage table does too)
    local rows; rows="$(rcat "$1" "$2")"
    if printf '%s\n' "$rows" | awk -F'\t' '$2 == "有记录"' | grep -q .; then printf '有记录\n'
    elif printf '%s\n' "$rows" | awk -F'\t' '$2 == "检索范围内未发现"' | grep -q .; then printf '检索范围内未发现\n'
    elif printf '%s\n' "$rows" | awk -F'\t' '$2 == "源不可用"' | grep -q .; then printf '源不可用\n'
    elif scriptable "$1" "$2"; then printf '有记录\n'
    else printf '未覆盖\n'; fi
}
cover_table() { printf '%s\n' "$1" | awk -F'\t' 'NF == 2 && $1 ~ /^(contracts|regulatory|concentration|unlocks|liquidity|dependency|correlation)$/ && $2 ~ /^(有记录|检索范围内未发现|源不可用|未覆盖)$/'; }
check_cover() { # <tag> <run dir> <output of risk <运行编号>>: the list prints one line per category with the state the ledger supports
    local tag="$1" c got
    for c in $CATS; do
        got="$(cover_table "$3" | awk -F'\t' -v c="$c" '$1 == c { print $2; exit }')"
        check_eq "$tag 覆盖表里 $c 的状态与账本一致" "$(cov_of "$2" "$c")" "$got"
    done
    check_eq "$tag 覆盖表恰好七行" 7 "$(cover_table "$3" | grep -c .)"
}
check_risks() { # <tag> <run dir>: seven columns, known categories, three states, three grades, every cited thesis registered and not withdrawn
    local tag="$1" f="$2/risks.tsv" bad
    if [[ ! -s "$f" ]]; then notok "$tag risks.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag risks.tsv 有行"
    check_eq "$tag risks.tsv 每行七列" "" "$(awk -F'\t' 'NF != 7 { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag risks.tsv 的类别只有七个" "" "$(awk -F'\t' -v re="^($(alt "$CATS"))\$" '$1 !~ re { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag risks.tsv 的状态只有三态" "" "$(awk -F'\t' '$2 !~ /^(有记录|检索范围内未发现|源不可用)$/ { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag risks.tsv 的严重度只有三档或 -" "" "$(awk -F'\t' '$5 !~ /^(high|medium|low|-)$/ { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag risks.tsv 的登记时间是 UTC 时间戳" "" "$(awk -F'\t' -v ts="^$TS_RE\$" '$7 !~ ts { print $1 }' "$f" | paste -sd, -)"
    bad="$(awk -F'\t' 'NR == FNR { if ($12 ~ /^已撤回（/) w[$1] = 1; else t[$1] = 1; next }
        $6 != "-" { n = split($6, a, ","); for (i = 1; i <= n; i++) if (!t[a[i]] || w[a[i]]) print $1 ":" a[i] }' "$2/judgments.tsv" "$f" | paste -sd, -)"
    check_eq "$tag 风险点名的论点都是没被撤回的已登记论点" "" "$bad"
}
check_sources() { # <tag> <run dir>: seven columns, ids in a row, no source twice, two tiers only, no 测算 row
    local tag="$1" f="$2/sources.tsv" bad
    if [[ ! -s "$f" ]]; then notok "$tag sources.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag sources.tsv 有行"
    check_eq "$tag sources.tsv 每行七列" "" "$(awk -F'\t' 'NF != 7 { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag sources.tsv 的编号是 n 加两位数字、按登记顺序递增" "" "$(awk -F'\t' '{ n++; if ($1 != sprintf("n%02d", n)) print $1 }' "$f" | paste -sd, -)"
    bad="$(cut -f2-4,7 "$f" | sort | uniq -d | paste -sd, -)"
    check_eq "$tag sources.tsv 没有两行是同一个来源" "" "$bad"
    check_eq "$tag sources.tsv 的层级只有一手与二手" "" "$(awk -F'\t' '$2 != "一手" && $2 != "二手" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 测算行不入来源表" "" "$(awk -F'\t' '$3 == "测算" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 一手的来源带发布主体与系统名" "" "$(awk -F'\t' '$2 == "一手" && ($3 == "-" || $4 == "-" || $4 == "") { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 检索于是日期" "" "$(awk -F'\t' '$6 !~ /^[0-9]{4}-[0-9]{2}-[0-9]{2}$/ { print $1 }' "$f" | paste -sd, -)"
}

# ---------------------------------------------------------------- this stage's own machinery

FIX_HOOK=""
to_risk_gate() { # <home> <market variant>: a run taken through 估值完成; exit 1 when a step failed. R_F is its run directory.
    # FIX_HOOK (a command) runs after the fixtures are generated and before init: a later stage's probe uses it to retune a fixture
    local home="$1"
    use_home4 "$home" "$2" ok ok
    if [[ -n "$FIX_HOOK" ]]; then eval "$FIX_HOOK"; fi
    REG_TXT="$WORK/reg_${SCN}.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 1
    to_fundamentals_done || return 1
    to_thesis_done || return 1
    V_F="$home/$RUN"
    peer_add peera peer-a p01
    peer_add peerb peer-b p02
    peer_add peerc peer-c p03
    do_next
    check_re "$SCN 论点完成后 next 给 valuation" "^NEXT: bash scripts/crypto_research_ctl\\.sh valuation $RUN_ID_RE\$" "$NEXT_LAST"
    calc || return 1
    exp4 main "$WORK/exp_${SCN}_main.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    read_plan
    four_assumptions
    three_scenarios
    calc
    cr ruling "$RUN" add --follow 1 --reason "第二法把终点价值压在收入倍数上，没有计入费用端的现金流，偏乐观"
    check_eq "$SCN 登记裁定退出 0" 0 "$CR_RC"
    calc || return 1 # the gate refuses a registration that was not recalculated
    cr valuation "$RUN" --done
    check_eq "$SCN 估值闸门退出 0" 0 "$CR_RC"
    do_next
    check_re "$SCN 估值完成后 next 给风险闸门" "^NEXT: bash scripts/crypto_research_ctl\\.sh risk $RUN_ID_RE --done\$" "$NEXT_LAST"
    R_F="$V_F"
}
finding() { # <category>: one finding under the thesis t02
    cr risk "$RUN" add --category "$1" --text "发现：$1 的风险" --source "https://docs.example/$1" --severity high --thesis t02
    check_eq "$SCN 登记 $1 的发现退出 0" 0 "$CR_RC"
    check_eq "$SCN 登记 $1 的发现打印已登记" "已登记 $1" "$(last_line "$CR_OUT")"
}
covering() { # <category> <state> [what was checked]
    cr risk "$RUN" cover --category "$1" --state "$2" --checked "${3:-代币经济学文档、官方公告}"
    check_eq "$SCN 登记 $1 的覆盖行退出 0" 0 "$CR_RC"
    check_eq "$SCN 登记 $1 的覆盖行打印已登记" "已登记 $1" "$(last_line "$CR_OUT")"
}
risk_stop() { # <tag>: after 风险完成 next gives DONE or a later stage's command, never one of the risk stage
    do_next
    check_re "$1 风险完成后 next 给 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE( --done)?)\$" "$NEXT_LAST"
    check_nore "$1 风险完成后 next 不再给风险阶段的命令" '[[:space:]]risk[[:space:]]' "$NEXT_LAST"
}

selftest5() { # this probe's own machinery must be right before its red can mean anything
    local d="$WORK/self5" tab=$'\t' out rc ts='2026-12-09T00:00:00Z' p
    use_home4 "$WORK/home/self5" ok ok ok
    # the readers against ledgers written by hand
    rm -rf "$d"; mkdir -p "$d/ok" "$d/w1" "$d/w2" "$d/w3" "$d/s_ok" "$d/s_w1" "$d/s_w2" "$d/s_w3" "$d/s_w4"
    printf 't01\tthesis\t-\t论点一\t-\t-\t-\t-\t-\t-\tc01\t已撤回（写错了）\t%s\nt02\tthesis\t-\t论点二\t-\t-\t-\t-\t-\t-\tc01\t-\t%s\n' "$ts" "$ts" > "$d/ok/judgments.tsv"
    printf '%s\n' \
        "contracts${tab}有记录${tab}发现：合约与托管${tab}https://docs.example/audit${tab}high${tab}t02${tab}$ts" \
        "unlocks${tab}检索范围内未发现${tab}查过：代币经济学文档、官方公告${tab}-${tab}-${tab}-${tab}$ts" \
        "dependency${tab}源不可用${tab}查过：DefiLlama 的排放接口要付费计划${tab}-${tab}-${tab}-${tab}$ts" \
        "correlation${tab}有记录${tab}脚本入账：beta_90d=1.2、corr_90d=0.8${tab}facts:beta_90d,corr_90d${tab}-${tab}-${tab}$ts" > "$d/ok/risks.tsv"
    for p in w1 w2 w3; do cp "$d/ok/judgments.tsv" "$d/$p/judgments.tsv"; done
    awk -F'\t' 'BEGIN { OFS = "\t" } { NF = 6; print }' "$d/ok/risks.tsv" > "$d/w1/risks.tsv"
    # (the wrong ledgers are made with awk: BSD sed does not read a tab as \t)
    awk -F'\t' 'BEGIN { OFS = "\t" } $1 == "contracts" { $6 = "t01" } { print }' "$d/ok/risks.tsv" > "$d/w2/risks.tsv"
    awk -F'\t' 'BEGIN { OFS = "\t" } $1 == "unlocks" { $2 = "未发现" } { print }' "$d/ok/risks.tsv" > "$d/w3/risks.tsv"
    out="$( ( check_risks 自检 "$d/ok" ) 2>&1 )"; check_nore "自检：check_risks 放过一份对的账本" '^not ok' "$out"
    for p in w1 w2 w3; do
        out="$( ( check_risks 自检 "$d/$p" ) 2>&1 )"
        check_re "自检：check_risks 查出 $p 这份错的账本" '^not ok' "$out"
    done
    check_eq "自检：有发现的类别是有记录" "有记录" "$(cov_of "$d/ok" contracts)"
    check_eq "自检：只有覆盖行的类别是覆盖行写的状态" "源不可用" "$(cov_of "$d/ok" dependency)"
    check_eq "自检：什么都没有的类别是未覆盖" "未覆盖" "$(cov_of "$d/ok" liquidity)"
    printf 'regulatory\t未覆盖\ncontracts\t有记录\nunlocks\t检索范围内未发现\ndependency\t源不可用\ncorrelation\t有记录\nliquidity\t未覆盖\nconcentration\t未覆盖\n' > "$WORK/self5_list.txt"
    out="$( ( check_cover 自检 "$d/ok" "$(cat "$WORK/self5_list.txt")" ) 2>&1 )"; check_nore "自检：check_cover 放过一份与账本一致的覆盖表" '^not ok' "$out"
    awk -F'\t' 'BEGIN { OFS = "\t" } $1 == "unlocks" { $2 = "有记录" } { print }' "$WORK/self5_list.txt" > "$WORK/self5_list_wrong.txt"
    out="$( ( check_cover 自检 "$d/ok" "$(cat "$WORK/self5_list_wrong.txt")" ) 2>&1 )"; check_re "自检：check_cover 查出与账本不一致的覆盖表" '^not ok' "$out"
    mkdir -p "$d/f1" "$d/f2"
    printf 'beta_90d\t1.2\t-\t测算\t-\t%s\t-\t\ncorr_90d\t0.8\t-\t测算\t-\t%s\t-\t\nvolume_24h\tn.d.\tUSD\tCoinGecko\t-\t%s\t-\t\n' "$ts" "$ts" "$ts" > "$d/f1/facts.tsv"
    printf 'beta_90d\tn.d.\t-\t测算\t-\t%s\t-\t\ncorr_90d\t0.8\t-\t测算\t-\t%s\t-\t\nvolume_24h\t1200\tUSD\tCoinGecko\t-\t%s\t-\t\n' "$ts" "$ts" "$ts" > "$d/f2/facts.tsv"
    check_eq "自检：事实里有 beta 与相关系数时相关性算有记录" "有记录" "$(cov_of "$d/f1" correlation)"
    check_eq "自检：成交额是 n.d. 时流动性算未覆盖" "未覆盖" "$(cov_of "$d/f1" liquidity)"
    check_eq "自检：beta 是 n.d. 时相关性算未覆盖" "未覆盖" "$(cov_of "$d/f2" correlation)"
    check_eq "自检：成交额是数字时流动性算有记录" "有记录" "$(cov_of "$d/f2" liquidity)"
    check_eq "自检：其余五类不靠事实入账" "未覆盖" "$(cov_of "$d/f1" contracts)"
    printf '%s\n' \
        "n01${tab}一手${tab}CoinGecko${tab}/api/v3/simple/price${tab}-${tab}2026-12-09${tab}-" \
        "n02${tab}二手${tab}-${tab}https://docs.example/hip${tab}-${tab}2026-12-09${tab}https://docs.example/hip" > "$d/s_ok/sources.tsv"
    for p in s_w1 s_w2 s_w3 s_w4; do cp "$d/s_ok/sources.tsv" "$d/$p/sources.tsv"; done
    { cat "$d/s_ok/sources.tsv"; printf 'n03\t一手\tDefiLlama\t/tvl/hyperliquid\t-\t2026-12-09\t-\n'; } > "$d/s_w1/sources.tsv"
    { printf 'n01\t一手\tCoinGecko\t/api/v3/simple/price\t-\t2026-12-09\t-\n'; printf 'n03\t一手\tCoinGecko\t/api/v3/coins/{id}\t-\t2026-12-09\t-\n'; } > "$d/s_w2/sources.tsv"
    { cat "$d/s_ok/sources.tsv"; printf 'n03\t一手\t测算\t-\t-\t2026-12-09\t-\n'; } > "$d/s_w3/sources.tsv"
    { cat "$d/s_ok/sources.tsv"; printf 'n03\t二手\t-\thttps://docs.example/hip\t-\t2026-12-09\thttps://docs.example/hip\n'; } > "$d/s_w4/sources.tsv"
    out="$( ( check_sources 自检 "$d/s_ok" ) 2>&1 )"; check_nore "自检：check_sources 放过一份对的来源表" '^not ok' "$out"
    for p in s_w1 s_w2 s_w3 s_w4; do
        out="$( ( check_sources 自检 "$d/$p" ) 2>&1 )"
        if [[ "$p" == s_w1 ]]; then check_nore "自检：check_sources 放过三行各不相同的来源表" '^not ok' "$out"
        else check_re "自检：check_sources 查出 $p 这份错的来源表" '^not ok' "$out"; fi
    done
    out="$( ( check_nore 自检 '[[:space:]]risk[[:space:]]' 'NEXT: bash scripts/crypto_research_ctl.sh risk r001-20261209 --done' ) 2>&1 )"; check_re "自检：「不再给风险命令」那条查出风险自己的命令" '^not ok' "$out"
    out="$( ( check_nore 自检 '[[:space:]]risk[[:space:]]' 'NEXT: bash scripts/crypto_research_ctl.sh report r001-20261209 --done' ) 2>&1 )"; check_nore "自检：「不再给风险命令」那条放过后续阶段的命令" '^not ok' "$out"
}

# ---------------------------------------------------------------- scenarios

k1_main() {
    local home="$WORK/home/k1" f sig0 sig1 row tab=$'\t' c
    SCN=K1
    to_risk_gate "$home" ok || return 0
    f="$R_F"
    cr thesis "$RUN" add --text "$TH2" --claims c01
    check_eq "K1 登记第二条论点退出 0" 0 "$CR_RC"
    cr risk "$RUN"
    check_eq "K1 还没有行时 risk 列表退出 0" 0 "$CR_RC"
    check_cover "K1 还没有行时" "$f" "$CR_OUT"
    check_eq "K1 还没有行时只有能由脚本入账的流动性、相关性读作有记录" "未覆盖 未覆盖 未覆盖 未覆盖 有记录 未覆盖 有记录" \
        "$(cover_table "$CR_OUT" | cut -f2 | paste -sd' ' -)"
    check_eq "K1 读列表不建 risks.tsv" "" "$(ls "$f/risks.tsv" 2>/dev/null)"
    sig0="$(seal_of "$f")"
    cr risk "$RUN" --done
    check_eq "K1 什么都没登记时闸门退出 3" 3 "$CR_RC"
    for c in contracts regulatory concentration unlocks dependency; do check_has "K1 闸门点名没有覆盖的 $c" "$c" "$CR_OUT"; done
    for c in liquidity correlation; do check_nore "K1 闸门不再点名将由脚本入账的 $c" "$c" "$CR_OUT"; done
    check_has "K1 闸门把没有覆盖的五类列全" "闸门不代写：contracts,regulatory,concentration,unlocks,dependency" "$CR_OUT"
    check_has "K1 闸门给出 cover 命令" "risk $RUN cover --category" "$CR_OUT"
    check_has "K1 闸门写明它不代写" "闸门不代写" "$CR_OUT"
    check_eq "K1 闸门拒绝时账本不变" "$sig0" "$(seal_of "$f")"
    check_eq "K1 那时没有建 risks.tsv" "" "$(ls "$f/risks.tsv" 2>/dev/null)"
    # refusals and usage errors: nothing is written
    cr risk "$RUN" add --category regulatory --text "发现" --severity high --thesis t01
    check_eq "K1 发现缺来源是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --thesis t01
    check_eq "K1 发现缺严重度是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high
    check_eq "K1 发现缺论点是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "" --source "https://docs.example/r" --severity high --thesis t01
    check_eq "K1 发现文本为空是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "$(printf 'a\tb')" --source "https://docs.example/r" --severity high --thesis t01
    check_eq "K1 发现文本带制表符是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis t09
    check_eq "K1 发现点名不存在的论点是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,"
    check_eq "K1 论点清单里有空项是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category nuclear --text "发现" --source "https://docs.example/r" --severity high --thesis t01
    check_eq "K1 类别不在七类之内是用法错误" 2 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity urgent --thesis t01
    check_eq "K1 严重度不在三档之内是用法错误" 2 "$CR_RC"
    cr risk "$RUN" cover --category unlocks --state 有记录 --checked "随手写的"
    check_eq "K1 cover 的状态写有记录是用法错误" 2 "$CR_RC"
    cr risk "$RUN" cover --category unlocks --state maybe --checked "随手写的"
    check_eq "K1 cover 的状态不在两种之内是用法错误" 2 "$CR_RC"
    cr risk "$RUN" cover --category nuclear --state 源不可用 --checked "随手写的"
    check_eq "K1 cover 的类别不在七类之内是用法错误" 2 "$CR_RC"
    cr risk "$RUN" cover --category unlocks --state 检索范围内未发现
    check_eq "K1 cover 缺 --checked 是拒绝" 1 "$CR_RC"
    cr risk "$RUN" cover --category unlocks --state 检索范围内未发现 --checked ""
    check_eq "K1 cover 的 --checked 为空是拒绝" 1 "$CR_RC"
    cr risk "$RUN" cover --category unlocks --state 检索范围内未发现 --checked "$(printf 'a\tb')"
    check_eq "K1 cover 的 --checked 带制表符是拒绝" 1 "$CR_RC"
    cr risk "$RUN" cover --category correlation --state 检索范围内未发现 --checked "DefiLlama"
    check_eq "K1 有脚本行的类别（相关性）再用 cover 登记是拒绝" 1 "$CR_RC"
    cr risk "$RUN" cover --category liquidity --state 源不可用 --checked "CoinGecko"
    check_eq "K1 有脚本行的类别（流动性）再用 cover 登记是拒绝" 1 "$CR_RC"
    check_eq "K1 被拒的登记一行都没写、账本不变" "$sig0" "$(seal_of "$f")"
    check_eq "K1 被拒的登记没有建 risks.tsv" "" "$(ls "$f/risks.tsv" 2>/dev/null)"
    cr thesis "$RUN" drop --thesis t01 --reason "给风险的拒绝用例用"
    check_eq "K1 撤回第一条论点退出 0" 0 "$CR_RC"
    sig1="$(seal_of "$f")"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis t01
    check_eq "K1 发现点名已撤回的论点是拒绝" 1 "$CR_RC"
    cr risk "$RUN" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,t01"
    check_eq "K1 论点清单里混着已撤回的论点是拒绝" 1 "$CR_RC"
    check_eq "K1 那时账本不变" "$sig1" "$(seal_of "$f")"
    # the first write brings the script rows
    cr risk "$RUN" add --category contracts --text "发现：合约与托管" --source "https://docs.example/audit" --severity high --thesis t02
    check_eq "K1 登记合约与托管的发现退出 0" 0 "$CR_RC"
    check_eq "K1 登记发现打印已登记" "已登记 contracts" "$(last_line "$CR_OUT")"
    check_eq "K1 第一次写入之后相关性、流动性各有一条脚本行" "1 1" "$(script_row "$f" correlation | grep -c .) $(script_row "$f" liquidity | grep -c .)"
    row="$(script_row "$f" correlation)"
    check_eq "K1 相关性脚本行的状态是有记录" "有记录" "$(printf '%s\n' "$row" | cut -f2)"
    check_has "K1 相关性脚本行的说明点名 beta_90d" "beta_90d" "$(printf '%s\n' "$row" | cut -f3)"
    check_has "K1 相关性脚本行的说明点名 corr_90d" "corr_90d" "$(printf '%s\n' "$row" | cut -f3)"
    check_re "K1 相关性脚本行的来源是事实 key" '^facts:beta_90d' "$(printf '%s\n' "$row" | cut -f4)"
    check_eq "K1 相关性脚本行不带严重度与论点" "- -" "$(printf '%s\n' "$row" | cut -f5,6 | tr '\t' ' ')"
    row="$(script_row "$f" liquidity)"
    check_has "K1 流动性脚本行只写覆盖了成交额（点名 volume_24h）" "volume_24h" "$(printf '%s\n' "$row" | cut -f3)"
    check_has "K1 流动性脚本行写明盘口深度没有查" "盘口深度" "$(printf '%s\n' "$row" | cut -f3)"
    check_has "K1 流动性脚本行写明零成交时段没有查" "零成交" "$(printf '%s\n' "$row" | cut -f3)"
    check_eq "K1 合约与托管的发现照登记的样子入账" "contracts${tab}有记录${tab}发现：合约与托管${tab}https://docs.example/audit${tab}high${tab}t02" "$(rcat "$f" contracts | awk -F'\t' '$5 != "-"' | head -n 1 | cut -f1-6)"
    for c in regulatory concentration unlocks dependency correlation liquidity; do finding "$c"; done
    check_eq "K1 多次写入之后脚本行仍各只有一行" "1 1" "$(script_row "$f" correlation | grep -c .) $(script_row "$f" liquidity | grep -c .)"
    check_eq "K1 七类各有一条发现" "1 1 1 1 1 1 1" "$(for c in $CATS; do rcat "$f" "$c" | awk -F'\t' '$5 != "-"' | grep -c .; done | paste -sd' ' -)"
    check_risks "K1" "$f"
    cr risk "$RUN"
    check_eq "K1 七类都有发现时 risk 列表退出 0" 0 "$CR_RC"
    check_cover "K1 七类都有发现时" "$f" "$CR_OUT"
    check_eq "K1 七类都是 有记录" "有记录 有记录 有记录 有记录 有记录 有记录 有记录" "$(cover_table "$CR_OUT" | cut -f2 | paste -sd' ' -)"
    sig0="$(seal_of "$f")"
    cr risk "$RUN" --done
    check_eq "K1 七类各有发现时闸门退出 0" 0 "$CR_RC"
    check_has "K1 打印风险完成" "风险完成" "$CR_OUT"
    check_re "K1 完成时数出三种状态的类数" '^覆盖: 有记录 7 类，检索范围内未发现 0 类，源不可用 0 类$' "$CR_OUT"
    check_eq "K1 state 记着风险阶段完成" "done" "$(srow "$f" risk)"
    check_nore "K1 过闸写入之后封条重算了（与过闸前不同）" "^$sig0\$" "$(seal_of "$f")"
    cr facts "$RUN"
    check_eq "K1 过闸之后 facts 仍退出 0（新封条对得上）" 0 "$CR_RC"
    risk_stop "K1"
    sig0="$(seal_of "$f")"
    cr risk "$RUN" add --category regulatory --text "事后再登记" --source "https://docs.example/x" --severity low --thesis t02
    check_eq "K1 风险完成后登记发现退出 3" 3 "$CR_RC"
    cr risk "$RUN" cover --category regulatory --state 源不可用 --checked "事后改的"
    check_eq "K1 风险完成后登记覆盖行退出 3" 3 "$CR_RC"
    cr risk "$RUN" --done
    check_eq "K1 风险完成后再过闸门退出 3" 3 "$CR_RC"
    check_eq "K1 风险完成后账本没有被改写" "$sig0" "$(seal_of "$f")"
    K1_RUN="$RUN"
}

k2_mixed() {
    local f
    SCN=K2
    to_risk_gate "$WORK/home/k2" ok || return 0
    f="$R_F"
    cr thesis "$RUN" add --text "$TH2" --claims c01
    finding contracts
    finding regulatory
    finding concentration
    covering unlocks 检索范围内未发现 "代币经济学文档、官方公告"
    covering dependency 源不可用 "DefiLlama 的排放接口要付费计划"
    check_eq "K2 覆盖行照登记的样子入账" "unlocks${TAB}检索范围内未发现${TAB}查过：代币经济学文档、官方公告${TAB}-${TAB}-${TAB}-" "$(rcat "$f" unlocks | head -n 1 | cut -f1-6)"
    cr risk "$RUN"
    check_cover "K2 三类有发现、两类有覆盖行、两类有脚本行" "$f" "$CR_OUT"
    check_eq "K2 覆盖表的状态" "有记录 有记录 有记录 检索范围内未发现 有记录 源不可用 有记录" "$(for c in $CATS; do cover_table "$CR_OUT" | awk -F'\t' -v c="$c" '$1 == c { print $2; exit }'; done | paste -sd' ' -)"
    cr risk "$RUN" --done
    check_eq "K2 七类都有着落时闸门退出 0" 0 "$CR_RC"
    check_re "K2 完成时数出三种状态的类数" '^覆盖: 有记录 5 类，检索范围内未发现 1 类，源不可用 1 类$' "$CR_OUT"
    check_risks "K2" "$f"
    risk_stop "K2"
}

k3_one_left() {
    local f sig c
    SCN=K3
    to_risk_gate "$WORK/home/k3" ok || return 0
    f="$R_F"
    cr thesis "$RUN" add --text "$TH2" --claims c01
    finding contracts
    finding regulatory
    finding concentration
    covering dependency 源不可用 "DefiLlama 的排放接口要付费计划"
    sig="$(seal_of "$f")"
    cr risk "$RUN" --done
    check_eq "K3 留着解锁与通胀没着落时闸门退出 3" 3 "$CR_RC"
    check_has "K3 闸门点名解锁与通胀" "unlocks" "$CR_OUT"
    check_has "K3 闸门给出 cover 命令" "risk $RUN cover --category unlocks" "$CR_OUT"
    for c in contracts regulatory concentration dependency; do check_nore "K3 闸门不再点名已有发现的 $c" "$c" "$CR_OUT"; done
    check_eq "K3 闸门拒绝时账本不变" "$sig" "$(seal_of "$f")"
    covering unlocks 检索范围内未发现 "代币经济学文档、官方公告"
    cr risk "$RUN" --done
    check_eq "K3 补上最后一类之后闸门退出 0" 0 "$CR_RC"
    check_risks "K3" "$f"
}

k4_short_history() {
    local f
    SCN=K4
    to_risk_gate "$WORK/home/k4" short || return 0
    f="$R_F"
    check_eq "K4 夹具里 beta 是 n.d." "n.d." "$(ff "$f" beta_90d 2)"
    cr thesis "$RUN" add --text "$TH2" --claims c01
    finding regulatory
    check_eq "K4 beta 是 n.d. 时相关性没有脚本行" 0 "$(script_row "$f" correlation | grep -c .)"
    check_eq "K4 流动性仍有脚本行" 1 "$(script_row "$f" liquidity | grep -c .)"
    cr risk "$RUN"
    check_eq "K4 相关性是未覆盖" "未覆盖" "$(cover_table "$CR_OUT" | awk -F'\t' '$1 == "correlation" { print $2; exit }')"
    covering correlation 检索范围内未发现 "90 天的日线不够 60 对收益，历史不足"
    finding contracts
    finding concentration
    covering unlocks 检索范围内未发现 "代币经济学文档、官方公告"
    covering dependency 源不可用 "DefiLlama 的排放接口要付费计划"
    cr risk "$RUN" --done
    check_eq "K4 补齐之后闸门退出 0" 0 "$CR_RC"
    check_risks "K4" "$f"
}

k5_sources() {
    local f home="$WORK/home/k1"
    SCN=K5
    if [[ -z "$K1_RUN" ]]; then notok "K5 来源表" "K1 left no finished run to read"; return 0; fi
    use_home4 "$home" ok ok ok
    RUN="$K1_RUN"; f="$home/$RUN"
    check_sources "K5" "$f"
    check_eq "K5 有 DefiLlama 的 TVL 端点这一行" "一手|DefiLlama|/tvl/hyperliquid" "$(awk -F'\t' '$4 == "/tvl/hyperliquid" { print $2 "|" $3 "|" $4; exit }' "$f/sources.tsv")"
    check_eq "K5 有 CoinGecko 的现价端点这一行" "一手|CoinGecko|/api/v3/simple/price" "$(awk -F'\t' '$4 == "/api/v3/simple/price" { print $2 "|" $3 "|" $4; exit }' "$f/sources.tsv")"
    check_eq "K5 有同业的 CoinGecko 市值端点这一行" "1" "$(awk -F'\t' '$3 == "CoinGecko" && $4 ~ /coins\/markets/ { n++ } END { print n + 0 }' "$f/sources.tsv")"
    check_eq "K5 主张的来源记成二手、带它的网址" "二手|-|https://docs.example/hip|https://docs.example/hip" "$(awk -F'\t' '$4 == "https://docs.example/hip" { print $2 "|" $3 "|" $4 "|" $7; exit }' "$f/sources.tsv")"
    cr claim "$RUN" add --topic inflation --text "另一条主张，同一个来源" --source "https://docs.example/hip"
    check_eq "K5 登记同来源的第二条主张退出 0" 0 "$CR_RC"
    check_eq "K5 同一个来源重复登记只有一行" 1 "$(awk -F'\t' '$4 == "https://docs.example/hip" { n++ } END { print n + 0 }' "$f/sources.tsv")"
    check_sources "K5 重复登记之后" "$f"
    cr sources "$RUN"
    check_eq "K5 sources 退出 0" 0 "$CR_RC"
    check_eq "K5 sources 原样打印来源表" "$(cat "$f/sources.tsv")" "$CR_OUT"
    # with DefiLlama down: the n.d. rows leave no source row
    use_home3 "$WORK/home/k5b" ok ok ok
    use_home "$WORK/home/k5b" ok apillama
    REG_TXT="$WORK/reg_k5b.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/k5b/$RUN"
    check_eq "K5 DefiLlama 宕掉时 TVL 记 n.d." "n.d." "$(ff "$f" tvl 2)"
    check_sources "K5 DefiLlama 宕掉时" "$f"
    check_eq "K5 n.d. 的行没有来源行" "" "$(awk -F'\t' '$4 ~ /^\/(tvl|summary\/fees)\// { print $1 }' "$f/sources.tsv" | paste -sd, -)"
    check_eq "K5 有值的行仍有来源行" 1 "$(awk -F'\t' '$4 == "/api/v3/simple/price" { n++ } END { print n + 0 }' "$f/sources.tsv")"
}

k6_tamper() {
    local dir f orig="$WORK/tamper5_orig"
    RUN="${K1_RUN:-}"
    dir="$WORK/home/k1/$RUN"
    if [[ -z "$K1_RUN" || ! -d "$dir" ]]; then notok "K6 改风险表一个字节后退出 12" "K1 left no finished run to tamper with"; return 0; fi
    SCN=K6
    use_home4 "$WORK/home/k1" ok ok ok
    f="$dir/risks.tsv"
    if [[ ! -s "$f" ]]; then notok "K6 改风险表一个字节后退出 12" "missing or empty: $f"; return 0; fi
    cr facts "$RUN"; check_eq "K6 改之前 facts 退出 0" 0 "$CR_RC"
    cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$f"
    cr risk "$RUN" add --category regulatory --text "往被改过的账本里写" --source "https://docs.example/x" --severity low --thesis t02
    check_eq "K6 改 risks.tsv 一个字节后 risk add 退出 12" 12 "$CR_RC"
    check_re "K6 改 risks.tsv 一个字节后 risk add 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr risk "$RUN"
    check_eq "K6 改 risks.tsv 一个字节后 risk 列表退出 12" 12 "$CR_RC"
    cr next "$RUN"
    check_eq "K6 改 risks.tsv 一个字节后 next 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    f="$dir/sources.tsv"
    if [[ ! -s "$f" ]]; then notok "K6 改来源表一个字节后退出 12" "missing or empty: $f"; return 0; fi
    cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$f"
    cr sources "$RUN"
    check_eq "K6 改 sources.tsv 一个字节后 sources 退出 12" 12 "$CR_RC"
    check_re "K6 改 sources.tsv 一个字节后 sources 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr next "$RUN"
    check_eq "K6 改 sources.tsv 一个字节后 next 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    cr facts "$RUN"; check_eq "K6 恢复之后 facts 又退出 0" 0 "$CR_RC"
}

k7_rest() {
    local skill text out rc
    SCN=K7
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "K7 SKILL.md 写明了风险阶段怎么走" "missing: $skill"; else
        text="$(cat "$skill")"
        closure="$(closure_text "$skill")"
        check_re "K7 闭包写了登记风险发现的命令" 'crypto_research_ctl\.sh risk |`risk[` ]' "$closure"
        check_re "K7 闭包写了来源表命令" 'crypto_research_ctl\.sh sources |`sources[` ]' "$closure"
        check_nore "K7 SKILL.md 阶段表里风险这一行不再是未实现" '^\|[^|]*风险[^|]*\|.*未实现' "$text"
        check_re "K7 SKILL.md 阶段表里仍有风险这一行" '^\|[^|]*风险' "$text"
        check_re "K7 闭包写了风险完成这个停点" '风险完成' "$closure"
        check_has "K7 SKILL.md 写了风险闸门不代写" "不代写" "$text"
        check_re "K7 SKILL.md 仍写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "K7 SKILL.md 仍写了联网冒烟命令" '冒烟' "$text"
        check_re "K7 SKILL.md 仍写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
    fi
    text="$(cat "$CR_ROOT/references/risk.md" 2>/dev/null)"
    check_re "K7 references/risk.md 写了七个类别" 'contracts.*correlation|相关性' "$text"
    check_re "K7 references/risk.md 写了严重度按对论点的影响定" '论点' "$text"
    check_re "K7 references/risk.md 写了查过什么才写覆盖行" '查过' "$text"
    text="$(cat "$CR_ROOT/references/ledger.md" 2>/dev/null)"
    check_has "K7 references/ledger.md 写了 risks.tsv" "risks.tsv" "$text"
    check_has "K7 references/ledger.md 写了 sources.tsv" "sources.tsv" "$text"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "K7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）"
    else
        notok "K7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    cr version
    check_eq "K7 version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R5_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r5_risk.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
build_kit4
if [[ "${1:-}" == --selftest ]]; then
    selftest5
else
    k1_main
    k2_mixed
    k3_one_left
    k4_short_history
    k5_sources
    k6_tamper
    k7_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
