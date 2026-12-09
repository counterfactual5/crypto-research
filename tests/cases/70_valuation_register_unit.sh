# 70_valuation_register_unit.sh — the valuation stage's register commands on a run whose thesis stage is
# done: every valuation command exiting 3 with the GATE line before 论点完成, the usage errors and
# refusals of peer / assumption / scenario / ruling / signpost --scenario one by one with nothing
# written, a successful peer registration against a local stub (the peers.tsv row and the seven fact
# rows), duplicate refusals, the assumption supersede and the 待证据 shape, the scenario row shape and
# supersede, the scenario signpost row shape with its refusals, and the ruling refusal while the two
# methods have no results. Expected values are hand-copied from the column table of
# docs/design/pipeline.md §1. Offline: a stub fetch, no research entry.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"

cat > "$tmp/stub.sh" <<'STUB'
#!/usr/bin/env bash
# the fetch stand-in for peer add: STUB_PEER_MARKETS answers /coins/markets for the ids it holds (an
# id without a fixture is left out of the answer, the way the live endpoint behaves), STUB_PEER_TVL
# answers /tvl/peer-a, STUB_PEER_TVL_B answers /tvl/peer-b, STUB_PEER_CHART answers every summary
# chart, STUB_PEER_MODE=down answers nothing (exit 1), STUB_PEER_LLAMA=down answers nothing only on
# api.llama.fi.
set -u
url="$1"; out="$2"
case "${STUB_PEER_MODE:-ok}" in down) exit 1 ;; esac
rest="${url#*://}"; host="${rest%%/*}"; rest="${rest#*/}"
q=""; case "$rest" in *\?*) q="${rest#*\?}"; rest="${rest%%\?*}" ;; esac
path="/$rest"
if [[ "$host" == api.coingecko.com && "$path" == /api/v3/coins/markets ]]; then
    ids="$(printf '%s\n' "$q" | tr '&' '\n' | sed -n 's/^ids=//p' | head -n 1)"
    printf '%s\n' 200
    if [[ -n "${STUB_PEER_MARKETS:-}" ]]; then
        STUB_PEER_MARKETS="$STUB_PEER_MARKETS" STUB_IDS="$ids" perl -MJSON::PP -e '
            my ($ids, $out) = ($ENV{STUB_IDS}, $ARGV[0]);
            open my $h, "<", $ENV{STUB_PEER_MARKETS} or exit 1;
            my $all = JSON::PP->new->decode(do { local $/; <$h> });
            my @r;
            for my $id (split /,/, $ids) { push @r, grep { ($_->{id} // "") eq $id } @$all }
            open my $o, ">", $out or exit 1;
            print {$o} JSON::PP->new->canonical->encode(\@r);' "$out"
    else
        printf '[]' > "$out"
    fi
    exit 0
fi
if [[ "$host" == api.llama.fi && "${STUB_PEER_LLAMA:-ok}" == down ]]; then exit 1; fi
if [[ "$host" == api.llama.fi ]]; then
    case "$path" in
        /tvl/peer-a) printf '%s\n' 200; printf '%s\n' "${STUB_PEER_TVL:-}" > "$out"; exit 0 ;;
        /tvl/peer-b) printf '%s\n' 200; printf '%s\n' "${STUB_PEER_TVL_B:-}" > "$out"; exit 0 ;;
        /tvl/*) printf '%s\n' 404; printf '%s' '{"error":"no fixture"}' > "$out"; exit 0 ;;
        /summary/fees/*) printf '%s\n' 200; cat "${STUB_PEER_CHART:-/dev/null}" > "$out" 2>/dev/null || exit 1; exit 0 ;;
    esac
fi
printf '%s\n' 404
printf '%s' '{"error":"no fixture"}' > "$out"
exit 0
STUB
export CRYPTO_RESEARCH_FETCH="bash $tmp/stub.sh"
printf '%s\n' '[{"id":"peera","symbol":"peera","name":"Peer A","current_price":1,"market_cap":500,"fully_diluted_valuation":750,"total_volume":1,"circulating_supply":5},{"id":"peerb","symbol":"peerb","name":"Peer B","current_price":2,"market_cap":900,"fully_diluted_valuation":1200,"total_volume":1,"circulating_supply":9}]' > "$tmp/markets.json"
perl -MJSON::PP -e 'my @p = map { [900_000_000 + $_ * 86_400, 2] } 0 .. 29; print JSON::PP->new->canonical->encode({slug => "peer-a", totalDataChart => \@p}), "\n"' > "$tmp/chart.json"
export STUB_PEER_MARKETS="$tmp/markets.json" STUB_PEER_TVL=250 STUB_PEER_CHART="$tmp/chart.json"
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh" # verify records 源不可用 without research

seed() { # <question>: init, seed facts/state, verify (源不可用), thesis t01 with signpost s01, the gate
    local q="$1"
    cr_run bash "$ctl" init "$q" --asset HYPE
    cr_rc "init exits 0" 0
    id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
    RUN_ID="$id"; RUN_DIR="$home/$id"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert state_set reseal);
        my ($run) = @ARGV;
        facts_upsert($run,
            ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
            ["market_cap", 1000, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["fdv", 1500, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["circ_supply", 100, "枚", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["tvl", 250, "USD", "DefiLlama", "/tvl/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
            ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
        state_set($run, $_, "done") for qw(scope market fundamentals);
        reseal($run);
    ' "$RUN_DIR"
    cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
    cr_run bash "$ctl" verify "$RUN_ID"
    cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
    cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" thesis "$RUN_ID" --done
    cr_rc "the thesis gate passes" 0
}

# ---- before 论点完成 every valuation command exits 3 with the GATE line
cr_run bash "$ctl" init "估值闸门单测" --asset HYPE
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "valuation before the thesis stage is done exits 3" 3
cr_out "the refusal carries the thesis GATE line" '^GATE: 论点阶段还没完成：估值接在论点之后（next 会给出命令）$'
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "依据"
cr_rc "peer add before the thesis stage is done exits 3" 3
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "依据"
cr_rc "assumption add before the thesis stage is done exits 3" 3
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "假设" --revenue 0.8 --multiple 0.8 --facts tvl
cr_rc "scenario add before the thesis stage is done exits 3" 3
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "原因"
cr_rc "ruling add before the thesis stage is done exits 3" 3
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "a scenario signpost before the thesis stage is done exits 3" 3
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "the valuation gate before the thesis stage is done exits 3" 3
cr_eq "nothing was written before 论点完成" "scope.tsv state.tsv" "$(cd "$RUN_DIR" && ls *.tsv | paste -sd' ' -)"

# ---- the thesis stage done: the register commands against the stub
seed "估值登记单测"

cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "同赛道：永续合约 DEX"
cr_rc "peer add with both ids answering exits 0" 0
cr_eq "peer add prints the allocated id" "p01" "$CR_OUT"
cr_eq "the peers.tsv row is id, coingecko id, slug, basis" "p01|peera|peer-a|同赛道：永续合约 DEX" \
    "$(awk -F'\t' '{ print $1 "|" $2 "|" $3 "|" $4 }' "$RUN_DIR/peers.tsv")"
cr_eq "p01_market_cap is booked from /coins/markets" "500|CoinGecko" \
    "$(awk -F'\t' '$1 == "p01_market_cap" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_has "the market cap row names the endpoint" "$RUN_DIR/facts.tsv" 'p01_market_cap.*api/v3/coins/markets'
cr_eq "p01_fdv is booked" "750" "$(awk -F'\t' '$1 == "p01_fdv" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "p01_tvl is booked from DefiLlama" "250|DefiLlama" \
    "$(awk -F'\t' '$1 == "p01_tvl" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "p01_fees_30d is the last 30 chart points summed" "60" \
    "$(awk -F'\t' '$1 == "p01_fees_30d" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "p01_fees_1y is n.d. with 历史不足" "n.d." \
    "$(awk -F'\t' '$1 == "p01_fees_1y" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_has "the short window names the reason" "$RUN_DIR/facts.tsv" 'p01_fees_1y.*历史不足（现有 30 天，需要 365 天）'
cr_eq "p01_revenue_30d is booked from the revenue chart" "60" \
    "$(awk -F'\t' '$1 == "p01_revenue_30d" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "p01_revenue_1y is n.d." "n.d." \
    "$(awk -F'\t' '$1 == "p01_revenue_1y" { print $2; exit }' "$RUN_DIR/facts.tsv")"

before="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-x --basis "重复的 id"
cr_rc "a repeated CoinGecko id is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerx --llama peer-a --basis "重复的协议标识"
cr_rc "a repeated slug is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko nosuchcoin --llama peer-z --basis "随手写的"
cr_rc "an id the market answer lacks exits 3" 3
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama nosuch-slug --basis "随手写的"
cr_rc "a slug without a TVL exits 3" 3
STUB_PEER_MODE=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "a fetch without a response exits 3" 3
cr_out "the down fetch says 源不可用" '源不可用'
STUB_PEER_LLAMA=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "a DefiLlama without a response exits 3" 3
cr_out "the DefiLlama-down refusal says the endpoint did not answer" 'DefiLlama 的 /tvl 没有响应'
cr_eq "a dead endpoint is not reported as a wrong slug" 0 "$(printf '%s\n' "$CR_OUT" | grep -c '没有这个协议标识')"
STUB_PEER_TVL_B="not a number" cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "a TVL answer that is not a number exits 3" 3
cr_out "the non-numeric TVL refusal names the slug" 'DefiLlama 没有这个协议标识：peer-b'
cr_eq "the refused registrations wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"

# ---- the usage errors and refusals of peer add, one by one
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a
cr_rc "peer add without --basis is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --basis "依据"
cr_rc "peer add without --llama is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --llama peer-a --basis "依据"
cr_rc "peer add without --coingecko is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko 'bad id' --llama peer-a --basis "依据"
cr_rc "an id with an illegal character is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama 'bad/slug' --basis "依据"
cr_rc "a slug with an illegal character is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis ""
cr_rc "an empty basis is refused (peer add)" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "$(printf 'a\tb')"
cr_rc "a tab in the basis is refused (peer add)" 1
cr_eq "the refused peers wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"

# ---- assumption add: rows, supersede, usage errors and refusals
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 80.3 --basis "按解锁表推到 12 个月后" --evidence circ_supply
cr_rc "assumption add with evidence exits 0" 0
cr_eq "the first assumption gets a01" "a01" "$CR_OUT"
cr_eq "the assumption row holds key/value in 观测量/阈值 and the evidence in 来源/引用" \
    "assumption|-|supply_12m=80.3（依据：按解锁表推到 12 个月后）|supply_12m|80.3|-|-|circ_supply|-|circ_supply|-" \
    "$(awk -F'\t' '$1 == "a01" { print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $10 "|" $11 "|" $12 }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 20 --basis "按近一年的收入趋势"
cr_eq "an assumption without evidence gets a02" "a02" "$CR_OUT"
cr_eq "the assumption without evidence is flagged 待证据" \
    "assumption|-|revenue_growth=20（依据：按近一年的收入趋势）|revenue_growth|20|-|-|[待证据]|-|-|待证据" \
    "$(awk -F'\t' '$1 == "a02" { print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $10 "|" $11 "|" $12 }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 90 --basis "改按新的解锁表" --evidence circ_supply
cr_eq "the re-registered key gets a03" "a03" "$CR_OUT"
cr_eq "the superseded assumption row names its successor" "已被 a03 取代" \
    "$(awk -F'\t' '$1 == "a01" { print $12; exit }' "$RUN_DIR/judgments.tsv")"
cr_eq "the new assumption row is active" "-" \
    "$(awk -F'\t' '$1 == "a03" { print $12; exit }' "$RUN_DIR/judgments.tsv")"

j_before="$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" assumption "$RUN_ID" add --key beta --value 1 --basis "随手写的"
cr_rc "a key outside the four is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value abc --basis "随手写的"
cr_rc "a value that is not a number is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 0 --basis "随手写的"
cr_rc "supply_12m of zero is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value -1 --basis "随手写的"
cr_rc "a negative supply_12m is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 101 --basis "随手写的"
cr_rc "holder_share above 100 is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value -1 --basis "随手写的"
cr_rc "a negative holder_share is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 0 --basis "随手写的"
cr_rc "discount_rate of zero is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1
cr_rc "an assumption without a basis is refused" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "" --evidence circ_supply
cr_rc "an empty basis is refused (assumption add)" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "$(printf 'a\tb')"
cr_rc "a tab in the basis is refused (assumption add)" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "随手写的" --evidence nosuchkey
cr_rc "evidence naming an unknown fact is refused" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1 --basis "随手写的" --evidence c99
cr_rc "evidence naming an unknown claim is refused" 1
cr_eq "the refused assumptions wrote nothing" "$j_before" "$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"

# ---- scenario add: rows, supersede, usage errors and refusals
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "费用与收入都下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_rc "scenario add exits 0" 0
cr_eq "the first scenario gets b01" "b01" "$CR_OUT"
cr_eq "the scenario row holds name:text, revenue,multiple and the ratios" \
    "scenario|-|bear：费用与收入都下滑两成|revenue,multiple|0.8,0.8|12 个月后|-|-|-|tvl|-" \
    "$(awk -F'\t' '$1 == "b01" { print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $10 "|" $11 "|" $12 }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "改按五成下滑" --revenue 0.5 --multiple 0.5 --facts tvl
cr_eq "the re-registered grade gets b02" "b02" "$CR_OUT"
cr_eq "the superseded scenario names its successor" "已被 b02 取代" \
    "$(awk -F'\t' '$1 == "b01" { print $12; exit }' "$RUN_DIR/judgments.tsv")"

j_before="$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" scenario "$RUN_ID" add --name sideways --text "横盘" --revenue 1 --multiple 1 --facts tvl
cr_rc "a name outside the three grades is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 0.9 --facts tvl
cr_rc "a base scenario whose ratios are not both 1 is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "零比例" --revenue 0 --multiple 0.8 --facts tvl
cr_rc "a zero ratio is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "负比例" --revenue -1 --multiple 0.8 --facts tvl
cr_rc "a negative ratio is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "非数比例" --revenue x --multiple 0.8 --facts tvl
cr_rc "a ratio that is not a number is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "什么都不引" --revenue 0.8 --multiple 0.8
cr_rc "a scenario without facts or claims is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --revenue 0.8 --multiple 0.8 --facts tvl
cr_rc "a scenario without a text is refused" 1
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "$(printf 'a\tb')" --revenue 0.8 --multiple 0.8 --facts tvl
cr_rc "a tab in the text is refused" 1
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "引用不存在的事实" --revenue 0.8 --multiple 0.8 --facts nosuchkey
cr_rc "a scenario citing an unknown fact is refused" 1
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "引用不存在的主张" --revenue 0.8 --multiple 0.8 --claims c99
cr_rc "a scenario citing an unknown claim is refused" 1
cr_eq "the refused scenarios wrote nothing" "$j_before" "$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"

# ---- signpost add --scenario: exactly one owner, the scenario must be registered and active
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "giving --thesis and --scenario together is a usage error" 2
cr_run bash "$ctl" signpost "$RUN_ID" add --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "giving neither owner is a usage error" 2
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b99 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "a signpost under an unknown scenario is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "a signpost under a superseded scenario is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --scenario b02 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_rc "a scenario signpost exits 0" 0
cr_eq "the scenario signpost continues the s sequence" "s02" "$CR_OUT"
cr_eq "the scenario signpost carries the scenario in 论点 and 引用" \
    "signpost|b02|-|费用|低于 1 亿|月初|-|-|-|b02|-" \
    "$(awk -F'\t' '$1 == "s02" { print $2 "|" $3 "|" $4 "|" $5 "|" $6 "|" $7 "|" $8 "|" $9 "|" $10 "|" $11 "|" $12 }' "$RUN_DIR/judgments.tsv")"

# ---- ruling add: follow in 1|2, a reason, and both methods with results
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "the script part runs once the peers are there" 0
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "原因"
cr_rc "a ruling while the two methods have no results is refused" 1
j_before="$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 3 --reason "原因"
cr_rc "a follow outside 1|2 is a usage error" 2
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1
cr_rc "a ruling without a reason is refused" 1
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "$(printf 'a\tb')"
cr_rc "a tab in the reason is refused" 1
cr_eq "the refused rulings wrote nothing" "$j_before" "$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"

# ---- usage surface
cr_run bash "$ctl" peer "$RUN_ID"
cr_rc "peer without add is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" no-such-action
cr_rc "an unknown assumption action is a usage error" 2
cr_run bash "$ctl" scenario "$RUN_ID" no-such-action
cr_rc "an unknown scenario action is a usage error" 2
cr_run bash "$ctl" ruling "$RUN_ID" no-such-action
cr_rc "an unknown ruling action is a usage error" 2
cr_run bash "$ctl" valuation "$RUN_ID" --done extra
cr_rc "the gate with a stray argument is a usage error" 2
cr_run bash "$ctl" help
cr_rc "help exits 0" 0
cr_out "help lists peer" 'crypto_research_ctl\.sh peer '
cr_out "help lists assumption" 'crypto_research_ctl\.sh assumption '
cr_out "help lists scenario" 'crypto_research_ctl\.sh scenario '
cr_out "help lists valuation" 'crypto_research_ctl\.sh valuation '
