# 91_report_render_unit.sh — the report rendering on a run carried to 风险完成 (state seeded straight
# through Ledger.pm): report <运行编号> exits 0, REPORT.md starts with `# <问题>`, carries the ten
# headings verbatim and ends with 研究记录，不构成投资建议; the same ledger renders byte for byte the
# same twice; every placeholder spelling renders to the exact string the contract works out from the
# ledger tables — a valued raw fact row as 值 单位 [披露][nNN] (display-rounded), one whose provider and
# endpoint has no source row as bare [披露], a 测算 row as 值 单位 [测算] with a unitless value carrying no
# unit word, an n.d. row as n.d.（理由） (redundant 源不可用（…） flattened to 源不可用：…, non-源不可用 notes verbatim), a confirmed claim short label without a flag as cNN（已确认）[披露][nNN],
# an unverified one as cNN（未核验）[媒体][nNN], a flagged one as cNN（已确认；标注）[媒体][nNN], a
# 检索范围内未发现 claim without a source number (fixture source 闸门), and the judgment kinds thesis, signpost, scenario,
# catalyst, assumption, ruling, rating and execution card each to the contract's shape; chapter 10
# lists exactly the sources the body cites, one line each in the contract's format; a run without an
# execution card renders chapter 8 as the single line （尚未登记执行卡）. Expected values are
# hand-copied from docs/design/pipeline.md §3 (the sixth command surface, the placeholder rendering
# and the chapter tables). Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # nothing here fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

chap() { awk -v h="## $2. " 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on' "$RUN_DIR/REPORT.md"; }
chap_has() { # <assertion> <chapter> <ERE>: a line of that chapter matches
    chap "$RUN_DIR/REPORT.md" "$2" | grep -Eq -- "$3" \
        || cr_fail "$1" "want a line matching: $3" "in chapter $2"
    printf 'ok   %s\n' "$1"
}
today="$(date -u +%F)"

# ---- the fixture: a ledger carrying every placeholder kind, the run at 风险完成
cr_run bash "$ctl" init "渲染单测：这份资产的报告" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert claims_append judgments_append state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["market_cap", 1000, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", $TS, $TS, ""],
        ["price", 55, "USD", "测算", "-", $TS, $TS, "inputs: price_binance,price_coingecko,price_llama"],
        ["tp_target", 66, "USD", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
        ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target；跟: r01（裁定）"],
        ["valuation_window_days", 365, "天", "测算", "-", $TS, $TS, "inputs: valuation_window；近 365 天实绩"],
        ["upside_base", 20, "%", "测算", "-", $TS, $TS, "inputs: tp_base,price"],
        ["compare_30d_tp_method1", 54, "USD", "测算", "-", $TS, $TS, "inputs: compare_30d"],
        ["compare_30d_tp_method2", 70, "USD", "测算", "-", $TS, $TS, "inputs: compare_30d"],
        ["compare_90d_tp_method1", 60, "USD", "测算", "-", $TS, $TS, "inputs: compare_90d"],
        ["compare_90d_tp_method2", 72, "USD", "测算", "-", $TS, $TS, "inputs: compare_90d"],
        ["z_1d", 0.5, "-", "测算", "-", $TS, $TS, "inputs: closes"],
        ["beta_90d", 0.279656322752046, "-", "测算", "-", $TS, $TS, "inputs: closes,btc_closes"],
        ["max_supply", "n.d.", "枚", "CoinGecko", "/api/v3/coins/{id}", $TS, $TS, "检索范围内未发现（响应无 max_supply）"],
        ["non_circulating", 123, "枚", "测算", "-", $TS, $TS, "inputs: total_supply,circ_supply"]);
    claims_append($run,
        ["inflation", "年化排放约 2.7%", "https://docs.example/hip", "-", "已确认"],
        ["unlocks", "回购开关存在", "https://docs.example/news", "-", "未核验"],
        ["value_capture", "质押收益归协议", "质押文档", "-", "已确认"]);
    Ledger::claims_import_verify($run, "c01", ["已确认", "research:r1/c01", "ok", "attested", "-"],
        "c02", ["未核验", "-", "-", "-", "-"], "c03", ["已确认", "-", "pending", "press", "引句未核对"]);
    claims_append($run, ["inflation", "检索范围内未发现", "闸门", "-", "检索范围内未发现"]);
    # the uncited source: its own provider and endpoint, registered last so it takes n05, and no
    # chapter text ever references it
    facts_upsert($run, ["ath", 70, "USD", "CoinGecko", "/api/v3/coins/hyperliquid/history", $TS, $TS, ""]);
    judgments_append($run,
        ["thesis", "-", "论点一：费用增长支撑估值", "-", "-", "-", "-", "-", "-", "c01", "-", $TS],
        ["signpost", "t01", "-", "近 30 天协议费用", "低于 1 亿美元", "每月 5 日公布后", "-", "-", "-", "t01", "-", $TS],
        ["catalyst", "-", "下一次解锁", "-", "-", "-", "2027-03-01", "https://docs.example/unlock", "medium", "-", "-", $TS],
        ["assumption", "-", "收入增速=20（依据：同行增速）", "revenue_growth", "20", "-", "-", "-", "-", "c01", "-", $TS],
        ["scenario", "-", "base：延续现状", "revenue,multiple", "1,1", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
        ["ruling", "-", "目标价跟第 1 法；另一法折价的原因：费用口径更保守", "tp_method1,tp_method2", "1", "-", "-", "-", "-", "tp_method1;tp_method2", "-", $TS],
        ["rating", "-", "买入（目标空间 20%）", "upside_base", "20", "12 个月后", "-", "references/valuation.md", "-", "tp_base;price", "-", $TS],
        ["execution", "t01", "入场 50-52；证伪位 45；再评估 e01", "50-52", "45", "-", "-", "-", "-", "low_55d;s01;e01", "-", $TS]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
    # a valued raw row whose provider and endpoint has no source row: written straight into the table,
    # so the render must fall back to the bare [披露] without a source number
    open my $h, ">>", "$run/facts.tsv" or die $!;
    print {$h} "volume_24h\t9876543\tUSD\tBinance\t/api/v3/ticker\t$TS\t$TS\t\n";
    close $h;
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "摘要：{{judgments:v01}}；执行 {{judgments:x01}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 2 --text "商业模式：{{claims:c01}}；{{facts:market_cap}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 3 --text "代币经济学：{{claims:c02}}；{{claims:c03}}；{{claims:c04}}；{{facts:max_supply}}；{{facts:non_circulating}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 4 --text "行情：现价 {{facts:price}}；标准分 {{facts:z_1d}}；Beta {{facts:beta_90d}}；成交额 {{facts:volume_24h}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 5 --text "估值：{{judgments:r01}}；{{judgments:a01}}；目标 {{facts:tp_target}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 6 --text "情景：{{judgments:b01}}；路标 {{judgments:s01}}。"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 7 --text "风险见下表；催化 {{judgments:e01}}；论点 {{judgments:t01}}。"

# ---- the render itself
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "report exits 0" 0
cr_file "REPORT.md is rendered into the run directory" "$RUN_DIR/REPORT.md"
cr_eq "the first line is the question verbatim" "# 渲染单测：这份资产的报告" "$(head -n 1 "$RUN_DIR/REPORT.md")"
cr_eq "the ten headings appear once each in order" \
    "## 1. 投资摘要 ## 2. 资产与商业模式 ## 3. 代币经济学 ## 4. 行情与市场结构 ## 5. 估值与目标价 ## 6. 情景与路标 ## 7. 风险扫描 ## 8. 执行卡 ## 9. 覆盖范围与局限 ## 10. 来源" \
    "$(grep -E '^## [0-9]+\. ' "$RUN_DIR/REPORT.md" | paste -sd' ' -)"
cr_eq "the last line is the closing sentence" "研究记录，不构成投资建议" "$(grep -v '^[[:space:]]*$' "$RUN_DIR/REPORT.md" | tail -n 1)"
cp "$RUN_DIR/REPORT.md" "$tmp/render1.md"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "rendering again exits 0" 0
cr_eq "the same ledger renders byte for byte the same twice" "same" \
    "$(cmp -s "$tmp/render1.md" "$RUN_DIR/REPORT.md" && echo same || echo differs)"
cr_eq "no placeholder spelling survives into the report" 0 "$(grep -c '{{' "$RUN_DIR/REPORT.md")"

# ---- every placeholder renders to the exact string the contract works out
chap_has "a valued raw fact row renders 值 单位 [披露][nNN]" 2 '1000 美元 \[披露\]\[n01\]'
chap_has "a raw row without a source row renders the bare [披露]" 4 '9876543 美元 \[披露\]'
chap_has "a 测算 row renders display-rounded 值 单位 [测算]" 4 '55\.00 美元 \[测算\]'
chap_has "a unitless value carries no unit word" 4 '0\.5 \[测算\]'
chap_has "a long-decimal unitless fact renders 4 display decimals without trailing zeros" 4 'Beta 0\.2797 \[测算\]'
chap_has "an n.d. row renders flattened n.d.（检索范围内未发现：理由）" 3 'n\.d\.（检索范围内未发现：响应无 max_supply）'
chap_has "a confirmed claim short label renders （已确认）[披露][nNN]" 2 'c01（已确认）\[披露\]\[n02\]'
chap_has "an unverified claim short label renders （未核验）[媒体][nNN]" 3 'c02（未核验）\[媒体\]\[n03\]'
chap_has "a confirmed claim with a flag short label renders （已确认；标注）[媒体][nNN]" 3 'c03（已确认；引句未核对）\[媒体\]\[n04\]'
chap_has "the gate-written row short label renders without a source number" 3 'c04（检索范围内未发现）\[媒体\]'
chap_has "a thesis renders its text" 7 '论点 论点一：费用增长支撑估值。'
chap_has "a signpost renders 观测量 → 阈值（时点）" 6 '近 30 天协议费用 → 低于 1 亿美元（每月 5 日公布后）'
chap_has "a scenario renders 名称：经营假设（收入 r、倍数 m）" 6 'base：延续现状（收入 1、倍数 1）'
chap_has "a catalyst renders its 内容" 7 '下一次解锁'
chap_has "the catalyst table carries the registered date" 6 '\| 2027-03-01 \|'
chap_has "chapter 9 coverage table says why a category is uncovered" 9 '\| contracts \| 未覆盖 \| 未登记发现，也未登记覆盖 \|'
chap_has "a script-computed category with no risk row says so" 9 '\| liquidity \| 有记录 \| 行情脚本已算（volume_24h），未登记为发现或覆盖 \|'
chap_has "an assumption renders its 内容" 5 '收入增速=20（依据：同行增速）'
chap_has "a ruling renders its 内容" 5 '目标价跟第 1 法；另一法折价的原因：费用口径更保守'
chap_has "a rating renders its short 内容" 1 '买入（目标空间 20%）'
chap_has "ch1 carries the band legend as its own row" 1 '评级口径'
chap_has "ch1 labels the default valuation window" 1 '默认窗口：365d'
chap_has "ch1 carries the multi-horizon table header" 1 '\| 对照项 \| 业绩窗口 \| 目标价 \| 较现价 \| 评级 \|'
cr_eq "REPORT ch1 horizon table has blank lines before and after (not glued to text)" "1" \
    "$(chap "$RUN_DIR/REPORT.md" 1 | awk 'BEGIN{p=0;q=0} /^$/{b=1; next} /^\| 对照项 \| 业绩窗口 \|/{if(b) p=1} /^主结论跟默认窗/{if(b) q=1} {b=0} END{print (p&&q)?"1":"0"}')"
chap_has "ch1 short row uses compare_30d method1 against spot" 1 '\| 短期 \| 30d 年化 \| 54\.00 美元 \| -1\.82% \| 中性 \|'
chap_has "ch1 medium row uses compare_90d method1 against spot" 1 '\| 中期 \| 90d 年化 \| 60\.00 美元 \| 9\.09% \| 增持 \|'
chap_has "ch1 structure row follows the default window" 1 '\| 结构 \| 365d 实绩 \| 66\.00 美元 \| 20\.00% \| 买入 \|'
chap_has "ch1 structure row is not a missing-key n.d." 1 '结构'
cr_eq "ch1 structure does not say 账本无 compare_365d" "0" \
    "$(chap "$RUN_DIR/REPORT.md" 1 | grep -c '账本无 compare_365d' || true)"
chap_has "ch1 says other windows are对照 only" 1 '表内其它窗口只作对照（窗口为业绩统计口径，非持有期）'
chap_has "an execution card renders its 内容" 1 '入场 50-52；证伪位 45；再评估 e01'
chap_has "chapter 8 leads with the card's 内容 verbatim" 8 '^入场 50-52；证伪位 45；再评估 e01$'
chap_has "chapter 8's table carries the card fields" 8 '失效条件'

# ---- chapter 10: exactly the cited sources, in the contract's format
ch10="$(chap "$RUN_DIR/REPORT.md" 10)"
cr_eq "chapter 10 lists exactly the sources the body cites" "[n01] [n02] [n03] [n04]" \
    "$(for n in 1 2 3 4 5 6 7 8 9; do chap "$RUN_DIR/REPORT.md" "$n"; done | grep -o '\[n[0-9][0-9]\]' | sort -u | paste -sd' ' -)"
cr_eq "chapter 10's first line is the contract's format for the first-hand row" \
    "[n01] 〔一手〕CoinGecko · /api/v3/coins/hyperliquid · 发布日 -；检索于 2026-12-09 · -" \
    "$(printf '%s\n' "$ch10" | sed -n 1p)"
cr_eq "chapter 10's second line is the contract's format for a second-hand row with a url" \
    "[n02] 〔二手〕- · https://docs.example/hip · 发布日 -；检索于 $today · https://docs.example/hip" \
    "$(printf '%s\n' "$ch10" | sed -n 2p)"
cr_eq "chapter 10's fourth line keeps a non-http source's url at -" \
    "[n04] 〔二手〕- · 质押文档 · 发布日 -；检索于 $today · -" \
    "$(printf '%s\n' "$ch10" | sed -n 4p)"
cr_eq "chapter 10 has no line for the uncited ath source" 0 "$(printf '%s\n' "$ch10" | grep -c 'history')"

# ---- a run without an execution card: chapter 8 is the single explanatory line
cr_run bash "$ctl" init "渲染单测：没有执行卡" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert judgments_append state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run, ["price", 55, "USD", "测算", "-", $TS, $TS, "inputs: x"]);
    judgments_append($run, ["thesis", "-", "论点一", "-", "-", "-", "-", "-", "-", "c01", "-", $TS]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "the card-less run renders exits 0" 0
cr_eq "chapter 8 without a card is exactly the explanatory line" "1|（尚未登记执行卡）" \
    "$(chap "$RUN_DIR/REPORT.md" 8 | grep -c .)|$(chap "$RUN_DIR/REPORT.md" 8 | grep .)"

# ---- the Fear and Greed reading: a ledger without it says so on every row; one with it lists the reading
# (hand-worked: 5 against 12 seven days back is a change of -7) and says what the reading is not
chap_has "a ledger without the reading lists the latest reading as n.d." 4 '^\| 最新读数 \| n\.d\.（未入账） \| - \|$'
chap_has "a ledger without the reading lists the mean as n.d. too" 4 '^\| 近 30 天均值 \| n\.d\.（未入账） \| - \|$'
chap_has "a ledger without the reading keeps sentiment uncovered in chapter 9" 9 '^情绪与仓位：未覆盖（恐惧与贪婪指数未入账）'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["fear_greed", 5, "点", "Alternative.me", "/fng/", "2026-12-10T00:00:00Z", $TS, "全市场情绪"],
        ["fear_greed_class", "Extreme Fear", "档", "Alternative.me", "/fng/", "2026-12-10T00:00:00Z", $TS, ""],
        ["fear_greed_7d_ago", 12, "点", "Alternative.me", "/fng/", "2026-12-03T00:00:00Z", $TS, ""],
        ["fear_greed_chg_7d", -7, "点", "测算", "-", $TS, $TS, ""],
        ["fear_greed_avg_30d", 24.5, "点", "测算", "-", $TS, $TS, ""]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "the run with a sentiment reading renders" 0
chap_has "the latest reading renders with its band in Chinese and its day" 4 '^\| 最新读数 \| 5\.00（极度恐惧） \| 2026-12-10 \|$'
chap_has "the reading seven days back renders with its day" 4 '^\| 7 天前 \| 12\.00 \| 2026-12-03 \|$'
chap_has "the change against seven days back renders without a day" 4 '^\| 较 7 天前的变化 \| -7\.00 \| - \|$'
chap_has "the thirty-day mean renders without a day" 4 '^\| 近 30 天均值 \| 24\.50 \| - \|$'
chap_has "chapter 4 says the reading is the market's and reaches no valuation" 4 '不是本资产的情绪.*不进估值与评级'
chap_has "chapter 9 names the reading and keeps positioning uncovered" 9 '^情绪与仓位：情绪只取全市场的恐惧与贪婪指数（最新读数 5\.00，极度恐惧，截至 2026-12-10；Alternative\.me 口径，不是本资产的情绪）；资金费率与未平仓量未取，仓位未覆盖。$'
cr_eq "chapter 9 prints a single emotion line when the reading is present" "1" \
    "$(chap "$RUN_DIR/REPORT.md" 9 | grep -c '情绪与仓位' | tr -d ' ')"

# ---- a degraded verification: chapter 9 discloses non-independence next to coverage
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "thesis_verify", "源不可用（未装 research：/nonexistent/research_ctl.sh）");
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "the degraded run renders" 0
chap_has "chapter 9's coverage line carries the reason" 9 '覆盖范围：核验 源不可用（未装 research：'
chap_has "chapter 9 discloses driver self-check non-independence" 9 '^核验未独立（驱动者自查）：'
chap_has "chapter 9 forbids writing only 核验 ok" 9 '不得仅写核验 ok'

# ---- ok（非独立） also gets the same disclosure
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "thesis_verify", "ok（非独立）");
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "the ok（非独立） run renders" 0
chap_has "ok（非独立） coverage line carries the verdict" 9 '覆盖范围：核验 ok（非独立）'
chap_has "ok（非独立） also discloses driver self-check" 9 '^核验未独立（驱动者自查）：'

# ---- short primary window: structure row reads compare_365d_*, never 「账本无 compare_365d_*」
cr_run bash "$ctl" init "渲染单测：短窗结构对照" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert judgments_append state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["price", 55, "USD", "测算", "-", $TS, $TS, "inputs: price_binance"],
        ["tp_target", 80, "USD", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
        ["tp_selected_method", 1, "-", "测算", "-", $TS, $TS, "inputs: tp_target；跟: 取两法中较低者"],
        ["valuation_window_days", 30, "天", "测算", "-", $TS, $TS, "inputs: valuation_window；近 30 天之和年化"],
        ["upside_base", 45.4545, "%", "测算", "-", $TS, $TS, "inputs: tp_base,price"],
        ["compare_30d_tp_method1", 80, "USD", "测算", "-", $TS, $TS, "inputs: compare_30d"],
        ["compare_90d_tp_method1", 70, "USD", "测算", "-", $TS, $TS, "inputs: compare_90d"],
        ["compare_365d_tp_method1", 66, "USD", "测算", "-", $TS, $TS, "inputs: compare_365d"],
        ["compare_365d_tp_method2", 72, "USD", "测算", "-", $TS, $TS, "inputs: compare_365d"]);
    judgments_append($run,
        ["rating", "-", "买入（目标空间 45.4545%）", "upside_base", "45.4545", "12 个月后", "-",
         "references/valuation.md", "-", "tp_base;price", "-", $TS]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "short-window structure fixture renders" 0
chap_has "short-window structure row uses compare_365d method1" 1 '\| 结构 \| 365d 实绩 \| 66\.00 美元 \| 20\.00% \| 买入 \|'
cr_eq "short-window structure does not say 账本无 compare_365d" "0" \
    "$(chap "$RUN_DIR/REPORT.md" 1 | grep -c '账本无 compare_365d' || true)"

# ---- the chapter 9 coverage table: every category says what it has, what was checked, or why it is empty
cr_run bash "$ctl" init "渲染单测：覆盖表说明列" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(risks_write state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    risks_write($run,
        ["contracts", "有记录", "升级多签可能改写权限", "https://docs.example/audit", "high", "t01", $TS],
        ["contracts", "有记录", "预言机喂价依赖单一节点", "https://docs.example/oracle", "medium", "t01", $TS],
        ["regulatory", "检索范围内未发现", "查过：SEC 与 CFTC 的公开文件", "-", "-", "-", $TS]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "coverage-note fixture renders" 0
chap_has "a category with findings says how many rows it has" 9 '\| contracts \| 有记录 \| 2 条记录，见第 7 章 \|'
chap_has "a category with a coverage row says what was checked" 9 '\| regulatory \| 检索范围内未发现 \| 查过：SEC 与 CFTC 的公开文件 \|'
chap_has "a scriptable category with nothing says the script can compute it" 9 '\| correlation \| 未覆盖 \| 行情脚本可算（beta_90d、corr_90d），本运行未入账 \|'

# ---- chapter 5 peer comps table and basis lines: median cells carry leg n and peers.tsv basis is printed verbatim
cr_run bash "$ctl" init "渲染单测：同业 basis 与分腿样本数" --asset VVV
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(peers_append facts_upsert state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    peers_append($run,
        ["akash-network", "akash", "按量出售 GPU 算力租赁市场；Llama 费用记用户 lease 支出（低置信度）"],
        ["render-network-bme", "render-network-bme", "RENDER 燃烧结算；Fees 由燃烧额反推毛支出（中置信度）"],
        ["morpheusai", "morpheusai", "费用腿记 stETH 存款收益而非推理扣费（低置信度）"]);
    facts_upsert($run,
        # hand-picked mcap / multiples: implied denominators are clean integers (fees: 10,10,10; rev: 5,5,16;
        # tvl: only p01=50). Aggregate fees = 700/30 = 23.33 -> 23.3 (NOT multiple-weighted 21000/700 = 30.0);
        # aggregate rev = 700/26 = 26.92 -> 26.9; aggregate tvl = 100/50 = 2.0 (p01 mcap only in both sums).
        # holders_revenue: p01=10, p02=25, p03=40 -> median = 25 (n=3); aggregate = (100+200+400)/(100/10+200/25+400/40)
        # = 700/(10+8+10) = 700/28 = 25.0 (n=3). Subject mult_holders_revenue = 8.5 -> 8.5 倍.
        ["mult_holders_revenue", 8.5, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_mult_holders_revenue", 10, "倍", "测算", "-", $TS, $TS, ""],
        ["p02_mult_holders_revenue", 25, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_holders_revenue", 40, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_market_cap", 100, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p02_market_cap", 200, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p03_market_cap", 400, "USD", "CoinGecko", "-", $TS, $TS, ""],
        ["p01_mult_fees", 10, "倍", "测算", "-", $TS, $TS, ""],
        ["p02_mult_fees", 20, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_fees", 40, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_mult_revenue", 20, "倍", "测算", "-", $TS, $TS, ""],
        ["p02_mult_revenue", 40, "倍", "测算", "-", $TS, $TS, ""],
        ["p03_mult_revenue", 25, "倍", "测算", "-", $TS, $TS, ""],
        ["p01_mult_tvl", 2, "倍", "测算", "-", $TS, $TS, ""],
        ["peer_median_mult_fees", 45.3938, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_mult_fees,p02_mult_fees,p03_mult_fees；同业 3 个（p01,p02,p03）；离群: 无"],
        ["peer_median_mult_revenue", 95.0923, "倍", "测算", "-", $TS, $TS,
         "inputs: p02_mult_revenue,p03_mult_revenue；同业 2 个（p02,p03）；离群: 无"],
        ["peer_median_mult_tvl", 1.02, "倍", "测算", "-", $TS, $TS,
         "inputs: p03_mult_tvl；同业 1 个（p03）；离群: 无"],
        ["peer_median_mult_holders_revenue", 25, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_mult_holders_revenue,p02_mult_holders_revenue,p03_mult_holders_revenue；同业 3 个（p01,p02,p03）；离群: 无"],
        ["mult_holders_revenue_fdv", 20.5, "倍", "测算", "-", $TS, $TS,
         "inputs: fdv,holders_revenue_30d"],
        ["valuation_window_days", 365, "天", "测算", "-", $TS, $TS, ""]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "peer-basis fixture renders" 0
# expected cells from brief_mult (%.1f): 45.3938 -> 45.4, 95.0923 -> 95.1, 1.02 -> 1.0; n from each median's peer list (3, 2, 3, 1)
chap_has "chapter 5 peer comps table header includes holders_revenue column" 5 \
    '^\| 资产 \| 市值 \| 费用倍数 \| 收入倍数 \| 持币人收入倍数 \| TVL倍数 \|$'
chap_has "chapter 5 p01 row shows holders_revenue cell in its own column" 5 \
    '^\| AKASH-NETWORK \| [^|]+ \| 10\.0 倍 \| 20\.0 倍 \| 10\.0 倍 \| 2\.0 倍 \|$'
chap_has "chapter 5 median row carries each leg's sample count" 5 \
    '\| 同业中位 \| — \| 45\.4 倍（n=3） \| 95\.1 倍（n=2） \| 25\.0 倍（n=3） \| 1\.0 倍（n=1） \|'
# 市值加权 cells now carry their own contributing peer count n: fees has 3 peers (100/10+200/20+400/40=30,
# 700/30 -> 23.3), revenue also sums all 3 here (100/20+200/40+400/25=26, 700/26=26.92 -> 26.9, so n=3 even
# though this hand-seeded median note lists 2), holders_revenue = 700/28 = 25.0 (n=3), tvl sums only p01 (m=2, others absent: n=1, 100/50=2.0).
chap_has "chapter 5 市值加权 row is aggregate sum(mcap)/sum(denominator) with per-leg sample n" 5 \
    '\| 市值加权 \| — \| 23\.3 倍（n=3） \| 26\.9 倍（n=3） \| 25\.0 倍（n=3） \| 2\.0 倍（n=1） \|'
chap_has "chapter 5 prints p01 basis verbatim" 5 \
    '^- p01 AKASH-NETWORK basis：按量出售 GPU 算力租赁市场；Llama 费用记用户 lease 支出（低置信度）$'
chap_has "chapter 5 prints p02 basis verbatim" 5 \
    '^- p02 RENDER-NETWORK-BME basis：RENDER 燃烧结算；Fees 由燃烧额反推毛支出（中置信度）$'
chap_has "chapter 5 prints p03 basis verbatim" 5 \
    '^- p03 MORPHEUSAI basis：费用腿记 stETH 存款收益而非推理扣费（低置信度）$'
chap_has "chapter 5 multiple register labels holders_revenue median in Chinese" 5 \
    '^\| 同业中位 · 持币人收入 \|'
chap_has "chapter 5 multiple register labels holders_revenue_fdv in Chinese" 5 \
    '· 持币人收入\(FDV\) \|'
chap_has "chapter 5 valuation basis line states method 2 uses holder-share economic flow and holders_revenue multiple" 5 \
    '估值历史口径：近 365 天.*第二法用 holder_share 折算的持有人经济流与同业持币人收入倍数'

# ---- excluded peers and stale legs are labelled 未入样 on the peer's own rows without touching basis bullets
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["peer_excluded_p03", 1, "-", "测算", "-", $TS, $TS,
         "exclude_reason=费用是质押收益而非推理扣费，与主体口径不可比"],
        ["p01_mult_revenue", 20, "倍", "测算", "-", $TS, $TS,
         "inputs: p01_market_cap,p01_revenue_1y；序列陈旧，未进中位"],
        ["p02_mult_holders_revenue", 25, "倍", "测算", "-", $TS, $TS,
         "inputs: p02_market_cap,p02_holders_revenue_1y；序列陈旧，未进中位"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "render with excluded peer and stale leg exits 0" 0
chap_has "excluded p03 row marks fees cell 未入样 while keeping the multiple for reference" 5 \
    '\| MORPHEUSAI \| [^|]+ \| 40\.0 倍（未入样） \|'
chap_has "excluded p03 row marks holders_revenue cell 未入样 too" 5 \
    '\| MORPHEUSAI \| [^|]+ \| [^|]+ \| [^|]+ \| 40\.0 倍（未入样） \|'
chap_has "stale revenue leg marks p01 revenue cell 陈旧未入样 only on that leg" 5 \
    '\| AKASH-NETWORK \| [^|]+ \| 10\.0 倍 \| 20\.0 倍（陈旧未入样） \|'
chap_has "stale holders_revenue leg marks p02 holders_revenue cell 陈旧未入样 while fees and revenue stay normal" 5 \
    '\| RENDER-NETWORK-BME \| [^|]+ \| 20\.0 倍 \| 40\.0 倍 \| 25\.0 倍（陈旧未入样） \|'
chap_has "p01 fees cell has no stale tag when only its revenue leg is stale" 5 \
    '\| AKASH-NETWORK \| [^|]+ \| 10\.0 倍 \|'
chap_has "chapter 5 names excluded p03 and its verbatim reason outside basis line" 5 \
    '^- .*未入样.*p03.*费用是质押收益而非推理扣费，与主体口径不可比'
# Independent hand calc after p03 excluded, p01 stale on revenue, p02 stale on holders_revenue:
#   fees agg: p01+p02 -> mc 300, denom 10+10=20 -> 15.0 (n=2);
#   revenue agg: p02 only (p01 stale on rev, p03 excluded) -> mc 200, denom 200/40=5 -> 40.0 (n=1);
#   holders_revenue agg: p01 only (p03 excluded, p02 stale on hr) -> mc 100, denom 100/10=10 -> 10.0 (n=1);
#   tvl agg: p01 only -> mc 100, denom 50 -> 2.0 (n=1).
chap_has "chapter 5 市值加权 aggregates exclude excluded peers and each leg's stale peers" 5 \
    '^\| 市值加权 \| — \| 15\.0 倍（n=2） \| 40\.0 倍（n=1） \| 10\.0 倍（n=1） \| 2\.0 倍（n=1） \|'
chap_has "chapter 5 stale-leg bullet names p02 holders_revenue leg in Chinese" 5 \
    '^- 未入样（序列陈旧）：.*p02 持币人收入腿'
chap_has "p03 basis line itself stays verbatim" 5 \
    '^- p03 MORPHEUSAI basis：费用腿记 stETH 存款收益而非推理扣费（低置信度）$'

# ---- spread warning and exclude counterfactual disclosures on REPORT ch5 (script-rendered from facts)
cr_eq "chapter 5 omits counterfactual table when no_exclude facts are absent" "0" \
    "$(chap "$RUN_DIR/REPORT.md" 5 | awk '/排除前后对照/{n++} END {print n+0}')"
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
        ["no_exclude_tp_method2", 420, "USD", "测算", "-", $TS, $TS, "inputs: peer_median_mult_holders_revenue" . $nt]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "chapter 5 renders spread warning and counterfactual without error" 0
chap_has "chapter 5 prints spread warning line with n=2 explanation" 5 \
    '^- 入样同业倍数跨度 >10×.*两家均值.*n<3 离群检验不启用'
chap_has "chapter 5 counterfactual table has three-column header" 5 \
    '^\| 项目 \| 正式（排除后） \| 假设不排除 \|'
chap_has "chapter 5 counterfactual row gives unexcluded fees median 20.00 倍" 5 \
    '^\| 同业费用中位倍数 \| [^|]+ \| 20\.00 倍 \[测算\] \|'
chap_has "chapter 5 counterfactual row gives unexcluded revenue median 16.00 倍" 5 \
    '^\| 同业收入中位倍数 \| [^|]+ \| 16\.00 倍 \[测算\] \|'
chap_has "chapter 5 counterfactual row gives unexcluded holders median 20.00 倍" 5 \
    '^\| 同业持币人收入中位倍数 \| [^|]+ \| 20\.00 倍 \[测算\] \|'
chap_has "chapter 5 counterfactual row gives unexcluded method 1 price 400.00 美元" 5 \
    '^\| 第 1 法目标价 \| [^|]+ \| 400\.00 美元 \[测算\] \|'
chap_has "chapter 5 counterfactual row gives unexcluded method 2 price 420.00 美元" 5 \
    '^\| 第 2 法目标价 \| [^|]+ \| 420\.00 美元 \[测算\] \|'

# ---- n.d. main target + single-peer ref price + non-inclusion reasons + self/unchecked + nd split
b_no_line() { # <assertion> <file> <ERE>: no line of the file matches
    if grep -Eq -- "$3" "$2"; then cr_fail "$1" "unexpected match: $3" "in $2"; fi
    printf 'ok   %s\n' "$1"
}
cr_run bash "$ctl" init "渲染单测：n.d.目标价与单家参照披露" --asset VVV
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(peers_append claims_append facts_upsert judgments_append state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    peers_append($run,
        ["openledger", "openledger", "链上 AI 算力网络；费用为用户推理与算力支出"],
        ["chutes", "chutes", "去中心化算力租用协议；费用为租用支出"]);
    claims_append($run,
        ["inflation", "协议存在持续排放且无硬顶", "https://example.test/supply", "2026-11-01", "已确认"],
        ["burn", "协议用部分收入回购销毁代币", "https://example.test/burn", "2026-11-02", "已确认"]);
    open my $h, "+<", "$run/claims.tsv" or die $!;
    local $/; my $txt = <$h>; seek $h, 0, 0;
    my @l = split /\n/, $txt;
    my @c1 = split /\t/, $l[0]; $c1[5] = "已确认"; $c1[6] = "research:r1"; $c1[7] = "unchecked"; $c1[8] = "self"; $c1[9] = "引句未核对";
    my @c2 = split /\t/, $l[1]; $c2[5] = "已确认"; $c2[6] = "research:r1"; $c2[7] = "ok"; $c2[8] = "attested"; $c2[9] = "-";
    $l[0] = join("\t", map { defined $_ ? $_ : "-" } @c1);
    $l[1] = join("\t", map { defined $_ ? $_ : "-" } @c2);
    print {$h} join("\n", @l) . "\n"; close $h;
    facts_upsert($run,
        ["price", 30, "USD", "CoinGecko", "/api/v3/coins/venice-token", $TS, $TS, ""],
        ["max_supply", "n.d.", "枚", "CoinGecko", "/api/v3/coins/venice-token", $TS, $TS, "检索范围内未发现（响应无 max_supply）"],
        ["valuation_window_days", 365, "天", "测算", "-", $TS, $TS, "inputs: default_window"],
        ["valuation_peer_flow_n", 1, "-", "测算", "-", $TS, $TS, "同业 1 个（p01）"],
        ["tp_target", "n.d.", "USD", "测算", "-", $TS, $TS, "同业费用有效样本 n=1 < 2，不出正式目标价"],
        ["tp_method1", "n.d.", "USD", "测算", "-", $TS, $TS, "同业费用有效样本 n=1 < 2"],
        ["tp_method2", "n.d.", "USD", "测算", "-", $TS, $TS, "同业费用有效样本 n=1 < 2"],
        ["tp_divergence", "n.d.", "%", "测算", "-", $TS, $TS, "两法均无目标价"],
        ["tp_selected_method", "n.d.", "-", "测算", "-", $TS, $TS, "没有可采用的目标价"],
        ["upside_base", "n.d.", "%", "测算", "-", $TS, $TS, "正式目标价不可得"],
        ["single_peer_ref_price", 12.5, "USD", "测算", "-", $TS, $TS, "inputs: peer_median_mult_fees,total_supply；单同业参照折算价（n=1，非估值目标价）"],
        ["p01_fees_1y", 100, "USD", "DefiLlama", "/overview/fees/openledger", $TS, $TS, "窗口样本"],
        ["p02_fees_1y", "n.d.", "USD", "DefiLlama", "/overview/fees/chutes", $TS, $TS, "历史不足（现有 255 天，需要 365 天）"],
        ["p02_fees_30d", 50, "USD", "DefiLlama", "/overview/fees/chutes", "2026-09-06", $TS, "窗口样本"],
        ["p01_mult_fees", 3, "倍", "测算", "-", $TS, $TS, "倍数"],
        ["p02_mult_fees", "n.d.", "倍", "测算", "-", $TS, $TS, "分母 n.d."],
        ["peer_median_mult_fees", 3, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_fees；同业 1 个（p01）；离群: 无"],
        ["compare_30d_peer_median_mult_fees", 2.5, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_fees；同业 1 个（p01）；剔除陈旧: p02"],
        ["compare_90d_peer_median_mult_fees", 2.5, "倍", "测算", "-", $TS, $TS, "inputs: p01_mult_fees；同业 1 个（p01）；剔除陈旧: p02"]);
    judgments_append($run,
        ["thesis", "-", "代币排放稀释持币价值且回购销毁未覆盖排放", "-", "-", "-", "-", "-", "-", "c01;c02", "-", $TS],
        ["signpost", "t01", "-", "协议日费用", "低于 50 万美元", "每月 5 日公布后", "-", "-", "-", "t01", "-", $TS],
        ["rating", "-", "无法评级（有效同业不足，两法无正式目标价）", "tp_target", "-", "12 个月后", "-", "references/valuation.md", "-", "tp_target", "-", $TS]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    state_set($run, "thesis_verify", "ok");
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：当前有效同业样本不足且流通供给数据不全，两法无法给出正式目标价，先补样本与上限数据。"
cr_rc "n.d. single-peer brief fixture narrative chapter 1 exits 0" 0
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "n.d. single-peer brief fixture passes report --done" 0
cr_has "n.d. BRIEF prints 正式目标价 n.d. instead of picking a method" "$RUN_DIR/BRIEF.md" \
    '^- 第 1 法目标价 .* · 第 2 法目标价 .* · 两法分歧 .* · 正式目标价 n\.d\.'
b_no_line "n.d. BRIEF never prints 目标价采用第 1 法 or 第 2 法" "$RUN_DIR/BRIEF.md" '目标价采用第 [12] 法'
cr_has "BRIEF compares multiples against the single peer, not a price" "$RUN_DIR/BRIEF.md" \
    '单一同业对照（不是估值.*费用倍数 本资产 n\.d\. / 同业 3'
b_no_line "BRIEF carries no single-peer converted price" "$RUN_DIR/BRIEF.md" '12\.50 美元'
chap_has "chapter 9 states what the verification marks do not prove" 9 '核验口径：.*不证明.*自报'
chap_has "chapter 5 shows single_peer_ref_price with non-target label" 5 \
    '\| 单家参照折算价（非估值目标价） \| 12\.50 美元'
cr_has "BRIEF names p02 main-window non-inclusion reason verbatim" "$RUN_DIR/BRIEF.md" \
    'p02.*历史不足（现有 255 天，需要 365 天）'
cr_has "BRIEF names p02 30d stale exclusion with its as_of" "$RUN_DIR/BRIEF.md" \
    'p02.*30d.*陈旧.*2026-09-06'
cr_has "BRIEF under 无法评级 states valuation unblocking n>=2 condition" "$RUN_DIR/BRIEF.md" \
    '解除「无法评级」.*n≥2.*当前 n=1'
cr_has "BRIEF separates fundamental signposts from overturning 无法评级" "$RUN_DIR/BRIEF.md" \
    '基本面重估触发（不直接推翻「无法评级」）'
cr_has "BRIEF nd count breaks down subject vs peer direct missing" "$RUN_DIR/BRIEF.md" \
    '缺数或源不可用的事实 [0-9]+ 项.*主体直接取数缺 [0-9]+ 项、同业直接取数缺 [0-9]+ 项'
cr_has "BRIEF discloses cited self+unchecked claim c01" "$RUN_DIR/BRIEF.md" \
    'self 且引句未核对.*c01'

# ---- n.d. rendering flattens redundant 源不可用（…） to 源不可用：… (inner leading 缺： -> 缺 ),
# leaves non-源不可用 notes verbatim, and defaults empty note to 源不可用 (checked across fact_cell in
# narrative placeholders, main_conclusion_fields, plain_fact_disp and emotion/fg cells).
cr_run bash "$ctl" init "渲染单测：n.d. 理由括号压平" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert state_set reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["tp_target", "n.d.", "USD", "测算", "-", $TS, $TS, "源不可用（缺：circ_supply）"],
        ["upside_base", "n.d.", "%", "测算", "-", $TS, $TS, "源不可用（没有可采用的目标价）"],
        ["tp_method1", "n.d.", "USD", "测算", "-", $TS, $TS, "源不可用（缺：fees_1y,revenue_1y）"],
        ["tp_method2", "n.d.", "USD", "测算", "-", $TS, $TS, "检索范围内未发现（同业持币人收入序列为空）"],
        ["fear_greed", "n.d.", "点", "Alternative.me", "-", $TS, $TS, "源不可用（HTTP 429）"],
        ["nd_empty", "n.d.", "-", "测算", "-", $TS, $TS, ""],
        ["nd_burn", "n.d.", "-", "测算", "-", $TS, $TS, "源不可用（缺：burn_rate）"]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "占位缺数示例：{{facts:nd_burn}}；空理由示例：{{facts:nd_empty}}；检索缺数示例：{{facts:tp_method2}}。"
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "n.d. flatten fixture renders report" 0
chap_has "chapter 1 placeholder n.d. note 源不可用（缺：burn_rate） flattens to n.d.（源不可用：缺 burn_rate）" 1 \
    'n\.d\.（源不可用：缺 burn_rate）'
chap_has "chapter 1 placeholder n.d. with empty note renders n.d.（源不可用）" 1 \
    '空理由示例：n\.d\.（源不可用）'
chap_has "chapter 1 placeholder n.d. note 检索范围内未发现（…） flattens to n.d.（检索范围内未发现：…）" 1 \
    '检索缺数示例：n\.d\.（检索范围内未发现：同业持币人收入序列为空）'
chap_has "chapter 4 fear_greed table cell flattens 源不可用 wrapper" 4 \
    'n\.d\.（源不可用：HTTP 429）'
chap_has "chapter 9 emotion sentence flattens 源不可用 wrapper" 9 \
    '恐惧与贪婪指数n\.d\.（源不可用：HTTP 429）'
cr_eq "整份 REPORT 不再出现 n.d.（源不可用（ 双层括号" "0" \
    "$(grep -cF -- 'n.d.（源不可用（' "$RUN_DIR/REPORT.md" || true)"
cr_eq "整份 REPORT 不再出现 n.d.（检索范围内未发现（ 双层括号" "0" \
    "$(grep -cF -- 'n.d.（检索范围内未发现（' "$RUN_DIR/REPORT.md" || true)"
