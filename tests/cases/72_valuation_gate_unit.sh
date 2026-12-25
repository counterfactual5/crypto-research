# 72_valuation_gate_unit.sh — the valuation gate (valuation <run> --done) and the stage's write
# discipline: the gate refusing while the script part has not run, the auto-named missing scenarios,
# the signpost line, the "registered but not recalculated" refusal with the keys it names, the pass
# path (估值完成, the 评级 line, the state row), and every valuation write command exiting 3 with
# the GATE line once the stage is done with the seal untouched. Expected texts are the GATE messages of
# docs/design/pipeline.md §3. Offline: the ledger is seeded through Ledger.pm, no fetches, no research.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"

fcol() { awk -F'\t' -v k="$1" -v c="${2:-2}" '$1 == k { print $c; exit }' "$RUN_DIR/facts.tsv"; }

cr_run bash "$ctl" init "估值闸门单测" --asset HYPE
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
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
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

# ---- the gate before the script part
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate without a calc exits 3" 3
cr_out "the gate says the script part has not run" '^GATE: 估值的脚本部分还没算过：先执行 valuation '
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0" 0
cr_out "the first calc lists the missing assumptions" '^缺假设: supply_12m：assumption '
cr_out "the first calc lists the missing scenarios" '^缺情景: bear：scenario '

# ---- the ruling before both methods have results is refused (case 70 covers the usage errors)
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "原因"
cr_rc "a ruling while both methods are n.d. is refused" 1

# ---- the gate with scenarios missing: one line per grade
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate with the scenarios missing exits 3" 3
cr_out "the gate names the bear scenario" '^GATE: 三档情景缺：bear：scenario '
cr_out "the gate names the base scenario" '^GATE: 三档情景缺：base：scenario '
cr_out "the gate names the bull scenario" '^GATE: 三档情景缺：bull：scenario '

# ---- a registration without a recalculation: the gate names the keys it disagrees on
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate after an unrecalculated registration exits 3" 3
cr_out "the mismatch line names the keys" '^GATE: 账本里的登记改了、估值没有重算（对不上的键：.*tp_method1'
cr_out "the mismatch line says to recalc first" '先执行 valuation '
before="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" next "$RUN_ID"
cr_eq "the refused gate left the ledger untouched" "$before" "$(cat "$RUN_DIR/seal")"

# ---- the scenarios registered without signposts: one line naming the scenario ids
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate with the signposts missing exits 3" 3
cr_out "the gate names the bear scenario's missing signpost" '^GATE: 这些情景还没有路标：b01：signpost .* add --scenario b01'
cr_out "the gate names the base scenario's missing signpost" '^GATE: 这些情景还没有路标：b02：signpost .* add --scenario b02'
cr_out "the gate names the bull scenario's missing signpost" '^GATE: 这些情景还没有路标：b03：signpost .* add --scenario b03'

# ---- the signposts registered, still not recalculated: the mismatch again
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate with everything registered but not recalculated exits 3" 3
cr_out "the mismatch line is there again" '^GATE: 账本里的登记改了、估值没有重算（对不上的键：'

# ---- the recalc, then the gate passes: method 1 only (run numbers put divergence aside: method 2 n.d.)
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the recalc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the gate passes once everything is recalculated" 0
cr_out "the pass prints 估值完成" '^估值完成$'
cr_out "the pass prints the short rating line" '^评级: 买入（目标空间 900%）$'
cr_out "the pass prints the band legend as its own line" '^评级口径: 买入 >15%'
cr_eq "state records valuation done" "done" "$(awk -F'\t' '$1 == "valuation" { print $2 }' "$RUN_DIR/state.tsv")"
cr_eq "the target follows the only method with a result" "$(perl -e 'printf "%.12g", 803/8.03')" "$(fcol tp_target)"
cr_eq "the gate is re-runnable without writing" "0" "$(cr_run bash "$ctl" valuation "$RUN_ID" --done; echo "$CR_RC")"

# ---- once the stage is done no valuation command writes any more
sig="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerd --llama peer-d --basis "事后加的同业"
cr_rc "peer add after done exits 3" 3
cr_out "peer add after done carries the done GATE line" '^GATE: 估值阶段已完成，账本不再改写；要改估值，另起一个新运行$'
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "事后改的"
cr_rc "assumption add after done exits 3" 3
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "事后改的" --revenue 0.9 --multiple 0.9 --facts tvl
cr_rc "scenario add after done exits 3" 3
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 2 --reason "事后改的"
cr_rc "ruling add after done exits 3" 3
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 2 亿" --at "月初"
cr_rc "a scenario signpost after done exits 3" 3
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "a recalc after done exits 3" 3
cr_eq "the done refusals left the seal untouched" "$sig" "$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" facts "$RUN_ID"
cr_rc "facts still exits 0 after the stage is done" 0

# ---- thin peer set: one usable peer fails valuation --done (n < 2)
cr_run bash "$ctl" init "估值闸门单业不足" --asset HYPE
cr_rc "thin-peer init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run) = @ARGV;
    my @rows = (
        ["p01_market_cap", 730, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["p01_tvl", 73, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["p01_fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["p01_revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
        ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    );
    facts_upsert($run, @rows);
    peers_append($run, ["peera", "peer-a", "同赛道"]);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" verify "$RUN_ID"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "thin-peer calc still exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "thin-peer gate passes: no rating is a result, not a refusal" 0
cr_eq "thin-peer method 1 is n.d." "n.d." "$(fcol tp_method1 2)"
cr_eq "thin-peer method 1 notes the sample shortfall" "源不可用（同业费用/收入有效样本不足，n=1）" "$(fcol tp_method1 8)"
cr_eq "thin-peer method 2 is n.d." "n.d." "$(fcol tp_method2 2)"
cr_eq "thin-peer method 2 notes the sample shortfall" "源不可用（同业费用/收入有效样本不足，n=1）" "$(fcol tp_method2 8)"
cr_eq "thin-peer target price is n.d." "n.d." "$(fcol tp_target 2)"
cr_eq "thin-peer rating says 无法评级 with the sample reason" "无法评级（同业费用/收入有效样本不足，n=1）" \
    "$(awk -F'\t' '$2 == "rating" && $12 == "-" { print $4; exit }' "$RUN_DIR/judgments.tsv")"

# ---- supply_12m=260M with circ≈50M: valuation --done hard GATE (belt-and-suspenders)
# Seed the extreme assumption via Ledger so assumption add's [1/3,3] refuse is bypassed.
cr_run bash "$ctl" init "估值闸门供应量离谱" --asset HYPE
cr_rc "extreme-supply init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append judgments_append state_set reseal);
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
        ["circ_supply", 50000000, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    facts_upsert($run, @rows);
    peers_append($run, map { [$_->[0], $_->[1], "同赛道"] } @peers);
    judgments_append($run, ["assumption", "-", "supply_12m=260000000（依据：照抄冒烟）", "supply_12m", "260000000",
                            "-", "-", "[待证据]", "-", "-", "待证据", "2026-12-07T00:00:00Z"]);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" verify "$RUN_ID"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "extreme-supply calc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "extreme-supply gate exits 3" 3
cr_out "extreme-supply gate names the smoke fixture" '260000000'
cr_out "extreme-supply gate names the [0.5, 2.0] band" '\[0\.5, 2\.0\]'

# ---- peer=self already on the ledger: valuation --done GATE
cr_run bash "$ctl" init "估值闸门同业即主体" --asset HYPE
cr_rc "peer-self gate init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append table_upsert state_set reseal);
    my ($run) = @ARGV;
    my @peers = (
        ["hyperliquid", "hyperliquid", 730, 1095, 73, 6, 12],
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
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    facts_upsert($run, @rows);
    peers_append($run, map { [$_->[0], $_->[1], "同赛道"] } @peers);
    table_upsert($run, "scope.tsv", ["coingecko_id", "hyperliquid", "范围确认"]);
    table_upsert($run, "scope.tsv", ["llama_slug", "hyperliquid", "defillama 协议页"]);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" verify "$RUN_ID"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "peer-self calc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "peer-self gate exits 3" 3
cr_out "peer-self gate names the rule" '^GATE: 同业不能登记成主体自己$'

# ---- absurd peer fee multiple (NEAR-style ~3200×): valuation --done GATE
cr_run bash "$ctl" init "估值闸门同业倍数离谱" --asset HYPE
cr_rc "absurd-peer init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run) = @ARGV;
    # subject ann fees = 6×365/30 = 73 → mult_fees ≈ 13.7; p03 fees mult = 730000/73 ≈ 10000 (>1000 abs)
    my @peers = (
        ["peera", "peer-a", 730, 1095, 73, 6, 12],
        ["peerb", "peer-b", 1606, 2409, 146, 12, 24],
        ["peerc", "peer-c", 730000, 1095000, 730, 6, 6],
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
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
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
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "absurd-peer calc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "absurd-peer gate exits 3" 3
cr_out "absurd-peer gate names the extreme multiple rule" '^GATE: 同业倍数相对主体偏离过大'
cr_out "absurd-peer gate names p03" 'p03'
cr_out "absurd-peer gate names the absolute fee cap" '绝对上限 1000'

# ---- ruling prose cites a stale multiple (346× vs ~30 median): GATE
cr_run bash "$ctl" init "估值闸门裁定过时" --asset HYPE
cr_rc "stale-ruling init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run) = @ARGV;
    my @peers = (
        ["peera", "peer-a", 730, 1095, 73, 6, 12],
        ["peerb", "peer-b", 1606, 2409, 146, 12, 24],
        ["peerc", "peer-c", 730, 1095, 73, 6, 12],
    );
    my ($i, @rows) = (0);
    for my $p (@peers) {
        my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
        my $n = sprintf("p%02d", $i);
        push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_fdv", $fd, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_tvl", $tvl, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_fees_30d", $f, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_revenue_30d", $r, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_holders_revenue_30d", $r, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    }
    push @rows,
        ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
        ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["holders_revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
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
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "二成"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "stale-ruling calc exits 0" 0
# Force divergence >20% so a ruling is required, then register a stale-multiple reason.
# Hand-check: if methods already diverge the gate asks for ruling; otherwise inject via mismatch path.
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "第二法终点价值压在同业中位收入倍数（30 天年化口径 346 倍）上，该中位的有效样本只有 VIRTUAL 一家"
cr_rc "stale-ruling add exits 0 when methods exist" 0
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "stale-ruling recalc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "stale-ruling gate exits 3" 3
cr_out "stale-ruling gate names the cited multiple" '裁定理由引用的倍数 346'

# ---- ruling prose citing the holders_revenue median multiple must match it, not only fees/rev/tvl
# Expected independently: peer mc=1460, fdv=2920, tvl=292, fees_1y=73, rev_1y=73, hr_1y=730 ->
# peer mults fees=20, rev=20, tvl=5, holders_revenue=2 (fdv: 40,40,10,4); medians unchanged across 3 peers.
# Subject mc=fdv=1460, tvl=292, fees_1y=73, rev_1y=146 (no holders_1y) -> subject mults {20,10,5}; none near 2x.
# With G=20, HS=50, R=20, S=8.03: hrev12 = 146*1.2*0.5 = 87.6 -> tp2 = 87.6*(1+2)/1.2/8.03 = 219/8.03.
cr_run bash "$ctl" init "估值闸门裁定持币人收入中位" --asset HYPE
cr_rc "holder-median ruling init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run) = @ARGV;
    my @peers = (
        ["peera", "peer-a"],
        ["peerb", "peer-b"],
        ["peerc", "peer-c"],
    );
    my ($i, @rows) = (0);
    for my $p (@peers) {
        my ($id, $slug) = @$p; $i++;
        my $n = sprintf("p%02d", $i);
        push @rows, ["${n}_market_cap", 1460, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_fdv", 2920, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_tvl", 292, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_fees_1y", 73, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_revenue_1y", 73, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                    ["${n}_holders_revenue_1y", 730, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    }
    push @rows,
        ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
        ["market_cap", 1460, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fdv", 1460, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["tvl", 292, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fees_1y", 73, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["revenue_1y", 146, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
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
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 20 --basis "增长两成"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "二成"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "holder-median ruling calc exits 0" 0
cr_eq "holder-median ruling fixture method 2 uses holders_revenue median" "$(perl -e 'printf "%.12g", 219/8.03')" "$(fcol tp_method2)"
cr_eq "holder-median ruling fixture holder median is 2" "2" "$(fcol peer_median_mult_holders_revenue)"
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 2 --reason "采用第 2 法：同业持币人收入倍数中位为 2 倍，按持币人经济流折算更直接"
cr_rc "holder-median ruling add exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "holder-median ruling recalc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "ruling citing holder median multiple passes the gate" 0
cr_out "holder-median ruling gate prints 估值完成" '^估值完成$'

# ---- stale peer as_of excluded from median (Chutes-style)
# Expected independently: subject as_of 2026-12-07; p03 as_of 2026-09-01 (>14d older).
# Fresh peers p01,p02 fees mult = market_cap / (fees_30d*365/30):
#   p01: 730 / (6*365/30) = 730/73 = 10; p02: 1606/146 = 11; median of {10,11} = 10.5
#   (p03 would be 730/73=10 if included → median 10)
cr_run bash "$ctl" init "估值闸门陈旧同业" --asset HYPE
cr_rc "stale-peer init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set table_upsert reseal);
    my ($run) = @ARGV;
    my $fresh = "2026-12-07T00:00:00Z";
    my $stale = "2026-09-01T00:00:00Z";
    my @rows = (
        ["p01_market_cap", 730, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p01_fdv", 1095, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p01_tvl", 73, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p01_fees_30d", 6, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p01_revenue_30d", 12, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p02_market_cap", 1606, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p02_fdv", 2409, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p02_tvl", 146, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p02_fees_30d", 12, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p02_revenue_30d", 24, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p03_market_cap", 730, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p03_fdv", 1095, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["p03_tvl", 73, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["p03_fees_30d", 6, "USD", "DefiLlama", "-", $stale, $fresh, ""],
        ["p03_revenue_30d", 12, "USD", "DefiLlama", "-", $stale, $fresh, ""],
        ["price", 10, "USD", "测算", "-", $fresh, $fresh, "inputs: price_binance"],
        ["market_cap", 1000, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["fdv", 1500, "USD", "CoinGecko", "-", $fresh, $fresh, ""],
        ["tvl", 250, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["fees_30d", 6, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
        ["revenue_30d", 12, "USD", "DefiLlama", "-", $fresh, $fresh, ""],
    );
    facts_upsert($run, @rows);
    peers_append($run, ["peera","peer-a","同赛道"], ["peerb","peer-b","同赛道"], ["peerc","peer-c","同赛道"]);
    table_upsert($run, "scope.tsv", ["as_of", $fresh, "范围确认时刻（UTC）"]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 8.03 --basis "12 个月后的流通量"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "二成"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "stale-peer calc exits 0" 0
cr_eq "stale p03 excluded: fees median is 10.5 not 10" "10.5" "$(fcol peer_median_mult_fees)"
cr_has "fees median notes 剔除陈旧 p03" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*剔除陈旧: p03'
cr_has "p03 mult row notes 序列陈旧" "$RUN_DIR/facts.tsv" 'p03_mult_fees.*序列陈旧，未进中位'

# ---- a subject without fees or revenue: its n.d. rows carry the fetch time, which is no window end, so
# peers are not judged stale against it. p01: 730/(6*365/30) = 10; p02: 1606/146 = 11; median = 10.5
cr_run bash "$ctl" init "估值闸门主体无流量" --asset HYPE
cr_rc "no-flow subject init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
now="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; old="$(date -u -v-30d +%Y-%m-%dT%H:%M:%SZ)"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set table_upsert reseal);
    my ($run, $now, $old) = @ARGV;
    my @rows = (
        ["p01_market_cap", 730, "USD", "CoinGecko", "-", $old, $now, ""],
        ["p01_fdv", 1095, "USD", "CoinGecko", "-", $old, $now, ""],
        ["p01_tvl", 73, "USD", "DefiLlama", "-", $old, $now, ""],
        ["p01_fees_30d", 6, "USD", "DefiLlama", "-", $old, $now, ""],
        ["p01_revenue_30d", 12, "USD", "DefiLlama", "-", $old, $now, ""],
        ["p02_market_cap", 1606, "USD", "CoinGecko", "-", $old, $now, ""],
        ["p02_fdv", 2409, "USD", "CoinGecko", "-", $old, $now, ""],
        ["p02_tvl", 146, "USD", "DefiLlama", "-", $old, $now, ""],
        ["p02_fees_30d", 12, "USD", "DefiLlama", "-", $old, $now, ""],
        ["p02_revenue_30d", 24, "USD", "DefiLlama", "-", $old, $now, ""],
        ["price", 10, "USD", "测算", "-", $now, $now, "inputs: price_binance"],
        ["market_cap", 1000, "USD", "CoinGecko", "-", $now, $now, ""],
        ["fdv", 1500, "USD", "CoinGecko", "-", $now, $now, ""],
        ["tvl", 250, "USD", "DefiLlama", "-", $now, $now, ""],
        ["fees_30d", "n.d.", "USD", "DefiLlama", "-", $now, $now, "源不可用（端点无费用序列）"],
        ["revenue_30d", "n.d.", "USD", "DefiLlama", "-", $now, $now, "源不可用（端点无收入序列）"],
    );
    facts_upsert($run, @rows);
    peers_append($run, ["peera","peer-a","同赛道"], ["peerb","peer-b","同赛道"]);
    table_upsert($run, "scope.tsv", ["as_of", $now, "范围确认时刻（UTC）"]);
    state_set($run, $_, "done") for qw(scope market fundamentals thesis);
    reseal($run);
' "$RUN_DIR" "$now" "$old"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "no-flow subject calc exits 0" 0
cr_eq "peers are not stale against the subject's fetch time: fees median is 10.5" "10.5" "$(fcol peer_median_mult_fees)"
cr_eq "no peer is excluded as stale" 0 "$(grep -c '剔除陈旧' "$RUN_DIR/facts.tsv" || true)"

# ---- unlocks claim + supply_12m ≈ circ_supply → GATE
cr_run bash "$ctl" init "估值闸门解锁与供给脱节" --asset HYPE
cr_rc "unlock-flat init exits 0" 0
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
        ["circ_supply", 100, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
    facts_upsert($run, @rows);
    peers_append($run, map { [$_->[0], $_->[1], "同赛道"] } @peers);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "未来 12 个月解锁约 20%" --source "https://docs.example/u" --date 2026-06
cr_run bash "$ctl" verify "$RUN_ID"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 100 --basis "误抄流通量"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "二成"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b03 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "unlock-flat calc exits 0" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "unlock-flat gate exits 3" 3
cr_out "unlock-flat gate names almost-unchanged supply" '^GATE: 有解锁主张却 supply_12m 相对 circ_supply 几乎不变'
