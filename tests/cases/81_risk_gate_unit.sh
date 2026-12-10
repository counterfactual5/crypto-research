# 81_risk_gate_unit.sh — the risk gate (risk <运行编号> --done) and the stage's routing: next giving
# risk --done after 估值完成, the gate refusing with nothing registered (naming the five categories the
# facts cannot script, not the two it can, giving the cover command, saying it does not write for the
# model, the ledger untouched), refusing again with one category left and naming only that one, the
# script rows staying single through several writes, the gate passing once all seven are covered with
# 风险完成 and the three-state counts, state recording risk done with the seal changed, the list's
# coverage table of exactly seven lines matching the ledger, and next stopping at a DONE: line without
# any risk command once the stage is done. Expected texts are the GATE messages of
# docs/design/pipeline.md §3. Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # nothing here fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

script_count() { awk -F'\t' '$2 == "有记录" && $4 ~ /^facts:/ { c[$1]++ } END { print (c["correlation"] + 0) " " (c["liquidity"] + 0) }' "$RUN_DIR/risks.tsv"; }
FINDING_N=0
finding() { # <category> <text>: one finding under the thesis t01; the number keeps the name unique
    FINDING_N=$((FINDING_N + 1))
    cr_run bash "$ctl" risk "$RUN_ID" add --category "$1" --text "$2" --source "https://docs.example/$1" --severity high --thesis t01
    cr_rc "registering the $1 finding #$FINDING_N exits 0" 0
}

# ---- the walk to 估值完成 (facts, peers and state through Ledger.pm, then the claims/thesis/valuation walks)
cr_run bash "$ctl" init "风险闸门单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run) = @ARGV;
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
        ["beta_90d", 1.2, "-", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: closes,btc_closes"],
        ["corr_90d", 0.8, "-", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: closes,btc_closes"],
        ["volume_24h", 9876543, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    facts_upsert($run, @rows);
    peers_append($run, map { [$_->[0], $_->[1], "同赛道"] } @peers);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" verify "$RUN_ID"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "the thesis gate passes" 0
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the valuation script part runs" 0
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量" --evidence circ_supply
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the recalc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the valuation gate passes" 0

# ---- next routes to the risk gate once the valuation stage is done
cr_run bash "$ctl" next "$RUN_ID"
cr_rc "next exits 0" 0
cr_out "next names the risk stage" '^阶段：风险（七类逐类的发现与三态覆盖）$'
cr_eq "next gives the risk gate" "NEXT: bash scripts/crypto_research_ctl.sh risk $RUN_ID --done" \
    "$(printf '%s\n' "$CR_OUT" | tail -n 1)"

# ---- the gate with nothing registered: five named, the two script-backed not, nothing written
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the gate with nothing registered exits 3" 3
cr_out "the gate names the five uncovered categories" \
    '^GATE: 这些类别既没有发现、也没有覆盖行——闸门不代写：contracts,regulatory,concentration,unlocks,dependency$'
cr_no_out "the gate does not name the script-backed liquidity" 'liquidity'
cr_no_out "the gate does not name the script-backed correlation" 'correlation'
cr_out "the gate gives the cover command" "risk $RUN_ID cover --category contracts --state <检索范围内未发现|源不可用> --checked \"<实际查过的来源>\""
cr_out "the gate says it does not write for the model" '闸门不代写'
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_eq "the refused gate left the seal untouched" "$sig" "$(cat "$RUN_DIR/seal")"
cr_nofile "the refused gate did not create risks.tsv" "$RUN_DIR/risks.tsv"

# ---- one category left: the gate names only that one
finding contracts "发现：审计没过，管理员键能改逻辑"
finding regulatory "发现：证券认定的函件"
finding concentration "发现：前十大地址占七成"
cr_run bash "$ctl" risk "$RUN_ID" cover --category dependency --state 源不可用 --checked "DefiLlama 的排放接口要付费计划"
cr_rc "the dependency cover exits 0" 0
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the gate with unlocks left exits 3" 3
cr_out "the gate names only the one category left" '^GATE: 这些类别既没有发现、也没有覆盖行——闸门不代写：unlocks$'
cr_no_out "the gate no longer names the covered contracts" 'contracts'
sig="$(cat "$RUN_DIR/risks.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_eq "the refused gate still wrote nothing" "$sig" "$(cat "$RUN_DIR/risks.tsv"; cat "$RUN_DIR/seal")"

# ---- several more writes: the script rows stay single through every write
cr_run bash "$ctl" risk "$RUN_ID" cover --category unlocks --state 检索范围内未发现 --checked "代币经济学文档、官方公告"
cr_rc "the unlocks cover exits 0" 0
finding contracts "发现：同一类的第二条发现也入账"
finding regulatory "发现：监管口径的第二条"
cr_eq "the script rows are still single after five writes" "1 1" "$(script_count)"

# ---- the gate passes: 风险完成, the three-state counts, state done, seal changed
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" risk "$RUN_ID" --done
cr_rc "the gate passes once all seven categories are covered" 0
cr_out "the pass prints 风险完成" '^风险完成$'
cr_out "the pass counts the three states" '^覆盖: 有记录 5 类，检索范围内未发现 1 类，源不可用 1 类$'
cr_eq "state records risk done" "done" "$(awk -F'\t' '$1 == "risk" { print $2; exit }' "$RUN_DIR/state.tsv")"
cr_no_out "the pass changed the seal" "^$sig\$" "$(cat "$RUN_DIR/seal")"

# ---- the list: the coverage table is exactly seven lines in category order, matching the ledger
cr_run bash "$ctl" risk "$RUN_ID"
cr_rc "risk list exits 0" 0
cr_eq "the coverage table is the seven categories in order with the ledger's states" \
    "contracts	有记录
regulatory	有记录
concentration	有记录
unlocks	检索范围内未发现
liquidity	有记录
dependency	源不可用
correlation	有记录" \
    "$(printf '%s\n' "$CR_OUT" | awk -F'\t' 'NF == 2')"

# ---- next stops at a DONE: line or hands over to a later stage, without any risk command once done
cr_run bash "$ctl" next "$RUN_ID"
cr_out "next stops at a DONE: line or hands over to a later stage's command" \
    "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID.*)\$"
cr_no_out "next no longer gives a risk command" 'NEXT: bash scripts/crypto_research_ctl.sh risk '
cr_no_out "next no longer mentions the risk command" ' risk '
