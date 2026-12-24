# 90_narrative_execution_unit.sh — the report stage's register commands on a run carried to 风险完成
# (state seeded straight through Ledger.pm): before the risk gate every report command exits 3 with the
# risk GATE line; narrative set's usage errors (chapters 0/8/9/10, a non-numeric chapter, an unknown
# option) exit 2 and its refusals (empty text, a tab or newline, a placeholder outside the three
# spellings, a placeholder naming a missing fact/claim/judgment, one naming a superseded row) exit 1
# with nothing written; a success prints 已写入第 N 章, narrative.tsv keeps one row per chapter, the
# same chapter rewritten stays that one row and narrative <运行编号> prints the table as it is;
# execution set's usage errors (entry not 数 or 数-数, stop not a number, thesis not t plus two digits,
# one of the six options missing) exit 2 and its refusals (a missing or withdrawn thesis, an empty item
# in a list, an entry fact key that does not exist or is n.d., a stop signpost or a recheck id that does
# not exist) exit 1 with nothing written; a success prints x01, the card row is the thirteen columns as
# registered, a second registration prints x02 and marks the old row 已被 x02 取代 while the ids of the
# other judgment kinds are untouched; the perl layer alone (report.sh called without the entry) makes
# the same existence checks. Expected values are hand-copied from the command surface of
# docs/design/pipeline.md §3 (the sixth command surface) and the execution-card row shape of §1.
# Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
report_sh="$(cr_root)/scripts/report/report.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # nothing here fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

state_of() { awk -F'\t' -v s="$1" '$1 == s { print $2; exit }' "$RUN_DIR/state.tsv"; }

# ---- the fixture: facts, claims, judgments, state seeded through Ledger.pm, the run at 风险完成
seed() {
    cr_run bash "$ctl" init "叙事与执行卡单测" --asset HYPE
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert claims_append judgments_append judgments_set_state state_set reseal);
        my ($run) = @ARGV;
        my $TS = "2026-12-09T00:00:00Z";
        facts_upsert($run,
            ["price", 55, "USD", "测算", "-", $TS, $TS, "inputs: price_binance,price_coingecko,price_llama"],
            ["tp_target", 66, "USD", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
            ["tp_divergence", 12.5, "%", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"],
            ["upside_base", 20, "%", "测算", "-", $TS, $TS, "inputs: tp_base,price"],
            ["low_55d", 50, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
            ["low_20d", 52, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
            ["low_200d", 45, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
            ["max_supply", "n.d.", "枚", "CoinGecko", "/api/v3/coins/{id}", $TS, $TS, "检索范围内未发现（响应无 max_supply）"]);
        claims_append($run, ["inflation", "年化排放约 2.7%", "https://docs.example/t", "-", "未核验"]);
        judgments_append($run,
            ["thesis", "-", "论点一：费用增长支撑估值", "-", "-", "-", "-", "-", "-", "c01", "-", $TS],
            ["thesis", "-", "论点二：费率有下降空间", "-", "-", "-", "-", "-", "-", "c01", "-", $TS],
            ["thesis", "-", "论点三：撤回用的论点", "-", "-", "-", "-", "-", "-", "c01", "已撤回（换了个说法）", $TS],
            ["signpost", "t01", "-", "近 30 天协议费用", "低于 1 亿美元", "每月 5 日公布后", "-", "-", "-", "t01", "-", $TS],
            ["catalyst", "-", "下一次解锁", "-", "-", "-", "2027-03-01", "https://docs.example/unlock", "medium", "-", "-", $TS],
            ["scenario", "-", "base：延续现状", "revenue,multiple", "1,1", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["scenario", "-", "bear：费用与收入下滑两成", "revenue,multiple", "0.8,0.8", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["scenario", "-", "bear：悲观档再次登记", "revenue,multiple", "0.8,0.8", "12 个月后", "-", "-", "-", "tvl", "-", $TS],
            ["signpost", "b01", "-", "流通市值", "回到 80 亿美元", "12 个月后", "-", "-", "-", "b01", "-", $TS],
            ["signpost", "b03", "-", "近 30 天费用", "跌破 900 万美元", "季度披露后", "-", "-", "-", "b03", "-", $TS]);
        judgments_set_state($run, "b02", "已被 b03 取代");
        state_set($run, $_, "done") for qw(scope market fundamentals thesis valuation risk);
        reseal($run);
    ' "$RUN_DIR"
}

# ---- a fresh run, before 风险完成: every report command exits 3 with the risk GATE line
cr_run bash "$ctl" init "叙事与执行卡单测" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "过早写的第 1 章"
cr_rc "narrative set before 风险完成 exits 3" 3
cr_out "the early narrative set carries the risk GATE line" \
    '^GATE: 风险阶段还没完成：报告接在风险之后（next 会给出命令）$'
cr_run bash "$ctl" narrative "$RUN_ID"
cr_rc "narrative list before 风险完成 exits 3" 3
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry 50 --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "execution set before 风险完成 exits 3" 3
cr_run bash "$ctl" report "$RUN_ID"
cr_rc "report before 风险完成 exits 3" 3
cr_run bash "$ctl" report "$RUN_ID" --check
cr_rc "report --check before 风险完成 exits 3" 3
cr_run bash "$ctl" report "$RUN_ID" --done
cr_rc "report --done before 风险完成 exits 3" 3
cr_eq "the gated report commands wrote nothing (no narrative.tsv, no judgments.tsv, no REPORT.md)" \
    "" "$(ls "$RUN_DIR/narrative.tsv" "$RUN_DIR/judgments.tsv" "$RUN_DIR/REPORT.md" 2>/dev/null)"

# ---- narrative set: the usage errors, one by one
seed
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 8 --text "第 8 章由脚本渲染"
cr_rc "narrative set on chapter 8 is a usage error" 2
cr_out "the entry itself names the chapter range (the perl layer would word it otherwise)" \
    '^error: --chapter 只能是 1 到 7（第 8 到 10 章由脚本渲染）: 8$'
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 9 --text "第 9 章由脚本渲染"
cr_rc "narrative set on chapter 9 is a usage error" 2
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 10 --text "第 10 章由脚本渲染"
cr_rc "narrative set on chapter 10 is a usage error" 2
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 0 --text "没有第 0 章"
cr_rc "narrative set on chapter 0 is a usage error" 2
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter abc --text "章不是数"
cr_rc "narrative set on a non-numeric chapter is a usage error" 2
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "第一章" --foo bar
cr_rc "narrative set with an unknown option is a usage error" 2

# ---- narrative set: the refusals, one by one, nothing written
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text ""
cr_rc "an empty chapter text is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "$(printf 'a\tb')"
cr_rc "a tab in the chapter text is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "$(printf 'a\nb')"
cr_rc "a newline in the chapter text is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "写法不对 {{sources:n01}}。"
cr_rc "a placeholder outside the three spellings is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "坏写法 {{facts nosuchkey}}。"
cr_rc "a placeholder missing its colon is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "缺键 {{facts:nosuchkey}}。"
cr_rc "a placeholder naming a missing fact key is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "缺主张 {{claims:c99}}。"
cr_rc "a placeholder naming a missing claim is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "缺判断 {{judgments:t99}}。"
cr_rc "a placeholder naming a missing judgment is refused" 1
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "旧情景 {{judgments:b02}}。"
cr_rc "a placeholder naming a superseded row is refused" 1
cr_nofile "the refused narrative sets did not create narrative.tsv" "$RUN_DIR/narrative.tsv"

# ---- narrative set: the successes, one row per chapter, the last write wins
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑：{{judgments:t01}}。"
cr_rc "narrative set on chapter 1 exits 0" 0
cr_eq "a success prints 已写入第 N 章" "已写入第 1 章" "$CR_OUT"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 2 --text "商业模式：{{claims:c01}}。"
cr_eq "narrative.tsv holds one row per written chapter" 2 "$(grep -c . "$RUN_DIR/narrative.tsv")"
cr_run bash "$ctl" narrative "$RUN_ID" set --chapter 1 --text "核心逻辑改写：{{judgments:t01}}；{{judgments:t02}}。"
cr_eq "rewriting the same chapter keeps one row for it" 2 "$(grep -c . "$RUN_DIR/narrative.tsv")"
cr_eq "the rewritten row is the chapter's only row and carries the last text" \
    "1|核心逻辑改写：{{judgments:t01}}；{{judgments:t02}}。|ts" \
    "$(awk -F'\t' '$1 == "1" { print $1 "|" $2 "|" ($3 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ ? "ts" : "not-ts"); exit }' "$RUN_DIR/narrative.tsv")"
cr_run bash "$ctl" narrative "$RUN_ID"
cr_rc "narrative list exits 0" 0
cr_eq "narrative list prints the table as the ledger holds it" "$(cat "$RUN_DIR/narrative.tsv")" "$CR_OUT"

# ---- execution set: the usage errors, one by one
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "abc" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "an entry that is not 数 or 数-数 is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "an entry interval without its second number is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop high --stop-facts s01 --recheck e01
cr_rc "a stop that is not a number is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis x01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "a thesis id that is not t plus two digits is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "execution set without --thesis is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "execution set without --entry is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --stop 45 --stop-facts s01 --recheck e01
cr_rc "execution set without --entry-facts is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop-facts s01 --recheck e01
cr_rc "execution set without --stop is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --recheck e01
cr_rc "execution set without --stop-facts is a usage error" 2
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01
cr_rc "execution set without --recheck is a usage error" 2

# ---- execution set: the refusals, one by one, nothing written
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t09 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "an execution card naming a missing thesis is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t03 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "an execution card naming a withdrawn thesis is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts "low_55d," --stop 45 --stop-facts s01 --recheck e01
cr_rc "an empty item at the end of the entry list is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts "s01,," --recheck e01
cr_rc "empty items in the stop list are refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts nosuchkey --stop 45 --stop-facts s01 --recheck e01
cr_rc "an entry fact key that does not exist is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts nosuchkey --recheck e01
cr_rc "a stop fact key that does not exist is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts max_supply --stop 45 --stop-facts s01 --recheck e01
cr_rc "an entry fact key that is n.d. is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s99 --recheck e01
cr_rc "a stop basis naming a missing signpost is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e99
cr_rc "a recheck naming a missing catalyst is refused" 1
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck s99
cr_rc "a recheck naming a missing signpost is refused" 1
cr_eq "the refused execution cards wrote nothing (seal unchanged)" "$sig" "$(cat "$RUN_DIR/seal")"
cr_eq "the refused execution cards left no x row in the judgments table" 0 \
    "$(awk -F'\t' '$1 ~ /^x[0-9][0-9]$/ { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts s01 --stop 45 --stop-facts s01 --recheck e01
cr_rc "a signpost id in the entry list is refused (the entry rests on facts)" 1
cr_out "that refusal says the entry list takes fact keys only" \
    '^REFUSED: 执行卡的入场依据只能是事实键（路标编号只能出现在 --stop-facts）：s01，拒绝登记$'
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts "low_55d," --stop 45 --stop-facts s01 --recheck e01
cr_out "an empty item is refused as an empty item, not as a missing key" '^REFUSED: 执行卡的依据清单里有空项，拒绝登记$'

# ---- the first successful card: x01, the thirteen columns as registered
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t01 --entry "50-52" --entry-facts low_55d,low_20d --stop 45 --stop-facts s01,low_200d --recheck e01
cr_rc "the first execution card exits 0" 0
cr_eq "the first card prints x01" "x01" "$CR_OUT"
cr_eq "the x01 row is the thirteen columns as registered, the time a UTC stamp" \
    "x01|execution|t01|入场 50-52；证伪位 45；再评估 e01|50-52|45|-|-|-|-|low_55d,low_20d;s01,low_200d;e01|-|ts" \
    "$(awk -F'\t' '$1 == "x01" { print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $10 "|" $11 "|" $12 "|" ($13 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ ? "ts" : "not-ts"); exit }' "$RUN_DIR/judgments.tsv")"

# ---- the second card: x02, the old row superseded, the other kinds' ids untouched
cr_run bash "$ctl" execution "$RUN_ID" set --thesis t02 --entry "51-53" --entry-facts low_20d --stop 47 --stop-facts s01 --recheck e01
cr_rc "the second execution card exits 0" 0
cr_eq "the second card prints x02" "x02" "$CR_OUT"
cr_eq "the old card row's state reads 已被 x02 取代" "x01|已被 x02 取代" \
    "$(awk -F'\t' '$1 == "x01" { print $1 "|" $12; exit }' "$RUN_DIR/judgments.tsv")"
cr_eq "the new card row is not superseded" "-" \
    "$(awk -F'\t' '$1 == "x02" { print $12; exit }' "$RUN_DIR/judgments.tsv")"
cr_eq "the thesis rows keep their ids and states" \
    "t01|-|t02|-|t03|已撤回（换了个说法）" \
    "$(awk -F'\t' '$1 ~ /^t[0-9][0-9]$/ { print $1 "|" $12 }' "$RUN_DIR/judgments.tsv" | paste -sd'|' -)"
cr_eq "the signpost and catalyst and scenario rows keep their ids" "s01,e01,b01,b02,b03,s02,s03" \
    "$(awk -F'\t' '$1 ~ /^[seb][0-9][0-9]$/ { print $1 }' "$RUN_DIR/judgments.tsv" | paste -sd, -)"

# ---- the perl layer alone (report.sh without the entry) makes the same existence checks
cr_run bash "$report_sh" "$RUN_DIR" narr set --chapter 1 --text "缺键 {{facts:nosuchkey}}。"
cr_rc "the perl layer alone refuses a placeholder naming a missing fact key" 1
cr_run bash "$report_sh" "$RUN_DIR" narr set --chapter 1 --text "$(printf 'a\tb')"
cr_rc "the perl layer alone refuses a tab in the chapter text" 1
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "50-52" --entry-facts max_supply --stop 45 --stop-facts s01 --recheck e01
cr_rc "the perl layer alone refuses an n.d. entry fact key" 1
cr_out "the perl layer alone names the n.d. key" '点名 n.d. 的事实键：max_supply'
cr_run bash "$report_sh" "$RUN_DIR" narr set --chapter 9 --text "第 9 章由脚本渲染"
cr_rc "the perl layer alone makes chapter 9 a usage error" 2
cr_eq "the perl-layer refusals left narrative.tsv at two rows" 2 "$(grep -c . "$RUN_DIR/narrative.tsv")"
# the shapes too: the entry re-checks them, here the perl layer is on its own
xrows="$(awk -F'\t' '$1 ~ /^x[0-9][0-9]$/ { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "abc" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "the perl layer alone makes a misshapen entry a usage error" 2
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "50-52" --entry-facts low_55d --stop high --stop-facts s01 --recheck e01
cr_rc "the perl layer alone makes a non-numeric stop a usage error" 2
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis x01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
cr_rc "the perl layer alone makes a misshapen thesis a usage error" 2
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "50-52" --entry-facts "low_55d," --stop 45 --stop-facts s01 --recheck e01
cr_out "the perl layer alone refuses an empty item as an empty item" '^REFUSED: 执行卡的依据清单里有空项，拒绝登记$'
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "50-52" --entry-facts s01 --stop 45 --stop-facts s01 --recheck e01
cr_rc "the perl layer alone refuses a signpost id in the entry list" 1
cr_eq "the perl-layer shape refusals left the x rows as they were" "$xrows" \
    "$(awk -F'\t' '$1 ~ /^x[0-9][0-9]$/ { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"

# ---- execution card anchoring: numbers must match cited facts; no card on 无法评级
seed
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run,
        ["low_20d", 21.46, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
        ["high_55d", 33.75, "USD", "测算", "-", $TS, $TS, "inputs: closes"],
        ["ath", 34.53, "USD", "测算", "-", $TS, $TS, "inputs: closes"]);
    reseal($run);
' "$RUN_DIR"
sig_before="$(cat "$RUN_DIR/seal")"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "28-32" --entry-facts low_20d,high_55d --stop 36 --stop-facts ath,s01 --recheck e01
cr_rc "r034 unanchored entry 28-32 citing low_20d=21.46/high_55d=33.75 is refused" 1
cr_out "unanchored entry refusal lists the cited fact values" '28.*21\.46.*33\.75'
cr_eq "unanchored card did not write or reseal" "$sig_before" "$(cat "$RUN_DIR/seal")"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "21.46-33.75" --entry-facts low_20d,high_55d --stop 36 --stop-facts ath --recheck e01
cr_rc "stop 36 off cited numeric fact ath=34.53 by >3% is refused" 1
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "21.46-33.75" --entry-facts low_20d,high_55d --stop 19.8 --stop-facts s01 --recheck e01
cr_rc "signpost-only stop list keeps free numeric stop (no numeric fact cited there)" 0
sig_card="$(cat "$RUN_DIR/seal")"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "28-32" --entry-facts price --stop 36 --stop-facts s01 --recheck e01
cr_rc "a stop above the entry range is refused" 1
cr_out "the refusal says the stop must sit below the entry" '证伪位.*低于入场'
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "28-32" --entry-facts price --stop 28 --stop-facts s01 --recheck e01
cr_rc "a stop equal to the entry floor is refused" 1
cr_eq "refused stop directions wrote nothing" "$sig_card" "$(cat "$RUN_DIR/seal")"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run, ["tp_target", "n.d.", "USD", "测算", "-", $TS, $TS, "两法均无结果"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "21.46-33.75" --entry-facts low_20d,high_55d --stop 21.46 --stop-facts low_20d,s01 --recheck e01
cr_rc "exe set refused when tp_target is n.d. (无法评级)" 1
cr_out "tp_target n.d. execution refusal names 无法评级 or 目标价 n.d." '无法评级|目标价 n\.d\.'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    my $TS = "2026-12-09T00:00:00Z";
    facts_upsert($run, ["tp_target", 66, "USD", "测算", "-", $TS, $TS, "inputs: tp_method1,tp_method2"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "21.5-33.8" --entry-facts low_20d,high_55d --stop 21.46 --stop-facts low_20d,s01 --recheck e01
cr_rc "entry endpoints within 3% of cited facts are accepted (rounding allowed)" 0
cr_run bash "$report_sh" "$RUN_DIR" exe set --thesis t01 --entry "40-50" --entry-facts price --stop 35 --stop-facts price --recheck e01
cr_rc "spot price-only citations are context references and not level-matched at set time" 0
