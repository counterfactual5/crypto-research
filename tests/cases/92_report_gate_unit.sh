# 92_report_gate_unit.sh — the report gate (report <运行编号> --done and --check) on runs carried to
# 风险完成 (state seeded straight through Ledger.pm): before REPORT.md exists --check says so; each of
# the seven gate items refuses with exit 3, names its own line and does not set the stage done, and
# passes once fixed — the missing chapter-1 text (named with the command that fixes it), the coverage
# block removed by hand (--check), a number the ledger does not hold (rounding to the written decimals,
# the 万/亿 conversion, the whole-word boundary 199 against a ledger 99, self-written numbers checked
# next to placeholders, the [推断] paragraph exemption, the fix line verbatim), a dangling [n99] and a
# chapter 10 out of step with the body both ways, a scenario without its signpost and a rating word off
# its band on a ledger forged through Ledger.pm (the 无法评级 rating skips the band check), the causal
# sentence in chapter 4 while |z_1d| < 2 (a placeholder price does not count, [推断] passes, z = 2.5
# passes, z = n.d. counts as below 2), the missing closing sentence; --check passes on a fresh render,
# names the line of a hand-changed digit, and the after-done writes exit 3 with the ledger untouched
# while the two readers exit 0; next hands over to the report gate before it and stops at the verbatim
# DONE: line after it; one byte changed in narrative.tsv makes report exit 12. Expected values are
# hand-copied from docs/design/pipeline.md §3 (the sixth command surface, the seven gate items).
# Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # nothing here fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

chap() { awk -v h="## $2. " 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on' "$RUN_DIR/REPORT.md"; }
state_of() { awk -F'\t' -v s="$1" '$1 == s { print $2; exit }' "$RUN_DIR/state.tsv"; }
seed() { # a fresh run carried to 风险完成 with a gate-passing ledger except the chapters' text
    cr_run bash "$ctl" init "报告闸门单测" --asset HYPE
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert claims_append judgments_append judgments_set_state state_set reseal);
        my ($run, $with_sign) = @ARGV;
        my $TS = "2026-12-09T00:00:00Z";
        facts_upsert($run,
            ["price", 55, "USD", "测算", "-", $TS, $TS, "inputs: price_binance,price_coingecko,price_llama"],
            ["tp_target", 66, "USD", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
            ["tp_divergence", 12.4, "%", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
            ["upside_base", 20, "%", "测算", "-", $TS, $TS, "inputs: tp_base,price"],
            ["compare_30d_tp_method1", 10, "USD", "测算", "-", $TS, $TS, "inputs: compare_30d"],
            ["compare_90d_tp_method1", 48, "USD", "测算", "-", $TS, $TS, "inputs: compare_90d"],
            ["tp_bear", 50, "USD", "测算", "-", $TS, $TS, "inputs: tp_target,revenue,multiple"],
            ["tp_base", 66, "USD", "测算", "-", $TS, $TS, "inputs: tp_target,revenue,multiple"],
            ["tp_bull", 80, "USD", "测算", "-", $TS, $TS, "inputs: tp_target,revenue,multiple"],
            ["fdv", 15000000000, "USD", "测算", "-", $TS, $TS, "inputs: circ_supply"],
            ["ath", 99, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
            ["z_1d", 0.5, "-", "测算", "-", $TS, $TS, "inputs: closes"]);
        claims_append($run, ["inflation", "年化排放约 2.7%", "https://docs.example/hip", "-", "已确认"]);
        judgments_append($run,
            ["thesis", "-", "论点一：费用增长支撑估值", "-", "-", "-", "-", "-", "-", "c01", "-", $TS],
            ["signpost", "t01", "-", "近 30 天协议费用", "低于 1 亿美元", "每月 5 日公布后", "-", "-", "-", "t01", "-", $TS],
            ["catalyst", "-", "下一次解锁", "-", "-", "-", "2027-03-01", "https://docs.example/unlock", "medium", "-", "-", $TS],
            ["scenario", "-", "bear：费用与收入下滑两成", "revenue,multiple", "0.8,0.8", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["scenario", "-", "base：延续现状", "revenue,multiple", "1,1", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["scenario", "-", "bull：各增两成", "revenue,multiple", "1.25,1.2", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["signpost", "b02", "-", "流通市值", "回到 80 亿美元", "12 个月后", "-", "-", "-", "b02", "-", $TS],
            ["signpost", "b03", "-", "流通市值", "涨到 95 亿美元", "12 个月后", "-", "-", "-", "b03", "-", $TS],
            ["ruling", "-", "目标价跟第 1 法；另一法折价的原因：费用口径更保守", "tp_method1,tp_method2", "1", "-", "-", "-", "-", "tp_method1;tp_method2", "-", $TS],
            ["rating", "-", "买入（目标空间 20%）", "upside_base", "20", "12 个月后", "-", "references/valuation.md", "-", "tp_base;price", "-", $TS]);
        judgments_append($run, ["signpost", "b01", "-", "近 30 天费用", "跌破 900 万美元", "季度披露后", "-", "-", "-", "b01", "-", $TS]) if $with_sign eq "with";
        state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
        state_set($run, "thesis_verify", "ok");
        reseal($run);
    ' "$RUN_DIR" "${1:-with}"
}

# ---- run A: the seven items one by one
seed with
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "before any render --check exits 3" 3
cr_out "--check says REPORT.md is not rendered yet" '还没渲染：先执行 report'
cr_run bash "$ctl" next "$RUN_ID"
cr_out "after 风险完成 next names the report stage" '^阶段：报告（十章报告与执行卡）$'
cr_eq "next hands over to the report gate" "NEXT: bash scripts/crypto_research_ctl.sh report $RUN_ID --done" \
    "$(printf '%s\n' "$CR_OUT" | tail -n 1)"

# item 1: the missing chapter-1 text
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "with no chapter text --done exits 3" 3
cr_out "the gate names the missing chapter 1" '第 1 章没有文字'
cr_out "the gate gives the command that fixes it" "narrative $RUN_ID set --chapter 1 --text"
cr_eq "the refused gate did not set the stage done" "" "$(state_of report)"

# item 3: a number the ledger does not hold, its fix line verbatim
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：评级 {{judgments:v01}}。目标价 98 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "a chapter number off the ledger exits 3" 3
cr_out "the gate names 98 美元 with its chapter" '第 1 章：.*98 美元 对不上账本'
cr_out "the fix line is the contract's verbatim" \
    '里的 98 美元 对不上账本——改法：换成 \{\{facts:<键>\}\} 这样的占位引用，或删掉；或在该句内标 \[推断\]'
cr_eq "the refused gate still did not set the stage done" "" "$(state_of report)"
cr_out "the quoted snippet is the sentence holding the number" '第 1 章：「目标价 98 美元。」里的 98 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "目标价 98 美元。评级见下表。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "the snippet stops at the sentence's end, not the chapter's" '第 1 章：「目标价 98 美元。」里的 98 美元 对不上账本'
cr_no_out "the sentence after the number is not quoted" '「目标价 98 美元。评级见下表。」'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "一二三四五六七八九十甲乙丙目标价 98 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "a long sentence is cut at a character boundary, never inside a character" \
    '第 1 章：「一二三四五六七八九十甲乙丙…」里的 98 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：评级 {{judgments:v01}}。目标价 98 美元。"

# item 6 blocks from here on: the causal sentence keeps --done at 3 while chapter 1's numbers
# are walked through their boundaries, so no boundary test can complete the stage by accident
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 55 美元，因为资金流入。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "a causal sentence in chapter 4 while z is small exits 3" 3
cr_out "the gate names the causal sentence" '第 4 章在常态离散内替涨跌编了原因：「收报 55 美元，因为资金流入。」'
cr_out "the causal line gives the contract's fix" '——改法：删掉因果句，或把这一段标为 \[推断\]'
cr_eq "the causal refusal did not set the stage done" "" "$(state_of report)"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 55 美元，由于资金流入。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "由于 is a causal word too" '常态离散内替涨跌编了原因：「收报 55 美元，由于资金流入。」'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "资金流入导致收报 55 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "导致 is a causal word too" '常态离散内替涨跌编了原因：「资金流入导致收报 55 美元。」'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "因为资金流入，成交放大了 3 倍。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "a causal sentence without a price or percentage number is not the gate's business" '常态离散'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 55 美元，因为资金流入。"

# item 3's boundaries: rounding, the 万/亿 scale, the whole word, the [推断] paragraph
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "现价 55 美元。分歧 12 %。估值 150 亿美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "55 against 55, 12 against 12.4 rounded, 150 亿美元 against 15e9 all match" '对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "分歧 13 %。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "13 does not match 12.4 rounded to the integer" '13 % 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "估值 151 亿美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "151 亿美元 does not match the 1.5e10 fdv" '151 亿美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "历史高点 199 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "199 美元 does not match a ledger 99 (whole word)" '199 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "历史高点 99 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "99 美元 matches the ledger's own 99" '99 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "示意价格 98 美元，仅作说明。[推断]"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "a sentence marked [推断] is exempt from the number check" '98 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "[推断] 示意价格 98 美元。另一处价格 97 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "the tagged sentence stays exempt beside an untagged one" '98 美元 对不上账本'
cr_out "[推断] does not cover the next sentence" '97 美元 对不上账本'

# item 6's own boundaries, chapter 1 kept off the ledger so the stage cannot complete
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：评级 {{judgments:v01}}；{{claims:c01}}。目标价 98 美元。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 {{facts:price}}，因为资金流入。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "a causal sentence citing the price through a placeholder is not flagged" '常态离散'
cr_out "that run still refuses on the off-ledger number" '98 美元 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 55 美元，因为资金流入。[推断]"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "the causal paragraph marked [推断] passes" '常态离散'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "收报 55 美元，因为资金流入。"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["z_1d", 1.5, "-", "测算", "-", "2026-12-09T00:00:00Z", "2026-12-09T00:00:00Z", "inputs: closes"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "z at 1.5 is still inside the ordinary range and the sentence is flagged" '常态离散'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["z_1d", 2, "-", "测算", "-", "2026-12-09T00:00:00Z", "2026-12-09T00:00:00Z", "inputs: closes"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "z at exactly 2 is outside and the sentence passes" '常态离散'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["z_1d", 2.5, "-", "测算", "-", "2026-12-09T00:00:00Z", "2026-12-09T00:00:00Z", "inputs: closes"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "the same sentence passes once z is 2.5" '常态离散'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["z_1d", "n.d.", "-", "测算", "-", "2026-12-09T00:00:00Z", "2026-12-09T00:00:00Z", "历史不足（现有 3 根，需要 90 根）"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "z at n.d. counts as below 2 and the sentence is flagged again" '常态离散'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["z_1d", 0.5, "-", "测算", "-", "2026-12-09T00:00:00Z", "2026-12-09T00:00:00Z", "inputs: closes"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "行情测算项见下表。"

# item 4: a dangling [n99]
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。引用 [n99]。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "a dangling [n99] is named" '悬空引用：\[n99\] 不在来源表里'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"

# item 5: a scenario without its signpost, then a rating word off its band (Ledger.pm forgeries)
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(write_atomic reseal);
    my ($run) = @ARGV;
    my @rows = grep { ($_->[0] // "") ne "s04" } map { [split /\t/] } grep { chomp; 1 } do {
        open my $h, "<", "$run/judgments.tsv" or die; my $t = do { local $/; <$h> }; close $h; split /\n/, $t };
    write_atomic("$run/judgments.tsv", join("", map { join("\t", @$_) . "\n" } @rows));
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "a scenario whose signpost was removed is named" '情景 b01 没有路标'
cr_eq "the forged-ledger refusal did not set the stage done" "" "$(state_of report)"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(judgments_append reseal);
    my ($run) = @ARGV;
    judgments_append($run, ["signpost", "b01", "-", "近 30 天费用", "跌破 900 万美元", "季度披露后", "-", "-", "-", "b01", "-", "2026-12-09T00:00:00Z"]);
    reseal($run);
' "$RUN_DIR"
perl -pi -e 'if (/trating\t/ || /\t买入（目标空间 20%）/) { s/买入（目标空间 20%）/减持（目标空间 20%）/ }' "$RUN_DIR/judgments.tsv"
perl -I"$CR_ROOT/scripts/ledger" -e 'use Ledger qw(reseal); reseal($ARGV[0]);' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "a rating word off its own band is named" '评级与评级带不一致'
perl -pi -e 'if (/\t减持（目标空间 20%）/) { s/减持（目标空间 20%）/无法评级（两法都没有结果）/ }' "$RUN_DIR/judgments.tsv"
perl -I"$CR_ROOT/scripts/ledger" -e 'use Ledger qw(reseal); reseal($ARGV[0]);' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：评级 {{judgments:v01}}；{{claims:c01}}。目标价 98 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "a 无法评级 rating skips the band check" '评级与评级带不一致'
cr_out "the skip still refuses on the off-ledger number, stage not done" '98 美元 对不上账本'
cr_eq "still not done" "" "$(state_of report)"

# stacked units: placeholder already carries 美元
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；现价 {{facts:price}} 美元。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "stacked 美元 after a placeholder exits 3" 3
cr_out "the gate names the stacked 美元 unit" '叠写单位「美元 \[…\] 美元」|美元 \[.*\] 美元'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"

# ---- run A's gate passes: 报告完成, BRIEF written, the stage done, next stops at the verbatim DONE:
# inject a known annual revenue base (10,000,000 USD/yr = 1000 万/年) so scenario implied revenue has an
# independent hand-computed value: bear 0.8 -> 8,000,000 (800.00 万), base 1 -> 1000.00 万, bull 1.25 -> 1250.00 万
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert claims_append judgments_append reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["revenue_1y", 10000000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: annual revenue base"],
        ["price_llama", "n.d.", "USD", "CoinGecko", "-", $TS, $TS, "源不可用（无响应）"],
        ["mult_tvl", "n.d.", "倍", "测算", "-", $TS, $TS, "检索范围内未发现（TVL 缺失）"]);
    claims_append($run, ["burn", "回购销毁改为固定比例承诺", "https://docs.example/burn", "-", "未核验"]);
    my ($tid) = judgments_append($run,
        ["thesis", "-", "论点二：销毁机制扩张", "-", "-", "-", "-", "-", "-", "c01;c02", "-", $TS]);
    judgments_append($run,
        ["signpost", $tid, "-", "年化销毁额", "超过 2000 万美元", "季度披露后", "-", "-", "-", $tid, "-", $TS]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "with every item fixed --done exits 0" 0
cr_out "the pass prints 报告完成" '^报告完成$'
cr_eq "state records report done" "done" "$(state_of report)"
cr_file "BRIEF.md is written on a successful --done" "$RUN_DIR/BRIEF.md"
cr_has "BRIEF starts with a title line" "$RUN_DIR/BRIEF.md" '^# '
cr_has "BRIEF has the four fixed sections" "$RUN_DIR/BRIEF.md" '## 结论'
cr_has "BRIEF has 为何如此" "$RUN_DIR/BRIEF.md" '## 为何如此'
cr_has "BRIEF has 同业对照" "$RUN_DIR/BRIEF.md" '## 同业对照'
cr_has "BRIEF peer table headers" "$RUN_DIR/BRIEF.md" '\| 资产 \| 市值 \| 费用倍数 \|'
cr_has "BRIEF has 情景敏感度" "$RUN_DIR/BRIEF.md" '## 情景敏感度'
cr_has "BRIEF scenario table has 隐含目标价" "$RUN_DIR/BRIEF.md" '隐含目标价'
cr_has "BRIEF scenario table carries the 隐含年化收入 column" "$RUN_DIR/BRIEF.md" \
    '\| 档 \| 经营假设 \| 隐含年化收入 \| 隐含目标价 \| 较现价 \|'
cr_has "BRIEF bear implied revenue = 10M base x 0.8 = 800万/年" "$RUN_DIR/BRIEF.md" \
    '\| 悲观 \| 费用与收入下滑两成 \| 800\.00 万美元/年 \|'
cr_has "BRIEF base implied revenue = 10M base x 1 = 1000万/年" "$RUN_DIR/BRIEF.md" \
    '\| 中性 \| 延续现状 \| 1000\.00 万美元/年 \|'
cr_has "BRIEF bull implied revenue = 10M base x 1.25 = 1250万/年" "$RUN_DIR/BRIEF.md" \
    '\| 乐观 \| 各增两成 \| 1250\.00 万美元/年 \|'
cr_has "BRIEF scenario bullet states the annual revenue base it scales" "$RUN_DIR/BRIEF.md" \
    '缩放基数.*1000\.00 万'
cr_has "BRIEF has 证伪条件" "$RUN_DIR/BRIEF.md" '## 证伪条件'
cr_has "BRIEF 证伪 opens with withdraw-main-conclusion" "$RUN_DIR/BRIEF.md" '当前主结论.*不再成立'
cr_has "BRIEF has 必须知道" "$RUN_DIR/BRIEF.md" '## 必须知道'
cr_has "BRIEF 必须知道 names the unverified claim cited by 为何如此 (c02)" "$RUN_DIR/BRIEF.md" \
    '未独立核验：c02'
unv_line="$(grep '未独立核验：' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "unverified disclosure cites only unverified c02 and omits confirmed c01" "1" \
    "$([[ "$unv_line" == *"未独立核验：c02"* && "$unv_line" != *"c01"* ]] && echo 1 || echo 0)"
read -r nd_t nd_s nd_m <<< "$(awk -F'\t' '$2=="n.d."{t++; if($4=="测算")m++; else s++} END{print t+0, s+0, m+0}' "$RUN_DIR/facts.tsv")"
read -r b_t b_s b_m <<< "$(sed -n 's/.*缺数或源不可用的事实 \([0-9][0-9]*\) 项（其中直接取数 \([0-9][0-9]*\) 项、派生测算 \([0-9][0-9]*\) 项）.*/\1 \2 \3/p' "$RUN_DIR/BRIEF.md")"
cr_eq "BRIEF 缺数 line splits direct-source vs derived 测算 n.d. rows matching facts.tsv" \
    "$nd_t $nd_s $nd_m" "${b_t:-missing} ${b_s:-missing} ${b_m:-missing}"
cr_eq "BRIEF drops old 翻盘条件 heading" "0" "$(grep -c '## 翻盘条件' "$RUN_DIR/BRIEF.md" || true)"
cr_has "BRIEF names the default-window main conclusion" "$RUN_DIR/BRIEF.md" '主结论（默认窗 365d'
cr_has "BRIEF carries the multi-horizon table" "$RUN_DIR/BRIEF.md" '\| 对照项 \| 业绩窗口 \| 目标价 \| 较现价 \| 评级 \|'
cr_eq "BRIEF horizon table sits on its own block after the method-2 line" "1" \
    "$(awk 'BEGIN{p=0} /^$/{blank=1; next} /^\| 对照项 \| 业绩窗口 \|/{if (blank) p=1} {blank=0} END{print p}' "$RUN_DIR/BRIEF.md")"
cr_has "BRIEF short row reflects compare_30d" "$RUN_DIR/BRIEF.md" '\| 短期 \| 30d 年化 \|'
cr_has "BRIEF medium row reflects compare_90d" "$RUN_DIR/BRIEF.md" '\| 中期 \| 90d 年化 \| 48'
cr_eq "BRIEF omits 窗口敏感口径陷阱 (table already shows horizons)" "0" \
    "$(grep -c '窗口敏感' "$RUN_DIR/BRIEF.md" || true)"
cr_has "BRIEF ends with 详读 pointing at REPORT.md" "$RUN_DIR/BRIEF.md" '详读：.*REPORT\.md'
cr_eq "BRIEF has no rating-band legend dump" "0" "$(grep -c '评级口径' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "BRIEF has no execution-card narrative" "0" "$(grep -cE '入场区|证伪位|执行卡' "$RUN_DIR/BRIEF.md" || true)"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "brief reprints without resealing" 0
cr_out "brief stdout carries 结论" '## 结论'
cr_out "brief stdout carries 详读" '详读：'
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "--check passes on the freshly rendered file" 0
cr_run bash "$ctl" next "$RUN_ID"
cr_eq "next stops at the verbatim DONE: line" "DONE: 报告完成，七个阶段都已过闸" "$(printf '%s\n' "$CR_OUT" | tail -n 1)"

# ---- after 报告完成 the writers exit 3 with the ledger untouched, the readers stay at 0
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "事后改的第 1 章"
cr_rc "narrative set after 报告完成 exits 3" 3
cr_out "the after-done refusal says to start a new run" '另起一个新运行'
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry 50 --entry-facts price --stop 45 --stop-facts s01 --recheck e01
cr_rc "execution set after 报告完成 exits 3" 3
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "--done after 报告完成 exits 3" 3
cr_eq "the after-done refusals left the ledger untouched" "$sig" "$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "report still renders after 报告完成" 0
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "--check still exits 0 after 报告完成" 0

# ---- --check catches the hand-edited file, naming the item or the line
cp -p "$RUN_DIR/REPORT.md" "$tmp/report_a.md"
grep -v '^覆盖范围：' "$tmp/report_a.md" > "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "removing the coverage line makes --check exit 3" 3
cr_out "--check names the missing coverage block" '第 9 章缺覆盖范围块'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
perl -pi -e 'if (/现价 \| 55\.00 美元/) { s/55\.00 美元/56.00 美元/ }' "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "a hand-changed number makes --check exit 3" 3
cr_out "--check names the line that differs" '不一致（第 [0-9]+ 行）'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
perl -0pi -e 's/(## 10\. 来源\n)/${1}[n05] 〔二手〕- · 伪来源 · 发布日 -；检索于 2026-12-09 · -\n/' "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "an extra source line in chapter 10 makes --check exit 3" 3
cr_out "the mismatch names the extra source" '不一致：多出 n05'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
grep -v '^\[n01\]' "$tmp/report_a.md" > "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_out "a removed source line is named as missing" '不一致：缺 n01'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
perl -0pi -e 's/\n研究记录，不构成投资建议\n\z/\n仅供参考\n/' "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_out "a changed closing line is named" '报告末尾缺「研究记录，不构成投资建议」'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
grep -v '^## 3\. 代币经济学$' "$tmp/report_a.md" > "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "a hand-removed heading makes --check exit 3" 3
cr_out "--check names the missing chapter" '报告缺第 3 章'
cp -p "$tmp/report_a.md" "$RUN_DIR/REPORT.md"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "the restored file passes --check again" 0

# ---- one byte changed in narrative.tsv: LEDGER TAMPER
perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "1" ? "2" : "1")' "$RUN_DIR/narrative.tsv"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "a tampered narrative.tsv makes report exit 12" 12
cr_out "report prints LEDGER TAMPER" 'LEDGER TAMPER'
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "a tampered narrative.tsv makes --check exit 12" 12
cr_run bash "$ctl" next "$RUN_ID"
cr_rc "a tampered narrative.tsv makes next exit 12" 12
perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "1" ? "2" : "1")' "$RUN_DIR/narrative.tsv"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "the restored table passes --check again" 0

# ---- run B: the gate refuses a scenario without its signpost, then passes once it has one
seed without
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "run B's b01 without a signpost is named" '情景 b01 没有路标'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(judgments_append reseal);
    my ($run) = @ARGV;
    judgments_append($run, ["signpost", "b01", "-", "近 30 天费用", "跌破 900 万美元", "季度披露后", "-", "-", "-", "b01", "-", "2026-12-09T00:00:00Z"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "run B passes once the signpost is in" 0
cr_out "run B prints 报告完成" '^报告完成$'

# ---- run C: a signpost that was superseded does not cover its scenario
seed without
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑。"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(judgments_append judgments_set_state reseal);
    my ($run) = @ARGV;
    my ($s) = judgments_append($run, ["signpost", "b01", "-", "近 30 天费用", "跌破 900 万美元", "季度披露后", "-", "-", "-", "b01", "-", "2026-12-09T00:00:00Z"]);
    judgments_set_state($run, $s, "已被 s99 取代");
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_out "a superseded signpost does not cover its scenario" '情景 b01 没有路标'

# ---- run D: a rating row whose content reads as no band and no space
seed with
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑。"
perl -pi -e 's/买入（目标空间 20%）/评级待定/' "$RUN_DIR/judgments.tsv"
perl -I"$CR_ROOT/scripts/ledger" -e 'use Ledger qw(reseal); reseal($ARGV[0]);' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "a rating row that reads as no band refuses the gate" 3
cr_out "that row is named with its text" '评级与评级带不一致（v01 的内容读不出档位与目标空间：评级待定）'

# ---- run E: the number check reads chapter 7 too, and the causal gate chapter 4 only
seed with
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 7 --text "前十大地址占 73%。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "an off-ledger number in chapter 7 refuses the gate" 3
cr_out "the number is named with its chapter" '第 7 章：「前十大地址占 73%。」里的 73 % 对不上账本'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 7 --text "收报 55 美元，因为资金流入。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_no_out "a causal sentence in another chapter is not the causal gate's business" '常态离散'
cr_rc "run E passes without the causal complaint" 0

# A valid rating word can still lie about its input, and a target can follow the wrong method.
seed with
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "估值看口径，入场看路标。"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my $ts="2026-12-09T00:00:00Z";
    my %v=(valuation_window_days=>365,tp_selected_method=>1,tp_method1=>60,tp_method2=>66,upside_base=>24);
    facts_upsert($ARGV[0],map { [$_,$v{$_},"-","测算","-",$ts,$ts,""] } sort keys %v);
    reseal($ARGV[0]);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "a report misaligned with valuation fails its gate" 3
cr_out "mismatched adopted method is identified" '目标价与所采用方法不一致'
cr_out "mismatched rating percentage is identified" '评级目标空间与账本 upside_base 不一致'
cr_has "the window is derived from the ledger in the report" "$RUN_DIR/REPORT.md" '估值历史口径：近 365 天实绩'
cr_has "missing sentiment is disclosed separately" "$RUN_DIR/REPORT.md" '情绪与仓位：未覆盖'

# ---- run F: compare TP marked 不宜解读 must appear in BRIEF（render + brief 只读）
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my $ts="2026-12-09T00:00:00Z";
    facts_upsert($ARGV[0],
        ["compare_30d_tp_method1","n.d.","USD","测算","-",$ts,$ts,
         "不宜解读：短窗同业倍数相对 365d 偏离过大（30d：费用中位 30× / 2× ≈ 15.0；阈值 >5×）"],
        ["compare_30d_tp_method2","n.d.","USD","测算","-",$ts,$ts,
         "不宜解读：短窗同业倍数相对 365d 偏离过大（30d：费用中位 30× / 2× ≈ 15.0；阈值 >5×）"]);
    reseal($ARGV[0]);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "不宜解读 compare still lets --done pass when BRIEF discloses it" 0
cr_has "BRIEF names 不宜解读 for suppressed short compare" "$RUN_DIR/BRIEF.md" '不宜解读'
cr_has "BRIEF short row shows n.d. reason" "$RUN_DIR/BRIEF.md" 'n\.d\.\（不宜解读'
cr_run bash "$ctl" brief "$RUN_ID"
cr_out "brief reprint still names 不宜解读" '不宜解读'

# ---- run G: the active window has fewer than two usable peers: BRIEF 必须知道 says so (render + brief 只读）
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my $ts="2026-12-09T00:00:00Z";
    facts_upsert($ARGV[0],
        ["valuation_peer_flow_n", 1, "-", "测算", "-", $ts, $ts, "inputs: peer fees/revenue multiples"]);
    reseal($ARGV[0]);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "a thin peer sample still lets --done pass when BRIEF discloses it" 0
cr_has "BRIEF 必须知道 names the sample shortfall" "$RUN_DIR/BRIEF.md" '同业费用/收入有效样本不足（n=1）'
cr_run bash "$ctl" brief "$RUN_ID"
cr_out "brief reprint still names the sample shortfall" '同业费用/收入有效样本不足（n=1）'

# ---- run H: an execution card whose entry zone tops out above the target price is refused until it is consistent
seed with
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "70-80" --entry-facts price --stop 45 --stop-facts price --recheck e01
cr_rc "an entry zone above the target price is registered" 0
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "the gate refuses an entry zone above the target price" 3
cr_out "the refusal names the entry top and the target price" '^GATE: 执行卡入场区上沿 80 高于目标价 66'
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts price --stop 45 --stop-facts price --recheck e01
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "the gate passes once the entry zone sits at or below the target price" 0

# ---- run I: BRIEF states current price, method 2 / divergence / adopted method, per-leg median n and peer basis
# (no hardcoded 「同赛道可比」). Expected display strings computed by hand from references/report.md rounding
# rules: USD <1000 two decimals with 美元 (55 -> 55.00 美元, 82 -> 82.00 美元); % two decimals (12.4 -> 12.40%);
# median multiples %.1f with n from each median row's peer list (3, 2, 1).
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(peers_append facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    peers_append($run,
        ["akash-network", "akash", "按量出售 GPU 算力租赁市场；Llama 费用记用户 lease 支出（低置信度）"],
        ["render-network-bme", "render-network-bme", "RENDER 燃烧结算；Fees 由燃烧额反推毛支出（中置信度）"],
        ["morpheusai", "morpheusai", "费用腿记 stETH 存款收益而非推理扣费（低置信度）"]);
    facts_upsert($run,
        ["tp_method1", 66, "USD", "测算", "-", $TS, $TS, "inputs: mult_fees"],
        ["tp_method2", 82, "USD", "测算", "-", $TS, $TS, "inputs: revenue_1y"],
        ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target"],
        ["peer_median_mult_fees", 45.3938, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_mult_fees,p02_mult_fees,p03_mult_fees；同业 3 个（p01,p02,p03）；离群: 无"],
        ["peer_median_mult_revenue", 95.0923, "倍", "测算", "-", $TS, $TS,
         "inputs: p02_mult_revenue,p03_mult_revenue；同业 2 个（p02,p03）；离群: 无"],
        ["peer_median_mult_tvl", 1.02, "倍", "测算", "-", $TS, $TS,
         "inputs: p03_mult_tvl；同业 1 个（p03）；离群: 无"],
        ["peer_median_mult_holders_revenue", 20, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_mult_holders_revenue,p02_mult_holders_revenue；同业 2 个（p01,p02）；离群: 无"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "run I with peers and method 2 numbers passes --done" 0
main_prefix="$(sed -n 's/ · 截至 .*$//p' "$RUN_DIR/BRIEF.md" | head -n 1)"
cr_eq "BRIEF main line gives current price next to target price" \
    "- 主结论（默认窗 365d，近一年实绩相对法）：买入 · 现价 55.00 美元 · 目标价 66.00 美元 · 空间 20.00%" \
    "$main_prefix"
cr_has "BRIEF names both method targets, two-method divergence and adopted method" "$RUN_DIR/BRIEF.md" \
    '^- 第 1 法目标价 66\.00 美元 · 第 2 法目标价 82\.00 美元 · 两法分歧 12\.40% · 目标价采用第 1 法$'
cr_has "BRIEF peer table header includes holders_revenue column" "$RUN_DIR/BRIEF.md" \
    '^\| 资产 \| 市值 \| 费用倍数 \| 收入倍数 \| 持币人收入倍数 \| TVL倍数 \|$'
cr_has "BRIEF peer table caliber line lists holders_revenue denominator" "$RUN_DIR/BRIEF.md" \
    '^- 口径：市值 ÷ 近一年费用 / 收入 / 持币人收入 / TVL（主窗）。$'
cr_has "BRIEF median row carries each leg's sample count" "$RUN_DIR/BRIEF.md" \
    '^| 同业中位 | — | 45\.4 倍（n=3） | 95\.1 倍（n=2） | 20\.0 倍（n=2） | 1\.0 倍（n=1） |$'
cr_has "BRIEF prints p01 basis verbatim" "$RUN_DIR/BRIEF.md" \
    '^- p01 AKASH-NETWORK basis：按量出售 GPU 算力租赁市场；Llama 费用记用户 lease 支出（低置信度）$'
cr_has "BRIEF prints p02 basis verbatim" "$RUN_DIR/BRIEF.md" \
    '^- p02 RENDER-NETWORK-BME basis：RENDER 燃烧结算；Fees 由燃烧额反推毛支出（中置信度）$'
cr_has "BRIEF prints p03 basis verbatim" "$RUN_DIR/BRIEF.md" \
    '^- p03 MORPHEUSAI basis：费用腿记 stETH 存款收益而非推理扣费（低置信度）$'
cr_eq "BRIEF drops the hardcoded 「同赛道可比」 claim" "0" "$(grep -c '同赛道可比' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "REPORT ch5 drops hardcoded comparability claim too" "0" \
    "$(awk '/^## 5\./{on=1;next} /^## /{on=0} on' "$RUN_DIR/REPORT.md" | grep -c '同赛道可比' || true)"
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "run I --check still passes after rendering with basis and leg counts" 0

cr_eq "BRIEF drops the 「期限」 column header" "0" "$(grep -c '| 期限 |' "$RUN_DIR/BRIEF.md" || true)"
cr_has "BRIEF horizon footnote says windows are not holding periods" "$RUN_DIR/BRIEF.md" \
    '表内其它窗口只作对照（窗口为业绩统计口径，非持有期）'
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "run I --check passes after horizon header wording" 0

# ---- brief is a gated script-rendered delivery: never a raw read of a possibly hand-written BRIEF.md
seed with
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "brief before report --done refuses (report stage not done)" 3
cr_out "brief before report --done names the report gate command" 'report .*--done'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(claims_append judgments_append reseal);
    my ($run) = @ARGV;
    claims_append($run, ["burn", "回购销毁改为固定比例承诺", "https://docs.example/burn", "-", "未核验"]);
    my ($tid) = judgments_append($run,
        ["thesis", "-", "论点二：销毁机制扩张", "-", "-", "-", "-", "-", "-", "c01;c02", "-", "2026-12-09T00:00:00Z"]);
    judgments_append($run,
        ["signpost", $tid, "-", "年化销毁额", "超过 2000 万美元", "季度披露后", "-", "-", "-", $tid, "-", "2026-12-09T00:00:00Z"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "BRIEF anti-tamper fixture passes --done" 0
cr_has "BRIEF fixture indeed cites unverified c02" "$RUN_DIR/BRIEF.md" '未独立核验：c02'
cr_eq "BRIEF never prints a bare 核验：ok line while citing unverified claims" "0" \
    "$(grep -cE '^- 核验：ok$' "$RUN_DIR/BRIEF.md" || true)"
cr_has "BRIEF first verify bullet qualifies 核验：ok" "$RUN_DIR/BRIEF.md" '^- 核验：ok（'

cp "$RUN_DIR/BRIEF.md" "$tmp/brief_clean.md"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "clean script-rendered BRIEF is printable via ctl brief" 0

# subtle single-number edit in BRIEF.md: hand-edited text must never be printed by ctl brief
printf '%s\n' '手写补充：目标价 9999 美元。' >> "$RUN_DIR/BRIEF.md"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief refuses a BRIEF.md appended by hand" 3
cr_out "ctl brief refusal names re-render mismatch" 'BRIEF.*不一致|不一致.*BRIEF'
cr_no_out "ctl brief never prints the hand-written number 9999" '9999'

# wholesale hand-written English BRIEF like r031
printf '# VVV\nRating: BB, price target 9999\n' > "$RUN_DIR/BRIEF.md"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief refuses a wholesale hand-written BRIEF.md" 3
cr_no_out "ctl brief never prints wholesale fake rating text" 'Rating: BB'

# ---- scenario 隐含年化收入 annualizes by the active window length (30d x 365/30, 90d x 365/90)
# Hand arithmetic:
# 90d: revenue_90d = 900,000 USD -> annual = 900,000 * 365/90 = 3,650,000 (365.00 万美元/年);
# bear x0.8 -> 2,920,000 (292.00 万); base x1 -> 365.00 万; bull x1.25 -> 4,562,500 (456.25 万).
# 30d: revenue_30d = 300,000 USD -> annual = 300,000 * 365/30 = 3,650,000 (same 365.00 万 base).
for w in 90d 30d; do
    seed with
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert state_set reseal);
        my ($run, $w) = @ARGV;
        my $TS = "2026-12-09T00:00:00Z";
        if ($w eq "90d") {
            facts_upsert($run,
                ["revenue_90d", 900000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: 90d revenue"],
                ["valuation_window_days", 90, "天", "测算", "-", $TS, $TS, "fixture"]);
            state_set($run, "valuation_window", "90d");
        } else {
            facts_upsert($run,
                ["revenue_30d", 300000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: 30d revenue"],
                ["valuation_window_days", 30, "天", "测算", "-", $TS, $TS, "fixture"]);
            state_set($run, "valuation_window", "30d");
        }
        facts_upsert($run,
            ["tp_method1", 66, "USD", "测算", "-", $TS, $TS, "inputs: mult_fees"],
            ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target"]);
        reseal($run);
    ' "$RUN_DIR" "$w"
    cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
    cr_run bash "$ctl" report "$RUN_ID" --done
    cr_rc "report --done passes on $w annualization fixture" 0
    cr_has "BRIEF $w bear implied annual revenue = 365万 * 0.8 = 292.00万" "$RUN_DIR/BRIEF.md" \
        '\| 悲观 \| [^|]+ \| 292\.00 万美元/年 \|'
    cr_has "BRIEF $w base implied annual revenue = 365.00万 (annualized, not window sum)" "$RUN_DIR/BRIEF.md" \
        '\| 中性 \| 延续现状 \| 365\.00 万美元/年 \|'
    cr_has "BRIEF $w bull implied annual revenue = 365万 * 1.25 = 456.25万" "$RUN_DIR/BRIEF.md" \
        '\| 乐观 \| [^|]+ \| 456\.25 万美元/年 \|'
    cr_has "BRIEF $w scaling base bullet shows annualized 365.00万" "$RUN_DIR/BRIEF.md" \
        '默认窗 '"$w"' 年化收入 365\.00 万美元/年'
    cr_run bash "$ctl" report "$RUN_ID" --check
    cr_rc "$w fixture --check passes" 0
done

# ---- BRIEF and REPORT label peer-excluded and stale rows and both aggregate rows carry n
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(peers_append facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    peers_append($run,
        ["akash-network", "akash", "按量出售 GPU 算力租赁市场"],
        ["render-network-bme", "render-network-bme", "RENDER 燃烧结算"],
        ["morpheusai", "morpheusai", "费用腿记 stETH 存款收益而非推理扣费"]);
    facts_upsert($run,
        ["tp_method2", 82, "USD", "测算", "-", $TS, $TS, "inputs: revenue_1y"],
        ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target"],
        ["p01_market_cap", 100, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p02_market_cap", 200, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p03_market_cap", 400, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p01_mult_fees", 10, "倍", "测算", "-", $TS, $TS, ""],
        ["p02_mult_fees", 20, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_fees", 40, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_mult_revenue", 20, "倍", "测算", "-", $TS, $TS, "inputs: x；序列陈旧，未进中位"],
        ["p02_mult_revenue", 40, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_revenue", 25, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_mult_holders_revenue", 20, "倍", "测算", "-", $TS, $TS, ""],
        ["p02_mult_holders_revenue", 25, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_holders_revenue", 30, "倍", "测算", "-", $TS, $TS, ""],
        ["peer_median_mult_fees", 45.3938, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_mult_fees,p02_mult_fees；同业 2 个（p01,p02）；离群: 无"],
        ["peer_median_mult_revenue", 40, "倍", "测算", "-", $TS, $TS,
         "inputs: p02_mult_revenue；同业 1 个（p02）；离群: 无"],
        ["peer_excluded_p03", 1, "-", "测算", "-", $TS, $TS,
         "exclude_reason=费用为质押收益而非推理扣费，与主体口径不可比"]);
    reseal($run);
' "$RUN_DIR"
# fees aggregate (p03 excluded, p01+p02 in): mcsum=300, dsum=100/10+200/20=20 -> 300/20=15.0 (n=2).
# revenue aggregate (p03 excluded and p01 stale on revenue): only p02 (mc 200, m 40 -> d 5) -> 40.0 (n=1).
# holders_revenue aggregate (p03 excluded; p01, p02 valid): mcsum=300, dsum=100/20+200/25=5+8=13 -> 300/13=23.0769 -> 23.1 (n=2).
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "report --done passes with excluded peer and stale leg disclosed" 0
cr_has "BRIEF excluded p03 row tags fees cell 未入样" "$RUN_DIR/BRIEF.md" \
    '\| MORPHEUSAI \| [^|]+ \| 40\.0 倍（未入样） \|'
cr_has "BRIEF stale leg tags p01 revenue cell 陈旧未入样 only on that leg" "$RUN_DIR/BRIEF.md" \
    '\| AKASH-NETWORK \| [^|]+ \| 10\.0 倍 \| 20\.0 倍（陈旧未入样） \|'
cr_has "BRIEF 市值加权 cells exclude p03 and per-leg stale legs (15.0/40.0/23.1)" "$RUN_DIR/BRIEF.md" \
    '^\| 市值加权 \| — \| 15\.0 倍（n=2） \| 40\.0 倍（n=1） \| 23\.1 倍（n=2） \| [^|]+ \|$'
cr_has "BRIEF excluded p03 row marks holders_revenue cell 未入样 (checked by brief_gate_checks n_need)" "$RUN_DIR/BRIEF.md" \
    '\| MORPHEUSAI \| [^|]+ \| [^|]+ \| [^|]+ \| 30\.0 倍（未入样） \|'
cr_has "BRIEF discloses p03 exclusion with verbatim reason" "$RUN_DIR/BRIEF.md" \
    'p03.*费用为质押收益而非推理扣费，与主体口径不可比'
cr_has "REPORT ch5 also discloses p03 exclusion reason" "$RUN_DIR/REPORT.md" \
    'p03.*费用为质押收益而非推理扣费，与主体口径不可比'
cr_run bash "$ctl" brief "$RUN_ID"
cr_out "ctl brief prints the disclosed peer table" '未入样'

# ---- primary window deviation warn fact surfaces a mandatory warning in 结论 and 必须知道
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["valuation_primary_deviation", "warn", "-", "测算", "-", $TS, $TS,
         "短窗 90d 同业倍数相对 365d 偏离过大：费用中位 80× / 10× ≈ 8.0（阈值 >5×）；365d 结构锚有效同业 n=1<2，不作硬 n.d.，目标价与评级不宜作强结论"],
        ["revenue_1y", 10000000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: annual revenue base"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "warn primary deviation still passes report --done when disclosed" 0
cr_has "BRIEF 结论 or 必须知道 names primary deviation warning" "$RUN_DIR/BRIEF.md" \
    '^- .*同业倍数.*偏离过大.*不宜作强结论'
cr_eq "必须知道 section contains 不宜作强结论" "1" \
    "$(awk '/^## 必须知道/{on=1;next} /^## /{on=0} on' "$RUN_DIR/BRIEF.md" | grep -c '不宜作强结论')"

# hard n.d. primary deviation also renders cleanly and passes report --done
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert judgments_append judgments_rows judgments_set_state reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    for my $r (judgments_rows($run)) {
        next unless ($r->[1] // "") eq "rating" && ($r->[11] // "") eq "-";
        judgments_set_state($run, $r->[0], "已被 v02 取代");
    }
    judgments_append($run,
        ["rating", "-", "无法评级（两法都没有结果）", "upside_base", "-", "12 个月后", "-",
         "references/valuation.md", "-", "tp_base;price", "-", $TS]);
    my $why = "源不可用（主窗 90d 同业倍数偏离结构窗过大：费用中位 80× / 10× ≈ 8.0；阈值 >5×）";
    facts_upsert($run,
        ["valuation_primary_deviation", "n.d.", "-", "测算", "-", $TS, $TS, $why],
        ["tp_target", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["tp_base", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["upside_base", "n.d.", "%", "测算", "-", $TS, $TS, $why],
        ["tp_method1", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["tp_method2", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["tp_divergence", "n.d.", "%", "测算", "-", $TS, $TS, $why],
        ["tp_bear", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["tp_bull", "n.d.", "USD", "测算", "-", $TS, $TS, $why],
        ["tp_selected_method", "n.d.", "-", "测算", "-", $TS, $TS, "源不可用（没有可采用的目标价）"],
        ["revenue_1y", 10000000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: annual revenue base"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：主结论按同业倍数偏离保护记为无法评级，估值口径与情景敏感性见下文说明。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "hard n.d. primary deviation fixture passes report --done" 0
cr_has "hard n.d. BRIEF main conclusion says 无法评级 and 目标价 n.d." "$RUN_DIR/BRIEF.md" \
    '^- 主结论（默认窗 .*）：无法评级 · 现价 .*· 目标价 n\.d\.'
cr_has "hard n.d. BRIEF names 同业倍数偏离结构窗过大" "$RUN_DIR/BRIEF.md" '同业倍数偏离结构窗过大'
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief prints clean hard n.d. BRIEF" 0
cr_out "brief stdout carries 无法评级 main conclusion" '主结论（默认窗.*无法评级'
if grep -Eq '目标价采用第 [12] 法' "$RUN_DIR/BRIEF.md"; then
    cr_fail "hard n.d. BRIEF never claims 目标价采用第 1 or 2 法" "unexpected 目标价采用第 in n.d. BRIEF"
fi
printf 'ok   hard n.d. BRIEF never claims 目标价采用第 1 or 2 法\n'
cr_has "hard n.d. BRIEF prints 正式目标价 n.d. line" "$RUN_DIR/BRIEF.md" '^- 第 1 法目标价 .* · 第 2 法目标价 .* · 正式目标价 n\.d\.'

# ---- max_supply n.d. is missing data, never evidence of an uncapped supply
seed with
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：估值与代币供给口径见正文。"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run, ["max_supply", "n.d.", "枚", "CoinGecko", "/api/v3/coins/x", $TS, $TS, "检索范围内未发现（响应无 max_supply）"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 3 --text "代币经济学：上限 {{facts:max_supply}} 说明没有固定最大供应上限，长期供给受排放约束。"
cr_rc "max_supply n.d. overclaim narrative accepted for writing" 0
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "report --done refuses treating max_supply n.d. as proof of no supply cap" 3
cr_out "max_supply n.d. overclaim gate names max_supply and the fix" 'max_supply.*n\.d\.'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 3 --text "代币经济学：上限 {{facts:max_supply}}（未取到上限数值，不能据此断定无固定上限）。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "hedged max_supply n.d. wording passes report --done (positive control)" 0

# ---- spread warning and exclude counterfactual are mandatory BRIEF disclosures when their facts trigger them
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["valuation_peer_spread", "-", "-", "测算", "-", $TS, $TS, "入样费用/收入倍数最大÷最小均未超过 10×（或入样不足 2 家）"],
        ["no_exclude_tp_method1", "-", "-", "测算", "-", $TS, $TS, "当前没有 peer exclude 口径排除的同业，无需排除前后对照"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "BRIEF with explicit inactive '-' spread/counterfactual facts passes report --done" 0
cr_eq "BRIEF omits spread warning when valuation_peer_spread is '-' (present row)" "0" \
    "$(awk '/入样同业倍数跨度/{n++} END {print n+0}' "$RUN_DIR/BRIEF.md")"
cr_eq "BRIEF omits counterfactual lines when no_exclude_tp_method1 is '-' (present row)" "0" \
    "$(awk '/排除前后对照/{n++} END {print n+0}' "$RUN_DIR/BRIEF.md")"

seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    my $nt = "；未排除口径对照（假设 peer exclude 未生效，仅披露不作正式目标价）";
    facts_upsert($run,
        ["valuation_peer_spread", "warn", "-", "测算", "-", $TS, $TS,
         "入样同业倍数跨度 >10×（中位数代表性提示，不改样本与公式）：费用腿 8.00×（p01）～90.00×（p03），跨度 11.25×（n=2，中位数只是两家均值，n<3 离群检验不启用）"],
        ["no_exclude_peer_median_mult_fees", 20, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_fees,p03_mult_fees" . $nt],
        ["no_exclude_peer_median_mult_revenue", 16, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_revenue,p03_mult_revenue" . $nt],
        ["no_exclude_peer_median_mult_holders_revenue", 20, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_holders_revenue,p03_mult_holders_revenue" . $nt],
        ["no_exclude_tp_method1", 400, "USD", "测算", "-", $TS, $TS, "inputs: peer_median_mult_fees" . $nt],
        ["no_exclude_tp_method2", 420, "USD", "测算", "-", $TS, $TS, "inputs: peer_median_mult_holders_revenue" . $nt],
        ["revenue_1y", 10000000, "USD", "DefiLlama", "-", $TS, $TS, "fixture: annual revenue base"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "spread warn and counterfactual facts pass report --done when BRIEF discloses them" 0
for sec in 结论 同业对照 必须知道; do
    cr_eq "BRIEF $sec section carries mandatory spread warning when warn" "1" \
        "$(awk -v s="## $sec" '$0 == s {on=1; next} /^## /{on=0} on && /入样同业倍数跨度/ {n++} END {print n+0}' "$RUN_DIR/BRIEF.md")"
done
cr_eq "BRIEF 同业对照 carries 排除前后对照·目标价 with unexcluded 400/420 美元" "1" \
    "$(awk '/^## 同业对照/{on=1;next} /^## /{on=0} on && /^- 排除前后对照·目标价.*不排除 400\.00 美元.*不排除 420\.00 美元/{n++} END {print n+0}' "$RUN_DIR/BRIEF.md")"
cr_eq "BRIEF 同业对照 carries 排除前后对照·同业中位 with unexcluded 20/16/20 倍" "1" \
    "$(awk '/^## 同业对照/{on=1;next} /^## /{on=0} on && /^- 排除前后对照·同业中位.*\/ 20\.00 倍；收入 .* \/ 16\.00 倍；持币人收入 .* \/ 20\.00 倍。/{n++} END {print n+0}' "$RUN_DIR/BRIEF.md")"
cr_has "REPORT ch5 rendered by report --done also shows spread warning" "$RUN_DIR/REPORT.md" \
    '^- 入样同业倍数跨度 >10×.*两家均值'
cr_has "REPORT ch5 rendered by report --done also shows counterfactual table" "$RUN_DIR/REPORT.md" \
    '^\| 第 1 法目标价 \| [^|]+ \| 400\.00 美元 \[测算\] \|'
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief passes and prints BRIEF carrying spread and counterfactual disclosures" 0
cr_out "ctl brief stdout carries the spread warning" '入样同业倍数跨度 >10×'
cr_out "ctl brief stdout carries the counterfactual target line" '排除前后对照·目标价'

# ---- holder_share tier soft-band warning lines in BRIEF 结论 / 必须知道 and REPORT ch5, and peer exclude
# reason_code display in BRIEF/REPORT exclusion bullet (legacy notes without reason_code covered above).
seed_tier_code_fixture() { # <valuation_holder_share_tier value> <peer_excluded_p03 note>
    seed with
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(peers_append facts_upsert reseal);
        my ($run, $hsw_v, $excl_note) = @ARGV;
        my $TS = "2026-12-09T00:00:00Z";
        peers_append($run,
            ["akash-network", "akash", "按量出售 GPU 算力租赁市场"],
            ["render-network-bme", "render-network-bme", "RENDER 燃烧结算"],
            ["morpheusai", "morpheusai", "费用腿记 stETH 存款收益而非推理扣费"]);
        facts_upsert($run,
            ["tp_method1", 66, "USD", "测算", "-", $TS, $TS, "inputs: mult_fees"],
            ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target"],
            ["p01_market_cap", 100, "USD", "CoinGecko", "-", $TS, $TS, ""],
            ["p02_market_cap", 200, "USD", "CoinGecko", "-", $TS, $TS, ""],
            ["p03_market_cap", 400, "USD", "CoinGecko", "-", $TS, $TS, ""],
            ["p01_mult_fees", 10, "倍", "测算", "-", $TS, $TS, ""],
            ["p02_mult_fees", 20, "倍", "测算", "-", $TS, $TS, ""],
            ["p03_mult_fees", 40, "倍", "测算", "-", $TS, $TS, ""],
            ["peer_median_mult_fees", 15, "倍", "测算", "-", $TS, $TS,
             "inputs: p01_mult_fees,p02_mult_fees；同业 2 个（p01,p02）；离群: 无"],
            ["holder_share_tier", "B", "-", "测算", "-", $TS, $TS, "tier=B; band=40-75"],
            ["valuation_holder_share_tier", $hsw_v, "-", "测算", "-", $TS, $TS,
             $hsw_v eq "warn"
                ? "holder_share 档位区间偏离提示：所选 B 档（承诺比例但可调）允许区间 40%–75%，但当前 holder_share=20% 超出该区间（软约束不拒写，不改公式与目标价）"
                : "holder_share 档位核对：50% 在所选 B 档（承诺比例但可调）允许区间 40%–75% 内"],
            ["peer_excluded_p03", 1, "-", "测算", "-", $TS, $TS, $excl_note]);
        reseal($run);
    ' "$RUN_DIR" "$1" "$2"
    cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
}
bsec_count() { # <section title> <ERE>: matching lines inside BRIEF "## <section title>"
    awk -v s="## $1" -v pat="$2" 'index($0, s) == 1 { on = 1; next } on && /^## / { on = 0 } on && $0 ~ pat { n++ } END { print n + 0 }' "$RUN_DIR/BRIEF.md"
}

seed_tier_code_fixture "warn" "reason_code=yield_interest; refs=p03_fees_1y; exclude_reason=费用为质押收益而非推理扣费，与主体口径不可比"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "tier warn and coded exclusion fixture passes report --done (incl. brief_gate_checks)" 0
cr_eq "BRIEF 结论 carries holder_share tier band deviation line when warn" "1" "$(bsec_count 结论 'holder_share 档位区间偏离')"
cr_eq "BRIEF 必须知道 also carries holder_share tier band deviation line when warn" "1" "$(bsec_count 必须知道 'holder_share 档位区间偏离')"
cr_eq "REPORT ch5 carries holder_share tier band deviation line when warn" "1" \
    "$(chap "$RUN_DIR/REPORT.md" 5 | grep -c 'holder_share 档位区间偏离' || true)"
exp_excl_line="- 同业未入样（口径排除）：p03（理由码 yield_interest：费用为质押收益而非推理扣费，与主体口径不可比）（不进入同业中位、市值加权与第一法倍数样本，单家倍数仅作展示）。"
cr_eq "BRIEF exclusion bullet prints reason_code inline with verbatim reason" "1" \
    "$(grep -cF -- "$exp_excl_line" "$RUN_DIR/BRIEF.md" || true)"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief exits 0 on warn and coded exclusion ledger" 0
cr_out "ctl brief stdout includes holder_share tier warning" 'holder_share 档位区间偏离'
cr_out "ctl brief stdout includes coded exclusion bullet" '理由码 yield_interest：费用为质押收益而非推理扣费'

seed_tier_code_fixture "ok" "reason_code=other; refs=p03_fees_1y; exclude_reason=跨链结算与链下批发收入混合口径不同于链上按量付费"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "in-band ok plus other-code exclusion passes report --done on fresh run" 0
cr_eq "other reason_code carries 兜底待人工复核 marker in BRIEF exclusion bullet" "1" \
    "$(grep -cF -- 'p03（理由码 other·兜底待人工复核：跨链结算与链下批发收入混合口径不同于链上按量付费）' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "in-band ok removes holder_share tier warning from BRIEF 结论" "0" "$(bsec_count 结论 'holder_share 档位区间偏离')"
cr_eq "in-band ok removes holder_share tier warning from BRIEF 必须知道" "0" "$(bsec_count 必须知道 'holder_share 档位区间偏离')"

# ---- BRIEF n.d. flattening (plain_fact_disp + main_conclusion_fields) passes brief_gate_checks via report --done
seed with
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["tp_target", "n.d.", "USD", "测算", "-", $TS, $TS, "源不可用（缺：circ_supply）"],
        ["upside_base", "n.d.", "%", "测算", "-", $TS, $TS, "源不可用（没有可采用的目标价）"],
        ["tp_method1", "n.d.", "USD", "测算", "-", $TS, $TS, "源不可用（缺：fees_1y,revenue_1y）"],
        ["tp_method2", "n.d.", "USD", "测算", "-", $TS, $TS, "检索范围内未发现（同业持币人收入序列为空）"],
        ["tp_selected_method", "n.d.", "-", "测算", "-", $TS, $TS, "源不可用（没有可采用的目标价）"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:v01}}；{{claims:c01}}。"
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "report --done (with brief_gate_checks) passes when tp_target is n.d. with flattened reason" 0
cr_eq "BRIEF 主结论目标价与空间 n.d. 均压平为 源不可用：…" "1" \
    "$(grep -cE '目标价 n\.d\.（源不可用：缺 circ_supply） · 空间 n\.d\.（源不可用：没有可采用的目标价）' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "BRIEF 两法行 plain_fact_disp 同时压平源不可用与检索范围内未发现备注" "1" \
    "$(grep -cF -- '- 第 1 法目标价 n.d.（源不可用：缺 fees_1y,revenue_1y） · 第 2 法目标价 n.d.（检索范围内未发现：同业持币人收入序列为空）' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "整份 BRIEF 不再出现 n.d.（源不可用（ 双层括号" "0" \
    "$(grep -cF -- 'n.d.（源不可用（' "$RUN_DIR/BRIEF.md" || true)"
cr_eq "整份 BRIEF 不再出现 n.d.（检索范围内未发现（ 双层括号" "0" \
    "$(grep -cF -- 'n.d.（检索范围内未发现（' "$RUN_DIR/BRIEF.md" || true)"
cr_run bash "$ctl" brief "$RUN_ID"
cr_rc "ctl brief prints flattened n.d. BRIEF without rewriting" 0
