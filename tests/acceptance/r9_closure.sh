#!/usr/bin/env bash
# tests/acceptance/r9_closure.sh — the acceptance probe of roadmap stage R9 (边界与空转守卫).
#   bash tests/acceptance/r9_closure.sh              run from any directory
#   bash tests/acceptance/r9_closure.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 to R6 probes read-only (CR_R6_LIB=1) and with them the walk through the thesis gate. This file adds:
#   - throw-away test trees: tests/run.sh of the repository with case files written here (no assertion, one name on
#     two assertions, a well-formed case, a failing case) and tests/run_acceptance.sh with probe files written here
#   - a digest over every file of a run directory: equal digests mean a refused command wrote nothing
#   - floors_of: the floor table of a run_acceptance.sh, read by sourcing it in a subshell (its main does not run)
# Scenarios:
#   G1 runner guards     tests/run.sh fails a case that ran no assertion and a case that names two assertions alike; a
#                        well-formed case still passes and reports its count, a failing case still fails
#   G2 floors            tests/run_acceptance.sh fails a probe below its floor, one without the summary line, one with
#                        a failed assertion and exit 0, one without a floor; every registered probe has a floor
#   G3 frozen ledger     after 论点完成 market and fundamentals (script part, --llama, --done) exit 3 with the GATE line
#                        and write nothing; a hand-edited ledger is still caught first (exit 12); claim add still writes
#   G4 the tried path    with both daily-series sources down the closes row names the paths actually requested and its
#                        reason carries each one; the coins-endpoint rows keep their template
#   G5 rest              tests/run.sh, tests/run_acceptance.sh, references/ledger.md and SKILL.md state the rules
shopt -s nullglob
export LC_ALL=C
# CR_R6_LIB=1 makes the R6 probe (and through it the earlier ones) define its functions and stop before its scenarios
# shellcheck source=r6_report.sh
CR_R6_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r6_report.sh"
unset CR_R6_LIB

# ---------------------------------------------------------------- this stage's own machinery

G3_DIR=""; G3_BEFORE=""
PROBES=(r1_pipeline.sh r2_fundamentals.sh r3_thesis.sh r4_valuation.sh r5_risk.sh r6_report.sh r7_skill_closure.sh r8_smoke.sh r9_closure.sh)
BODY_ZERO=':'
BODY_DUP='cr_eq "same name" 1 1; cr_eq "in between" 2 2; cr_eq "same name" 1 1' # the two are not next to each other
BODY_GOOD='cr_eq "one" 1 1; cr_eq "two" 2 2'
BODY_FAIL='cr_eq "three" 1 2'

runner_tree() { # <dir> <name=body>...: tests/run.sh and tests/lib.sh of the repository with only the case files given here
    local d="$1" kv; shift
    mkdir -p "$d/tests/cases" || return 1
    cp "$CR_ROOT/tests/run.sh" "$CR_ROOT/tests/lib.sh" "$d/tests/" || return 1
    for kv in "$@"; do printf '%s\n' "${kv#*=}" > "$d/tests/cases/${kv%%=*}.sh"; done
}
acc_tree() { # <dir> <name=body>...: tests/run_acceptance.sh of the repository with only the probe files given here
    local d="$1" kv; shift
    mkdir -p "$d/tests/acceptance" || return 1
    cp "$CR_ROOT/tests/run_acceptance.sh" "$d/tests/" || return 1
    for kv in "$@"; do printf '%s\n' "${kv#*=}" > "$d/tests/acceptance/${kv%%=*}"; done
}
fake_probe() { # <assertions> <failed> [no-summary]: the body of a stand-in probe — ok and not ok lines, then its summary
    local n="$1" f="$2" tail
    tail="$(printf 'echo "# %s assertions, %s failed"\n' "$n" "$f")"
    [[ "${3:-}" == no-summary ]] && tail=""
    printf 'for ((i = 1; i <= %s; i++)); do if ((i <= %s)); then echo "not ok $i - stand-in assertion"; else echo "ok $i - stand-in assertion"; fi; done\n%s\nexit 0\n' \
        "$n" "$f" "$tail"
}
floors_of() { # <run_acceptance.sh> <probe names...> -> "<name> <floor>" a line each (empty when the file has no table).
              # Only the text of the floor_of function goes into the subshell: sourcing the whole runner would run
              # every probe in it — before this stage that runner has no guard against it
    local f="$1" n
    shift
    (
        # shellcheck disable=SC2046
        eval "$(sed -n '/^floor_of() {/,/^}/p' "$f")"
        for n in "$@"; do printf '%s %s\n' "$n" "$(floor_of "$n" 2>/dev/null)"; done
    )
}
digest_of() { # <dir>: one checksum over every file below the directory, names included
    find "$1" -type f | LC_ALL=C sort | while IFS= read -r f; do
        printf '%s\t%s\n' "${f#"$1"/}" "$(sha256_of "$f")"
    done | perl -MDigest::SHA -e 'local $/; my $t = <STDIN> // ""; print Digest::SHA::sha256_hex($t)'
}
frozen_refusal() { # <label> <entry arguments...>: after 论点完成 the command exits 3 with its GATE line and writes nothing
    local label="$1"; shift
    cr "$@"
    check_eq "G3 论点完成后 $label 退出 3" 3 "$CR_RC"
    check_re "G3 论点完成后 $label 打印 GATE 行" '^GATE: 论点阶段已完成' "$CR_OUT"
    check_eq "G3 论点完成后 $label 之后运行目录逐字节没变" "$G3_BEFORE" "$(digest_of "$G3_DIR")"
}

# ---------------------------------------------------------------- this probe's own machinery must be right

selftest9() {
    local d out rc a b f
    d="$WORK/self-runner"
    if runner_tree "$d" "c_good=$BODY_GOOD" "c_zero=$BODY_ZERO" "c_dup=$BODY_DUP"; then ok "自检：临时测试树建得出来"
    else notok "自检：临时测试树建得出来" "cannot build: $d"; fi
    out="$(cd "$d" && CR_ROOT="$d" CR_CASE=selftest bash -c '. tests/lib.sh; . tests/cases/c_dup.sh' 2>&1)"
    check_eq "自检：重名夹具真的产出两条同名的 ok 行" "2" "$(printf '%s\n' "$out" | /usr/bin/grep -cx 'ok   same name')"
    out="$(cd "$d" && CR_ROOT="$d" CR_CASE=selftest bash -c '. tests/lib.sh; . tests/cases/c_zero.sh' 2>&1)"
    check_eq "自检：零断言夹具真的一条断言都不产出" "0" "$(printf '%s\n' "$out" | /usr/bin/grep -c '^ok   ')"
    out="$(cd "$d" && CR_ROOT="$d" CR_CASE=selftest bash -c '. tests/lib.sh; . tests/cases/c_good.sh' 2>&1)"
    check_eq "自检：合规夹具产出两条不同名的 ok 行" "2" "$(printf '%s\n' "$out" | /usr/bin/grep -c '^ok   ')"
    # the failing fixture gets a tree of its own, the way the scenario builds it
    d="$WORK/self-fail"
    runner_tree "$d" "c_fail=$BODY_FAIL" >/dev/null
    out="$(cd "$d" && CR_ROOT="$d" CR_CASE=selftest bash -c '. tests/lib.sh; . tests/cases/c_fail.sh' 2>&1)"; rc=$?
    check_eq "自检：失败夹具自己以非 0 结束" 1 "$rc"

    d="$WORK/self-acc"
    acc_tree "$d" "r7_skill_closure.sh=$(fake_probe 70 0)" "r3_thesis.sh=$(fake_probe 6 1)" "r2_fundamentals.sh=$(fake_probe 4 0 no-summary)"
    out="$(bash "$d/tests/acceptance/r7_skill_closure.sh" 2>&1)"; rc=$?
    check_eq "自检：替身探针自己退出 0" 0 "$rc"
    check_eq "自检：替身探针的末行是统计行" "# 70 assertions, 0 failed" "$(last_line "$out")"
    check_eq "自检：替身探针打印 70 条 ok" "70" "$(printf '%s\n' "$out" | /usr/bin/grep -c '^ok ')"
    out="$(bash "$d/tests/acceptance/r3_thesis.sh" 2>&1)"
    check_eq "自检：带失败的替身探针末行写明失败数" "# 6 assertions, 1 failed" "$(last_line "$out")"
    check_eq "自检：带失败的替身探针有 1 条 not ok、5 条 ok" "1 5" "$(printf '%s\n' "$out" | /usr/bin/grep -c '^not ok ') $(printf '%s\n' "$out" | /usr/bin/grep -c '^ok ')"
    out="$(bash "$d/tests/acceptance/r2_fundamentals.sh" 2>&1)"
    check_eq "自检：不打印统计行的替身探针末行是一条 ok" "ok 4 - stand-in assertion" "$(last_line "$out")"

    f="$WORK/self-floors.sh"
    printf '%s\n' 'floor_of() {' '    case "$1" in a.sh) echo 300 ;; b.sh) echo 0 ;; *) echo 0 ;; esac;' '}' > "$f"
    check_eq "自检：下限读数一行一支、未登记读作 0" "$(printf 'a.sh 300\nb.sh 0\nc.sh 0')" "$(floors_of "$f" a.sh b.sh c.sh)"
    : > "$WORK/self-empty.sh"
    check_eq "自检：没有下限表的文件读出空下限" "$(printf 'a.sh \nb.sh ')" "$(floors_of "$WORK/self-empty.sh" a.sh b.sh 2>/dev/null)"

    d="$WORK/self-digest"; mkdir -p "$d/sub"
    printf 'alpha\n' > "$d/a.tsv"; printf 'beta\n' > "$d/sub/b.tsv"
    a="$(digest_of "$d")"; b="$(digest_of "$d")"
    check_eq "自检：目录摘要可重复" "$a" "$b"
    printf 'beta \n' > "$d/sub/b.tsv"; b="$(digest_of "$d")"
    if [[ "$a" != "$b" ]]; then ok "自检：改一个字节摘要就变"; else notok "自检：改一个字节摘要就变" "digest unchanged: $a"; fi
    a="$b"; mv "$d/sub/b.tsv" "$d/sub/c.tsv"; b="$(digest_of "$d")"
    if [[ "$a" != "$b" ]]; then ok "自检：改文件名摘要就变"; else notok "自检：改文件名摘要就变" "digest unchanged: $a"; fi
    a="$b"; touch "$d/a.tsv"; b="$(digest_of "$d")"
    check_eq "自检：只改修改时间摘要不变" "$a" "$b"

    d="$WORK/self-facts"; mkdir -p "$d"
    {
        printf 'price\t55\tUSD\t测算\t-\t2026-12-09T00:00:00Z\t2026-12-09T00:00:00Z\tinputs: x\n'
        printf 'closes\tn.d.\t点\tBinance,CoinGecko\t/api/v3/klines,/api/v3/coins/hyperliquid/market_chart\t2026-12-09T00:00:00Z\t2026-12-09T00:00:00Z\tBinance /api/v3/klines：源不可用（桩）；CoinGecko /api/v3/coins/hyperliquid/market_chart：源不可用（桩）\n'
        printf 'max_supply\tn.d.\t枚\tCoinGecko\t/api/v3/coins/{id}\t2026-12-09T00:00:00Z\t2026-12-09T00:00:00Z\t检索范围内未发现（响应无 max_supply）\n'
    } > "$d/facts.tsv"
    check_eq "自检：ff 读到值列" "n.d." "$(ff "$d" closes 2)"
    check_eq "自检：ff 读到端点列" "/api/v3/klines,/api/v3/coins/hyperliquid/market_chart" "$(ff "$d" closes 5)"
    check_eq "自检：ff 读到理由列" "Binance /api/v3/klines：源不可用（桩）；CoinGecko /api/v3/coins/hyperliquid/market_chart：源不可用（桩）" "$(ff "$d" closes 8)"
    check_eq "自检：ff 读到模板写法的端点列" "/api/v3/coins/{id}" "$(ff "$d" max_supply 5)"
}

# ---------------------------------------------------------------- scenarios

g1_runner_guards() {
    local d out rc
    SCN=G1
    d="$WORK/g1-zero"
    if ! runner_tree "$d" "c_zero=$BODY_ZERO"; then notok "G1 零断言的用例判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run.sh" 2>&1)"; rc=$?
    check_eq "G1 零断言的用例判失败（退出码 1）" 1 "$rc"
    check_re "G1 输出点名零断言" '^FAIL c_zero \(no assertion ran\)$' "$out"
    check_nore "G1 零断言的用例没有 pass 行" '^pass ' "$out"

    d="$WORK/g1-dup"
    if ! runner_tree "$d" "c_dup=$BODY_DUP"; then notok "G1 重名的用例判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run.sh" 2>&1)"; rc=$?
    check_eq "G1 一个断言名压在两条断言上的用例判失败（退出码 1）" 1 "$rc"
    check_re "G1 输出点名重名的那个断言名" '^FAIL c_dup \(one assertion name on two assertions: same name\)$' "$out"
    check_nore "G1 重名的用例没有 pass 行" '^pass ' "$out"

    d="$WORK/g1-mixed"
    if ! runner_tree "$d" "c_good=$BODY_GOOD" "c_fail=$BODY_FAIL"; then notok "G1 合规用例照常通过" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run.sh" 2>&1)"; rc=$?
    check_re "G1 两条不同名断言的用例照常通过并报出断言数" '^pass c_good \(2 assertions\)$' "$out"
    check_re "G1 有断言失败的用例照常失败" '^FAIL c_fail$' "$out"
    check_eq "G1 有用例失败时退出码是 1" 1 "$rc"

    d="$WORK/g1-good"
    if ! runner_tree "$d" "c_good=$BODY_GOOD"; then notok "G1 只有合规用例时退出 0" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run.sh" 2>&1)"; rc=$?
    check_eq "G1 只有合规用例时退出 0" 0 "$rc"
    check_re "G1 只有合规用例时报 all tests passed" '^all tests passed$' "$out"
}

g2_floors() {
    local d out rc n
    SCN=G2
    d="$WORK/g2-short"
    if ! acc_tree "$d" "r1_pipeline.sh=$(fake_probe 1 0)"; then notok "G2 断言数低于下限的探针判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 断言数低于下限的探针判失败（退出码 1）" 1 "$rc"
    check_re "G2 输出写明低于下限" '^FAIL r1_pipeline\.sh: ran 1 assertions, below its floor of 300$' "$out"

    d="$WORK/g2-only-summary"
    if ! acc_tree "$d" "r6_report.sh=$(fake_probe 0 0)"; then notok "G2 只打印统计行的探针判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 只打印「# 0 assertions, 0 failed」的探针判失败（退出码 1）" 1 "$rc"
    check_re "G2 输出写明它一条断言都没跑" '^FAIL r6_report\.sh: ran 0 assertions, below its floor of 300$' "$out"

    d="$WORK/g2-nosummary"
    if ! acc_tree "$d" "r2_fundamentals.sh=$(fake_probe 4 0 no-summary)"; then notok "G2 没打印统计行的探针判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 没打印统计行的探针判失败（退出码 1）" 1 "$rc"
    check_re "G2 输出写明末行不是统计行" '^FAIL r2_fundamentals\.sh: its last line is not the summary' "$out"

    d="$WORK/g2-failed"
    if ! acc_tree "$d" "r3_thesis.sh=$(fake_probe 6 1)"; then notok "G2 有失败却退出 0 的探针判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 有失败却退出 0 的探针判失败（退出码 1）" 1 "$rc"
    check_re "G2 输出写明带着失败数" '^FAIL r3_thesis\.sh \(1 failed assertions with exit 0\)$' "$out"

    d="$WORK/g2-unregistered"
    if ! acc_tree "$d" "r99_unregistered.sh=$(fake_probe 50 0)"; then notok "G2 没登记下限的探针判失败" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 没登记下限的探针判失败（退出码 1）" 1 "$rc"
    check_re "G2 输出写明没登记下限" '^FAIL r99_unregistered\.sh: no floor registered for its assertion count' "$out"

    d="$WORK/g2-pass"
    if ! acc_tree "$d" "r7_skill_closure.sh=$(fake_probe 70 0)"; then notok "G2 达到下限的探针照常通过" "cannot build: $d"; return 0; fi
    out="$(bash "$d/tests/run_acceptance.sh" 2>&1)"; rc=$?
    check_eq "G2 达到下限的探针照常通过（退出码 0）" 0 "$rc"
    check_re "G2 达到下限的探针打印它的 ok 行" '^ok r7_skill_closure\.sh$' "$out"

    out="$(floors_of "$CR_ROOT/tests/run_acceptance.sh" "${PROBES[@]}")"
    check_eq "G2 九支探针各有大于 0 的下限" "9" "$(printf '%s\n' "$out" | /usr/bin/grep -cE ' [1-9][0-9]*$')"
    check_eq "G2 下限表读出来一行一支探针" "9" "$(printf '%s\n' "$out" | /usr/bin/grep -c .)"
    # the count each probe printed when its floor was registered; a floor above it would fail every make verify
    local pair probe ran floor
    for pair in "r1_pipeline.sh 378" "r2_fundamentals.sh 247" "r3_thesis.sh 323" "r4_valuation.sh 1668" \
                "r5_risk.sh 445" "r6_report.sh 390" "r7_skill_closure.sh 89" "r8_smoke.sh 53"; do
        read -r probe ran <<< "$pair"
        floor="$(floors_of "$CR_ROOT/tests/run_acceptance.sh" "$probe" | awk '{print $2}')"
        if [[ "$floor" =~ ^[1-9][0-9]*$ ]] && [[ "$floor" -le "$ran" ]]; then
            ok "G2 $probe 的下限 $floor 不高于它登记时实跑的 $ran 条"
        else
            notok "G2 $probe 的下限不高于它登记时实跑的 $ran 条" "floor read: '$floor'"
        fi
    done
}

g3_frozen() {
    local dir f orig
    SCN=G3
    use_home4 "$WORK/home/g3" ok ok ok
    REG_TXT="$WORK/reg_${SCN}.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 1
    to_fundamentals_done || return 1
    cr market "$RUN"
    check_eq "G3 论点完成之前 market 仍退出 0" 0 "$CR_RC"
    cr fundamentals "$RUN"
    check_eq "G3 论点完成之前 fundamentals 脚本部分仍退出 0" 0 "$CR_RC"
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama.com/protocol/hyperliquid 的地址栏"
    check_eq "G3 论点完成之前 fundamentals --llama 登记仍退出 0" 0 "$CR_RC"
    to_thesis_done || return 1 # its fund_gate is fundamentals --done before 论点完成: still 0
    dir="$WORK/home/g3/$RUN"
    check_eq "G3 走到论点完成后 state 里 thesis 是 done" "done" "$(srow "$dir" thesis)"
    G3_DIR="$dir"; G3_BEFORE="$(digest_of "$dir")"
    local slug
    slug="$(tcol "$dir/scope.tsv" llama_slug)"

    frozen_refusal "market" market "$RUN"
    frozen_refusal "fundamentals 脚本部分" fundamentals "$RUN"
    frozen_refusal "fundamentals 的 --llama 登记" fundamentals "$RUN" --llama another-protocol --basis "defillama.com/protocol/another-protocol 的地址栏"
    frozen_refusal "fundamentals --done" fundamentals "$RUN" --done
    check_eq "G3 被拒的 --llama 没有改 scope.tsv 的协议标识" "$slug" "$(tcol "$dir/scope.tsv" llama_slug)"
    do_next
    check_eq "G3 被拒之后 next 照常退出 0" 0 "$?"
    check_re "G3 被拒之后 next 仍给估值" '^NEXT: bash scripts/crypto_research_ctl\.sh valuation ' "$NEXT_LAST"

    # the seal comes first: a hand-edited ledger is refused before any stage gate is looked at
    f="$dir/facts.tsv"; orig="$WORK/g3_facts.tsv"; cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "k" ? "x" : "k")' "$f"
    cr market "$RUN"
    check_eq "G3 账本被手改后 market 先验封条：退出 12" 12 "$CR_RC"
    check_re "G3 账本被手改后 market 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr fundamentals "$RUN" --done
    check_eq "G3 账本被手改后 fundamentals --done 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    cr market "$RUN"
    check_eq "G3 恢复之后 market 仍是退出 3" 3 "$CR_RC"

    # the analyst's own registration is not a stage write
    local last want
    last="$(tail -n 1 "$dir/claims.tsv" | cut -f1)"
    want="$(printf 'c%02d' "$((10#${last#c} + 1))")"
    cr claim "$RUN" add --topic unlocks --text "2027 年 11 月团队与早期投资人份额解锁" --source "https://docs.example/unlocks" --date 2027-11
    check_eq "G3 论点完成后 claim add 仍退出 0" 0 "$CR_RC"
    check_eq "G3 claim add 打印下一个编号 $want" "$want" "$(last_line "$CR_OUT")"
    cr claim "$RUN" list
    check_eq "G3 论点完成后 claim list 仍退出 0" 0 "$CR_RC"
    check_re "G3 claim list 列出刚登记的主张" '团队与早期投资人份额解锁' "$CR_OUT"
    if [[ "$(digest_of "$dir")" != "$G3_BEFORE" ]]; then ok "G3 claim add 确实写了账本（运行目录变了）"
    else notok "G3 claim add 确实写了账本（运行目录变了）" "digest unchanged"; fi
    cr market "$RUN"
    check_eq "G3 登记主张之后 market 仍是退出 3" 3 "$CR_RC"
}

g4_tried_path() {
    local dir note
    SCN=G4
    use_home "$WORK/home/g4" ok "klines chart"
    export CRYPTO_RESEARCH_FETCH="bash $WORK/stub.sh" # a later stage's home may have pointed the entry at its own stub
    do_init "HYPE 日线取不到时账本怎么写" HYPE || return 1
    dir="$WORK/home/g4/$RUN"
    do_next
    check_eq "G4 next 先给范围" 0 "$?"
    do_cmd
    check_eq "G4 范围退出 0" 0 "$CMD_RC"
    do_next
    check_re "G4 next 再给行情" '^NEXT: bash scripts/crypto_research_ctl\.sh market ' \
        "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1)"
    CMD_OUT="$( cd "$CR_ROOT" && eval "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1 | sed 's/^NEXT: //')" 2>&1 )"; CMD_RC=$?
    check_eq "G4 日线两个来源都取不到时行情仍退出 0（现价有记录）" 0 "$CMD_RC"
    check_re "G4 行情阶段仍写明「行情完成」" '行情完成' "$CMD_OUT"
    check_eq "G4 closes 是 n.d." "n.d." "$(ff "$dir" closes 2)"
    check_eq "G4 closes 的端点列仍是模板写法" "/api/v3/klines,/api/v3/coins/{id}/market_chart" "$(ff "$dir" closes 5)"
    check_re "G4 closes 的理由按顺序列出实际请求的两个路径" '^Binance /api/v3/klines：.+；CoinGecko /api/v3/coins/hyperliquid/market_chart：.+' "$(ff "$dir" closes 8)"
    note="$(ff "$dir" closes 8)"
    check_has "G4 closes 的理由写了 Binance 的实际路径" "Binance /api/v3/klines：" "$note"
    check_has "G4 closes 的理由写了 CoinGecko 的实际路径" "CoinGecko /api/v3/coins/hyperliquid/market_chart：" "$note"
    check_re "G4 closes 的理由仍写源不可用" '源不可用' "$note"
    check_eq "G4 coins 端点各项的端点列仍是模板写法" "/api/v3/coins/{id}" "$(ff "$dir" max_supply 5)"
    check_eq "G4 btc_closes 的端点列同样写实际请求的路径" "/api/v3/klines,/api/v3/coins/bitcoin/market_chart" "$(ff "$dir" btc_closes 5)"
}

g5_rest() {
    local text
    SCN=G5
    text="$(cat "$CR_ROOT/tests/run.sh" 2>/dev/null)"
    check_re "G5 tests/run.sh 写了零断言与重名判失败" 'no assertion at all.*two assertions' "$text"
    text="$(cat "$CR_ROOT/tests/run_acceptance.sh" 2>/dev/null)"
    check_re "G5 tests/run_acceptance.sh 把下限登记在 floor_of" 'floor_of' "$text"
    text="$(cat "$CR_ROOT/references/ledger.md" 2>/dev/null)"
    check_re "G5 references/ledger.md 写了日线取不到时端点列是试过的来源与端点" '`n\.d\.` 行的 value 写 `n\.d\.`，source 与 endpoint 写试过的来源与端点' "$text"
    text="$(cat "$CR_ROOT/SKILL.md" 2>/dev/null)"
    check_re "G5 SKILL.md 写了论点完成后 market、fundamentals 与 verify 都不再写" '论点完成后.*`market`.*`fundamentals`.*`verify`' "$text"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R9_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r9_closure.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
build_kit4
if [[ "${1:-}" == --selftest ]]; then
    selftest9
else
    g1_runner_guards
    g2_floors
    g3_frozen
    g4_tried_path
    g5_rest
    floor="$(floors_of "$CR_ROOT/tests/run_acceptance.sh" r9_closure.sh | awk '{print $2}')"
    if [[ "$floor" =~ ^[1-9][0-9]*$ ]] && [[ "$floor" -le "$N" ]]; then
        ok "G2 本探针登记的下限不高于它实际跑出的断言数（下限 $floor）"
    else
        notok "G2 本探针登记的下限不高于它实际跑出的断言数" "floor read: '$floor', assertions so far: $N"
    fi
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
