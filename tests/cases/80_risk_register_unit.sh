# 80_risk_register_unit.sh — the risk stage's register commands on a run whose valuation stage is done:
# every risk command exiting 3 with the valuation GATE line before 估值完成, the usage errors (category,
# severity, cover state, a stray word after risk, a stray argument on sources) and the refusals (missing
# or empty --text/--source/--severity/--thesis, a tab or newline in the text or source, an empty item in
# the thesis list, a nonexistent or withdrawn thesis, a cover without --checked, a cover on a category
# the facts can script) one by one with nothing written, a successful finding row in the exact
# seven-column shape, the two script rows the facts bring on the first write (correlation naming
# beta_90d and corr_90d, liquidity naming volume_24h and saying what was not checked), a cover row in
# its own shape with the second one replacing the first, no correlation script row while beta is n.d.,
# and after 风险完成 every write command exiting 3 with the ledger untouched while the two readers still
# exit 0. Expected values are hand-copied from the column table and the command surface of
# docs/design/pipeline.md §1/§3. Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # nothing here fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

ts_col() { awk -F'\t' -v c="$1" '{ t = ($c ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/) ? "ts" : "not-ts"; print t; exit }' "$RUN_DIR/risks.tsv"; }
script_count() { awk -F'\t' '$2 == "有记录" && $4 ~ /^facts:/ { c[$1]++ } END { print (c["correlation"] + 0) " " (c["liquidity"] + 0) }' "$RUN_DIR/risks.tsv"; }

# ---- before 估值完成 every risk command exits 3 with the GATE line
cr_run bash "$ctl" init "风险登记单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
cr_run bash "$ctl" risk "$RUN_ID" add --category contracts --text "发现" --source "https://docs.example/a" --severity high --thesis t01
cr_rc "risk add before 估值完成 exits 3" 3
cr_out "the refusal carries the valuation GATE line" '^GATE: 估值阶段还没完成：风险接在估值之后（next 会给出命令）$'
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 源不可用 --checked "查过的来源"
cr_rc "risk cover before 估值完成 exits 3" 3
cr_run bash "$ctl" risk "$RUN_ID"
cr_rc "risk list before 估值完成 exits 3" 3
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the risk gate before 估值完成 exits 3" 3
cr_run bash "$ctl" sources "$RUN_ID"
cr_rc "sources before 估值完成 exits 3" 3
cr_eq "the gated risk commands wrote nothing" "scope.tsv state.tsv" "$(cd "$RUN_DIR" && ls *.tsv | paste -sd' ' -)"

# ---- the walk to 估值完成: facts, peers and state through Ledger.pm, then the claims/thesis/valuation walks
seed() { # <beta value>: a fresh run carried to 估值完成; beta_90d/corr_90d/volume_24h come with it
    local beta="$1"
    cr_run bash "$ctl" init "风险登记单测" --asset HYPE
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert peers_append state_set reseal);
        my ($run, $beta) = @ARGV;
        my @peers = (
            ["peera", "peer-a", 730, 1095, 73, 6, 12],
            ["peerb", "peer-b", 1606, 2409, 146, 12, 24],
            ["peerc", "peer-c", 7300, 10950, 730, 6, 6],
        );
        my ($i, @rows) = (0);
        for my $p (@peers) {
            my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
            my $n = sprintf("p%02d", $i);
            push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                        ["${n}_tvl", $tvl, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                        ["${n}_fees_30d", $f, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                        ["${n}_revenue_30d", $r, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
        }
        push @rows,
            ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
            ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["beta_90d", $beta, "-", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: closes,btc_closes"],
            ["corr_90d", 0.8, "-", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: closes,btc_closes"],
            ["volume_24h", 9876543, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
        facts_upsert($run, @rows);
        peers_append($run, map { [$_->[0], $_->[1], "同赛道"] } @peers);
        state_set($run, $_, "done") for qw(scope market fundamentals);
        reseal($run);
    ' "$RUN_DIR" "$beta"
    cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
    cr_run bash "$ctl" verify "$RUN_ID"
    cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
    cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" thesis "$RUN_ID" --done
    cr_rc "the thesis gate passes (beta $1)" 0
    cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
    cr_rc "the valuation script part runs (beta $1)" 0
    cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量" --evidence circ_supply
    cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
    cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
    cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
    cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
    cr_rc "the recalc exits 0 (beta $1)" 0
    cr_run bash "$ctl" valuation "$RUN_ID" --done
    cr_rc "the valuation gate passes (beta $1)" 0
}

seed "1.2"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点二" --claims c01
cr_rc "the second thesis registers" 0   # t02, the one the findings will cite

# ---- the usage errors, one by one
cr_run bash "$ctl" risk "$RUN_ID" add --category nuclear --text "发现" --source "https://docs.example/r" --severity high --thesis t02
cr_rc "an add category outside the seven is a usage error" 2
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity urgent --thesis t02
cr_rc "a severity outside the three is a usage error" 2
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 有记录 --checked "随手写的"
cr_rc "a cover state of 有记录 is a usage error" 2
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state maybe --checked "随手写的"
cr_rc "a cover state outside the two is a usage error" 2
cr_run bash "$ctl" risk "$RUN_ID" cover --category nuclear --state 源不可用 --checked "随手写的"
cr_rc "a cover category outside the seven is a usage error" 2
cr_run bash "$ctl" risk "$RUN_ID" scan
cr_rc "a word other than add/cover/--done after risk is a usage error" 2
cr_run bash "$ctl" sources "$RUN_ID" extra
cr_rc "sources with a stray argument is a usage error" 2

# ---- the refusals, one by one, with nothing written
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --severity high --thesis t01
cr_rc "a finding without --source is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "" --source "https://docs.example/r" --severity high --thesis t01
cr_rc "an empty text is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "$(printf 'a\tb')" --source "https://docs.example/r" --severity high --thesis t02
cr_rc "a tab in the text is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "$(printf 'a\nb')" --source "https://docs.example/r" --severity high --thesis t02
cr_rc "a newline in the text is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "$(printf 'a\tb')" --severity high --thesis t02
cr_rc "a tab in the source is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high
cr_rc "a finding without --thesis is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --thesis t02
cr_rc "a finding without a severity is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,"
cr_rc "an empty item at the end of the thesis list is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis ",t02"
cr_rc "an empty item at the front of the thesis list is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,,t02"
cr_rc "an empty item in the middle of the thesis list is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis t09
cr_rc "a thesis that does not exist is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现
cr_rc "a cover without --checked is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked ""
cr_rc "an empty --checked is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked "$(printf 'a\tb')"
cr_rc "a tab in --checked is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked "$(printf 'a\nb')"
cr_rc "a newline in --checked is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category correlation --state 检索范围内未发现 --checked "DefiLlama"
cr_rc "a cover on the script-backed correlation is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" cover --category liquidity --state 源不可用 --checked "CoinGecko"
cr_rc "a cover on the script-backed liquidity is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis t01 --reason "给风险的拒绝用例用"
cr_rc "withdrawing the first thesis exits 0" 0
sig="$(cat "$RUN_DIR/seal")"   # the drop itself wrote; snapshot again for the last two refusals
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis t01
cr_rc "a withdrawn thesis is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,t01"
cr_rc "a thesis list mixing in a withdrawn thesis is refused" 1
cr_eq "the refused registrations wrote nothing" "$sig" "$(cat "$RUN_DIR/seal")"
cr_nofile "the refused registrations did not create risks.tsv" "$RUN_DIR/risks.tsv"

# ---- the first successful write: the finding row and the two script rows
cr_run bash "$ctl" risk "$RUN_ID" add --category contracts --text "发现：审计没过，管理员键能改逻辑" --source "https://docs.example/audit" --severity high --thesis t02
cr_rc "the first finding registration exits 0" 0
cr_eq "the registration prints 已登记 <类别>" "已登记 contracts" "$CR_OUT"
cr_eq "the finding row holds the registered cells and a UTC registration time" \
    "contracts|有记录|发现：审计没过，管理员键能改逻辑|https://docs.example/audit|high|t02|ts" \
    "$(awk -F'\t' '$1 == "contracts" && $4 ~ /^https/ { print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" ($7 ~ /^[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z$/ ? "ts" : "not-ts"); exit }' "$RUN_DIR/risks.tsv")"
cr_eq "the first write brings one correlation and one liquidity script row" "1 1" "$(script_count)"
cr_eq "the correlation script row is 有记录 with severity and theses at -" "有记录|-|-" \
    "$(awk -F'\t' '$1 == "correlation" && $4 ~ /^facts:/ { print $2 "|" $5 "|" $6; exit }' "$RUN_DIR/risks.tsv")"
cr_has "the correlation script row names beta_90d" "$RUN_DIR/risks.tsv" '^correlation\t.*beta_90d'
cr_has "the correlation script row names corr_90d" "$RUN_DIR/risks.tsv" '^correlation\t.*corr_90d'
cr_eq "the correlation script row's source is the two fact keys" "facts:beta_90d,corr_90d" \
    "$(awk -F'\t' '$1 == "correlation" && $4 ~ /^facts:/ { print $4; exit }' "$RUN_DIR/risks.tsv")"
cr_has "the liquidity script row names volume_24h" "$RUN_DIR/risks.tsv" '^liquidity\t.*volume_24h'
cr_has "the liquidity script row says the order book depth was not checked" "$RUN_DIR/risks.tsv" '^liquidity\t.*盘口深度'
cr_has "the liquidity script row says the zero-volume periods were not checked" "$RUN_DIR/risks.tsv" '^liquidity\t.*零成交'
cr_eq "the liquidity script row's source is the volume fact key" "facts:volume_24h" \
    "$(awk -F'\t' '$1 == "liquidity" && $4 ~ /^facts:/ { print $4; exit }' "$RUN_DIR/risks.tsv")"

# ---- the cover rows: shape, and the second one replacing the first
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked "代币经济学文档、官方公告"
cr_rc "the cover registration exits 0" 0
cr_eq "the cover prints 已登记 <类别>" "已登记 unlocks" "$CR_OUT"
cr_eq "the cover row holds 查过：… with source, severity and theses at -" \
    "unlocks|检索范围内未发现|查过：代币经济学文档、官方公告|-|-|-" \
    "$(awk -F'\t' '$1 == "unlocks" { print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $6; exit }' "$RUN_DIR/risks.tsv")"
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 源不可用 --checked "另一次只查了官网公告"
cr_rc "the second cover of the same category exits 0" 0
cr_eq "the second cover row replaces the first" "unlocks|源不可用|查过：另一次只查了官网公告|-|-|-" \
    "$(awk -F'\t' '$1 == "unlocks" && $2 != "有记录" { print $1 "|" $2 "|" $3 "|" $4 "|" $5 "|" $6; exit }' "$RUN_DIR/risks.tsv")"
cr_eq "unlocks keeps exactly one cover row" "1" \
    "$(awk -F'\t' '$1 == "unlocks" && $2 != "有记录"' "$RUN_DIR/risks.tsv" | grep -c .)"
cr_run bash "$ctl" risk "$RUN_ID" cover --category dependency --state 源不可用 --checked "DefiLlama 的排放接口要付费计划"
cr_rc "the dependency cover exits 0" 0
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现：证券认定的函件" --source "https://docs.example/sec" --severity medium --thesis t02
cr_rc "the regulatory finding exits 0" 0
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "发现：前十大地址占七成" --source "https://docs.example/holders" --severity high --thesis t02
cr_rc "the concentration finding exits 0" 0

# ---- a run whose beta is n.d.: no correlation script row, liquidity keeps its own
A_ID="$RUN_ID"; A_DIR="$RUN_DIR"
seed "n.d."
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis t01
cr_rc "a registration in the beta-n.d. run exits 0" 0
cr_eq "beta n.d. means no correlation script row while liquidity keeps its own" "0 1" "$(script_count)"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["volume_24h", "n.d.", "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "源不可用（HTTP 429）"]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" risk "$RUN_ID" add --category unlocks --text "发现" --source "https://docs.example/u" --severity low --thesis t01
cr_rc "a registration in the volume-n.d. run exits 0" 0
cr_eq "volume n.d. means no liquidity script row either" "0 0" "$(script_count)"

# ---- back to run A: the gate passes, then no risk command writes any more
RUN_ID="$A_ID"; RUN_DIR="$A_DIR"
# ---- the perl layer on its own (the entry re-checks the same things; both layers validate): the same refusals without the entry
risk_sh="$CR_ROOT/scripts/risk/risk.sh"
cr_run bash "$risk_sh" "$RUN_DIR" cover --category unlocks --state 检索范围内未发现 --checked ""
cr_rc "the perl layer alone refuses a cover without --checked" 1
cr_run bash "$risk_sh" "$RUN_DIR" add --category regulatory --text "发现" --source "https://docs.example/r" --severity high --thesis "t02,"
cr_rc "the perl layer alone refuses an empty item in the thesis list" 1
cr_out "the perl layer alone names the empty item (an empty item is not a missing thesis)" '^REFUSED: 论点清单里有空项：' "$CR_OUT"
cr_run bash "$risk_sh" "$RUN_DIR" add --category regulatory --text "发现" --source "https://docs.example/r" --thesis t02
cr_rc "the perl layer alone refuses a finding without a severity" 1
cr_run bash "$risk_sh" "$RUN_DIR" add --category nuclear --text "发现" --source "https://docs.example/r" --severity high --thesis t02
cr_rc "the perl layer alone makes a category outside the seven a usage error" 2
cr_run bash "$risk_sh" "$RUN_DIR" cover --category unlocks --state 有记录 --checked "随手写的"
cr_rc "the perl layer alone makes a cover state of 有记录 a usage error" 2
cr_run bash "$risk_sh" "$RUN_DIR" cover --category correlation --state 源不可用 --checked "DefiLlama"
cr_rc "the perl layer alone refuses a cover on the script-backed correlation" 1
risks_before="$(cat "$RUN_DIR/risks.tsv")"
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the gate passes once all seven categories are covered" 0
cr_eq "the gate's pass leaves risks.tsv as the last write left it" "$risks_before" "$(cat "$RUN_DIR/risks.tsv")"
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category regulatory --text "事后再登记" --source "https://docs.example/x" --severity low --thesis t02
cr_rc "a finding after 风险完成 exits 3" 3
cr_out "the after-done refusal carries the done GATE line" '^GATE: 风险阶段已完成，账本不再改写；要改风险，另起一个新运行$'
cr_run bash "$ctl" risk "$RUN_ID" cover --category regulatory --state 源不可用 --checked "事后改的"
cr_rc "a cover after 风险完成 exits 3" 3
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the gate after 风险完成 exits 3" 3
cr_eq "the after-done refusals left the ledger untouched" "$sig" "$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID"
cr_rc "risk list still exits 0 after 风险完成" 0
cr_run bash "$ctl" sources "$RUN_ID"
cr_rc "sources still exits 0 after 风险完成" 0
cr_eq "sources prints the table as the ledger holds it" "$(cat "$RUN_DIR/sources.tsv")" "$CR_OUT"

# ---- the perl layer on its own still refuses a finding after 风险完成
cr_run bash "$CR_ROOT/scripts/risk/risk.sh" "$A_DIR" add --category regulatory --text "事后改的" --source "https://docs.example/x" --severity low --thesis t02
cr_rc "the perl layer alone refuses a finding after 风险完成" 3

# ---- risk finding text numbers must come from ledger facts or claim texts (r035 2080万 phantom volume)
seed "1.234"
perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_upsert,reseal -e '
    my ($r) = @ARGV;
    facts_upsert($r, ["volume_24h", "n.d.", "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "源不可用（HTTP 429）"]);
    reseal($r);
' "$RUN_DIR"
rsk_before="$(cat "$RUN_DIR/risks.tsv" 2>/dev/null || true; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category liquidity --text "日交易额仅 2080 万美元，流动性脆弱" --source "https://example.test/r" --severity medium --thesis t01
cr_rc "risk add refuses an orphan 2080 万美元 when volume_24h is n.d. and no claim says 2080" 1
cr_out "risk number refusal names the orphan figure 2080" '2080'
cr_eq "refused risk finding wrote nothing to ledger" "$rsk_before" "$(cat "$RUN_DIR/risks.tsv" 2>/dev/null || true; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category liquidity --text "[推断] 成交额可能不足 2000 万美元" --source "https://example.test/r" --severity medium --thesis t01
cr_rc "risk finding explicitly marked [推断] is exempt as an analyst estimate" 0
perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_upsert,reseal -e '
    my ($r) = @ARGV;
    facts_upsert($r, ["holders_top10", 73, "%", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
    reseal($r);
' "$RUN_DIR"
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "前十大地址占 73%" --source "https://example.test/h" --severity high --thesis t01
cr_rc "a ledger number the finding does not cite is refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "前十大地址占 73%" --source "https://example.test/h" --severity high --thesis t01 --facts holders_top10
cr_rc "the same number cited through --facts registers" 0
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "发现" --source "https://example.test/h" --severity high --thesis t01 --claims c99
cr_rc "citing a claim that does not exist is refused" 1

# ---- comma-separated --thesis / --facts / --claims trim surrounding spaces; empty item and . [推断] refused
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "前十大地址占 73%，现价 10 美元" \
    --source "https://example.test/h" --severity high --thesis " t01 " --facts " holders_top10 , price "
cr_rc "spaces around commas in --thesis and --facts are trimmed and accepted" 0
cr_eq "stored risk thesis list has no stray spaces" "t01" "$(awk -F'\t' 'END { print $6 }' "$RUN_DIR/risks.tsv")"
rsk_trim_before="$(cat "$RUN_DIR/risks.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "前十大地址占 73%" \
    --source "https://example.test/h" --severity high --thesis t01 --facts "holders_top10, "
cr_rc "a trailing comma plus space in --facts is still refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration --text "前十大地址占 73%" \
    --source "https://example.test/h" --severity high --thesis "t01, " --facts holders_top10
cr_rc "a trailing comma plus space in --thesis is still refused" 1
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration \
    --text "持仓集中度判断 [推断] 偏高. 前十大地址实测占 999%" --source "https://example.test/h" --severity high --thesis t01 --facts holders_top10
cr_rc "an [推断] before an ASCII period does not exempt 999% in the next sentence in risk add" 1
cr_out "the risk ASCII-period refusal names 999%" '999%'
cr_eq "refused trim/sentence risk rows left ledger and seal untouched" "$rsk_trim_before" \
    "$(cat "$RUN_DIR/risks.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" add --category concentration \
    --text "[推断] 换手率或达 1.25%" --source "https://example.test/h" --severity low --thesis t01
cr_rc "a decimal point inside its own [推断] sentence stays exempt" 0

# ---- script rows carry display precision matching the report body, not 12 significant digits
# Expected values are computed independently by the rounding rule in references/risk.md (and report display_num):
#   0.242196484596 -> 4 decimals ("%.4f" = 0.2422, 5th digit 9 rounds up; trailing zeros trimmed -> 0.2422)
#   0.121534122245 -> 4 decimals ("%.4f" = 0.1215, 5th digit 3 rounds down -> 0.1215)
#   9876543 USD (>= 1000) -> integer 9876543
seed "0.242196484596"
perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_upsert,reseal -e '
    my ($r) = @ARGV;
    facts_upsert($r, ["corr_90d", 0.121534122245, "-", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: closes,btc_closes"]);
    reseal($r);
' "$RUN_DIR"
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked "代币经济学文档"
cr_rc "cover after 12-digit ratio facts exits 0" 0
cr_eq "correlation script row rounds beta_90d and corr_90d to 4 trimmed decimals" \
    "脚本入账：beta_90d=0.2422、corr_90d=0.1215（近 90 天对 BTC 的日收益）" \
    "$(awk -F'\t' '$1 == "correlation" && $4 ~ /^facts:/ { print $3; exit }' "$RUN_DIR/risks.tsv")"
cr_eq "liquidity script row writes volume_24h as integer dollars" \
    "脚本入账：只覆盖了成交额（volume_24h=9876543 美元）；盘口深度与零成交时段没有查" \
    "$(awk -F'\t' '$1 == "liquidity" && $4 ~ /^facts:/ { print $3; exit }' "$RUN_DIR/risks.tsv")"
cr_eq "facts.tsv keeps full-precision corr_90d untouched" "0.121534122245" \
    "$(awk -F'\t' '$1 == "corr_90d" { print $2; exit }' "$RUN_DIR/facts.tsv")"
