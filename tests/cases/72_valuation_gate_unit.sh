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
cr_out "the pass prints the rating draft line" '^评级: 买入（目标空间 900%）'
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
