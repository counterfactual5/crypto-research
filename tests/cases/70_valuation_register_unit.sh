# 70_valuation_register_unit.sh — the valuation stage's register commands on a run whose thesis stage is
# done: every valuation command exiting 3 with the GATE line before 论点完成, the usage errors and
# refusals of peer / assumption / scenario / ruling / signpost --scenario one by one with nothing
# written, a successful peer registration against a local stub (the peers.tsv row and the seven fact
# rows), duplicate refusals, the assumption supersede and the 待证据 shape, the scenario row shape and
# supersede, the scenario signpost row shape with its refusals, and the ruling refusal while the two
# methods have no results. Expected values are hand-copied from the column table of
# docs/design/pipeline.md §1. Offline: a stub fetch, no research entry.
# The last section covers the fallback source: --paprika names a CoinPaprika id that is used only when
# /coins/markets does not answer, with the FDV derived from price × total_supply. The one after it covers
# the repeated form: several peers in one command, one /coins/markets request for all of them, and nothing
# written unless every peer of the batch checks out.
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
# api.llama.fi, STUB_PEER_CG=down answers nothing only on api.coingecko.com, STUB_PEER_PAPRIKA is the
# body /v1/tickers answers with (an empty one answers {}).
set -u
url="$1"; out="$2"
# STUB_PEER_LOG, when set, records every URL the code under test asks for (one line each)
if [[ -n "${STUB_PEER_LOG:-}" ]]; then printf '%s\n' "$url" >> "$STUB_PEER_LOG"; fi
# STUB_PEER_FLAKY_SUBSTR matches a URL substring that fails with no response (exit 1) for its first
# STUB_PEER_FLAKY_FAILS calls (counted in the file STUB_PEER_FLAKY_COUNT across invocations)
if [[ -n "${STUB_PEER_FLAKY_SUBSTR:-}" && "$url" == *"${STUB_PEER_FLAKY_SUBSTR}"* ]]; then
    cf="${STUB_PEER_FLAKY_COUNT:?STUB_PEER_FLAKY_COUNT is required with STUB_PEER_FLAKY_SUBSTR}"
    n=0; [[ -f "$cf" ]] && n="$(cat "$cf")"
    n=$((n + 1)); printf '%s\n' "$n" > "$cf"
    if (( n <= ${STUB_PEER_FLAKY_FAILS:-1} )); then exit 1; fi
fi
case "${STUB_PEER_MODE:-ok}" in down) exit 1 ;; esac
rest="${url#*://}"; host="${rest%%/*}"; rest="${rest#*/}"
q=""; case "$rest" in *\?*) q="${rest#*\?}"; rest="${rest%%\?*}" ;; esac
path="/$rest"
if [[ "$host" == api.coingecko.com && "${STUB_PEER_CG:-ok}" == down ]]; then exit 1; fi
if [[ "$host" == api.coinpaprika.com && "$path" == /v1/tickers/* ]]; then
    printf '%s\n' 200
    if [[ -n "${STUB_PEER_PAPRIKA:-}" ]]; then cat "$STUB_PEER_PAPRIKA" > "$out"; else printf '{}' > "$out"; fi
    exit 0
fi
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
        /tvl/peer-c) printf '%s\n' 200; printf '%s\n' "${STUB_PEER_TVL_C:-}" > "$out"; exit 0 ;;
        /tvl/peer-d) printf '%s\n' 200; printf '%s\n' "${STUB_PEER_TVL_D:-}" > "$out"; exit 0 ;;
        /tvl/*) printf '%s\n' 404; printf '%s' '{"error":"no fixture"}' > "$out"; exit 0 ;;
        /summary/fees/*)
            if [[ "${STUB_PEER_NO_CHARTS:-}" == 1 || "$path" == *nosuch* ]]; then
                printf '%s\n' 404; printf '%s' '{"error":"no chart"}' > "$out"; exit 0
            fi
            if [[ "${STUB_PEER_NO_HR:-}" == 1 && "$q" == dataType=dailyHoldersRevenue ]]; then
                printf '%s\n' 404; printf '%s' '{"error":"no holders chart"}' > "$out"; exit 0
            fi
            printf '%s\n' 200; cat "${STUB_PEER_CHART:-/dev/null}" > "$out" 2>/dev/null || exit 1; exit 0 ;;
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

seed() { # <question> [<assertion name prefix>]: init, seed facts/state, verify (源不可用), thesis t01 with
           # signpost s01, the gate. The prefix keeps a second seeded run from repeating an assertion name.
    local q="$1" pre="${2:-}"
    cr_run bash "$ctl" init "$q" --asset HYPE
    cr_rc "${pre}init exits 0" 0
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
    cr_rc "${pre}the thesis gate passes" 0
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
cr_rc "a slug without TVL and without fee charts exits 3" 3
cr_out "unknown slug refusal names 协议标识无法确认" '协议标识无法确认：nosuch-slug'
STUB_PEER_MODE=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "a fetch without a response exits 3" 3
cr_out "the down fetch says 源不可用" '源不可用'
STUB_PEER_LLAMA=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "a DefiLlama without a response exits 3" 3
cr_out "the DefiLlama-down refusal says the endpoint did not answer" 'DefiLlama 的 /tvl 没有响应'
cr_eq "a dead endpoint is not reported as a wrong slug" 0 "$(printf '%s\n' "$CR_OUT" | grep -c '没有这个协议标识')"
# Non-numeric TVL is allowed when fees/revenue charts exist (stub peer-b has charts).
STUB_PEER_TVL_B="not a number" cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "TVL 非数字但有费用图"
cr_rc "non-numeric TVL with fee charts registers" 0
cr_eq "TVL books as n.d." "n.d." "$(awk -F'\t' '$1=="p02_tvl"{print $2; exit}' "$RUN_DIR/facts.tsv")"
# Wipe peer-b so later cases still see an empty slot; re-seed seal baseline.
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(read_tsv write_atomic reseal);
    my ($run)=@ARGV;
    my @p = grep { $_->[0] ne "p02" } read_tsv("$run/peers.tsv");
    write_atomic("$run/peers.tsv", join("", map { join("\t", @$_)."\n" } @p));
    my @f = grep { $_->[0] !~ /\Ap02_/ } read_tsv("$run/facts.tsv");
    write_atomic("$run/facts.tsv", join("", map { join("\t", @$_)."\n" } @f));
    reseal($run);
' "$RUN_DIR"
before="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"
# TVL non-numeric AND no fee/revenue charts → still refuse
STUB_PEER_TVL_B="not a number" STUB_PEER_NO_CHARTS=1 cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "随手写的"
cr_rc "non-numeric TVL without fee charts exits 3" 3
cr_out "refusal names 协议标识无法确认" '协议标识无法确认：peer-b'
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

# ---- peer cannot be the subject (scope coingecko_id / llama_slug)
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(table_upsert reseal);
    my ($run) = @ARGV;
    table_upsert($run, "scope.tsv", ["coingecko_id", "hyperliquid", "范围确认"]);
    table_upsert($run, "scope.tsv", ["llama_slug", "hyperliquid", "defillama 协议页"]);
    reseal($run);
' "$RUN_DIR"
before="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko hyperliquid --llama peer-b --basis "误把主体当同业"
cr_rc "peer add matching the subject CoinGecko id is refused" 1
cr_out "the peer=self refusal names the rule" '同业不能登记成主体自己'
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama hyperliquid --basis "误把主体协议标识当同业"
cr_rc "peer add matching the subject llama slug is refused" 1
cr_out "the peer=self slug refusal names the rule" '同业不能登记成主体自己'
cr_eq "peer=self refusals wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"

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
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 101 --basis "随手写的" --tier A
cr_rc "holder_share above 100 is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value -1 --basis "随手写的" --tier A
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

# ---- supply_12m vs circ_supply: extreme ratios refuse at assumption add (circ≈100 in this seed)
j_before="$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 260000000 --basis "照抄冒烟" --evidence circ_supply
cr_rc "supply_12m far above circ_supply is refused" 1
cr_out "the extreme supply refusal names the smoke fixture" '260000000'
cr_out "the extreme supply refusal names the ratio band" '1/3'
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "过小" --evidence circ_supply
cr_rc "supply_12m far below circ_supply is refused" 1
cr_eq "extreme supply_12m refusals wrote nothing" "$j_before" "$(cat "$RUN_DIR/judgments.tsv"; cat "$RUN_DIR/seal")"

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

# ---- the fallback source: --paprika names the CoinPaprika id, used only when /coins/markets does not answer
# The fixture values are worked out by hand, not by the code under test: the CoinPaprika answer says
# price 2 and total_supply 600, so the derived FDV is 2 × 600 = 1200; market_cap 900 is taken as the
# answer states it, and the TVL 250 is the stub's /tvl/peer-b.
printf '%s\n' '{"id":"peerb-paprika","name":"Peer B","symbol":"PEERB","total_supply":600,"max_supply":1000,"quotes":{"USD":{"price":2,"market_cap":900,"volume_24h":1}}}' > "$tmp/paprika.json"
export STUB_PEER_PAPRIKA="$tmp/paprika.json" STUB_PEER_TVL_B=250

seed "估值登记单测：CoinGecko 不可用时的备用源" "the fallback run's "

STUB_PEER_CG=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "同赛道：备用源" --paprika peerb-paprika
cr_rc "peer add falls back to CoinPaprika when /coins/markets does not answer" 0
cr_eq "the fallback prints the allocated id" "p01" "$CR_OUT"
cr_eq "the peers.tsv row keeps its four columns" "p01|peerb|peer-b|同赛道：备用源" \
    "$(awk -F'\t' '{ print $1 "|" $2 "|" $3 "|" $4 }' "$RUN_DIR/peers.tsv")"
cr_eq "the fallback books the market cap from CoinPaprika" "900|CoinPaprika" \
    "$(awk -F'\t' '$1 == "p01_market_cap" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_has "the market cap row names the CoinPaprika endpoint" "$RUN_DIR/facts.tsv" 'p01_market_cap.*/v1/tickers/peerb-paprika'
cr_eq "the fallback derives the FDV from price × total_supply" "1200|测算" \
    "$(awk -F'\t' '$1 == "p01_fdv" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_has "the derived FDV row says how it was computed" "$RUN_DIR/facts.tsv" 'p01_fdv.*inputs: price,total_supply'
cr_eq "the TVL still comes from DefiLlama" "250|DefiLlama" \
    "$(awk -F'\t' '$1 == "p01_tvl" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"

before="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"
STUB_PEER_CG=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "没有给备用源"
cr_rc "without --paprika a dead /coins/markets still exits 3" 3
cr_out "the refusal still says 源不可用" '源不可用'
STUB_PEER_MODE=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "两个源都不在" --paprika peera-paprika
cr_rc "both sources down exits 3" 3
cr_out "the refusal names CoinPaprika as well" 'CoinPaprika'
printf '%s\n' '{"id":"someone-else","name":"Someone","symbol":"X","total_supply":1,"quotes":{"USD":{"price":1,"market_cap":1}}}' > "$tmp/paprika_wrong.json"
STUB_PEER_PAPRIKA="$tmp/paprika_wrong.json" STUB_PEER_CG=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "备用源答的是别的币" --paprika peera-paprika
cr_rc "a CoinPaprika answer for another id exits 3" 3
cr_out "the refusal says the answer was not that id" '没有这个 id'
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "依据" --paprika 'bad id'
cr_rc "a --paprika with an illegal character is a usage error" 2
cr_eq "the refused fallback registrations wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"

# ---- several peers in one command: /coins/markets is asked once for every id, and nothing is written
# unless every peer of the batch checks out. The fixture values are hand-copied from markets4.json below
# (peera 500/750, peerb 900/1200) and from the stub's TVL answers (250 on both slugs); the 30-day chart
# sum is 30 points of 2 = 60.
printf '%s\n' '[{"id":"peera","symbol":"peera","name":"Peer A","current_price":1,"market_cap":500,"fully_diluted_valuation":750,"total_volume":1,"circulating_supply":5},{"id":"peerb","symbol":"peerb","name":"Peer B","current_price":2,"market_cap":900,"fully_diluted_valuation":1200,"total_volume":1,"circulating_supply":9},{"id":"peerc","symbol":"peerc","name":"Peer C","current_price":3,"market_cap":300,"fully_diluted_valuation":450,"total_volume":1,"circulating_supply":3},{"id":"peerd","symbol":"peerd","name":"Peer D","current_price":4,"market_cap":700,"fully_diluted_valuation":1000,"total_volume":1,"circulating_supply":7}]' > "$tmp/markets4.json"
export STUB_PEER_MARKETS="$tmp/markets4.json" STUB_PEER_TVL=250 STUB_PEER_TVL_B=250 STUB_PEER_TVL_C=300 STUB_PEER_TVL_D=400

seed "估值登记单测：一次登记多个同业" "the batch run's "

log="$tmp/batch_urls.log"; : > "$log"
STUB_PEER_LOG="$log" cr_run bash "$ctl" peer "$RUN_ID" add \
    --coingecko peera --llama peer-a --basis "同赛道：永续合约 DEX" \
    --coingecko peerb --llama peer-b --basis "同赛道：现货 DEX"
cr_rc "peer add with two groups exits 0" 0
cr_eq "the batch prints both allocated ids in order" "p01 p02" "$(printf '%s\n' "$CR_OUT" | paste -sd' ' -)"
cr_eq "the batch asks /coins/markets once" "1" "$(grep -c 'coins/markets' "$log")"
cr_has "the one request carries both ids" "$log" 'ids=peera,peerb'
cr_eq "peers.tsv holds both rows, four columns each" \
    "p01|peera|peer-a|同赛道：永续合约 DEX
p02|peerb|peer-b|同赛道：现货 DEX" \
    "$(awk -F'\t' '{ print $1 "|" $2 "|" $3 "|" $4 }' "$RUN_DIR/peers.tsv")"
cr_eq "the first peer's market cap comes from the batched answer" "500|CoinGecko" \
    "$(awk -F'\t' '$1 == "p01_market_cap" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "the second peer's market cap comes from the same answer" "900|CoinGecko" \
    "$(awk -F'\t' '$1 == "p02_market_cap" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_has "the market cap rows name the batched endpoint" "$RUN_DIR/facts.tsv" 'p02_market_cap.*ids=peera,peerb'
cr_eq "the second peer's FDV is booked" "1200" "$(awk -F'\t' '$1 == "p02_fdv" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "the first peer's TVL comes from its own slug" "250|DefiLlama" \
    "$(awk -F'\t' '$1 == "p01_tvl" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "the second peer's TVL comes from its own slug" "250|DefiLlama" \
    "$(awk -F'\t' '$1 == "p02_tvl" { print $2 "|" $4; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "the second peer's 30-day fees are booked" "60" \
    "$(awk -F'\t' '$1 == "p02_fees_30d" { print $2; exit }' "$RUN_DIR/facts.tsv")"

before="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-c --basis "已登记过的 id" \
    --coingecko peerb --llama peer-d --basis "已登记过的 id"
cr_rc "a batch repeating an already registered id is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-a --basis "已登记过的标识" \
    --coingecko peerd --llama peer-b --basis "已登记过的标识"
cr_rc "a batch repeating an already registered slug is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "批内重复" \
    --coingecko peerc --llama peer-d --basis "批内重复"
cr_rc "a batch repeating an id inside itself is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "批内重复" \
    --coingecko peerd --llama peer-c --basis "批内重复"
cr_rc "a batch repeating a slug inside itself is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "一个不存在的 id" \
    --coingecko nosuchcoin --llama peer-d --basis "一个不存在的 id"
cr_rc "a batch with an id the answer lacks exits 3" 3
cr_out "the refusal names the id that is missing" 'nosuchcoin'
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "一个没有 TVL 且无费用图的标识" \
    --coingecko peerd --llama nosuch-slug --basis "一个没有 TVL 且无费用图的标识"
cr_rc "a batch with a slug without TVL and charts exits 3" 3
cr_out "the refusal names the slug without TVL/charts" 'nosuch-slug'
STUB_PEER_CG=down cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "限流日" \
    --coingecko peerd --llama peer-d --basis "限流日"
cr_rc "a batch whose one request is down exits 3" 3
cr_out "the batch refusal points at the single-peer fallback" '\-\-paprika'
cr_eq "the refused batches wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/seal")"

# ---- the usage errors of the repeated form
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "依据" --paprika peerc-paprika \
    --coingecko peerd --llama peer-d --basis "依据"
cr_rc "--paprika with two groups is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "依据" --coingecko peerd --llama peer-d
cr_rc "a second group without --basis is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "依据" \
    --llama peer-d --coingecko peerd --basis "依据"
cr_rc "a batch with its options out of order is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "依据" --coingecko 'bad id' --llama peer-d --basis "依据"
cr_rc "an illegal character in a later group is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "依据" --coingecko peerd --basis "依据"
cr_rc "a group whose --llama is missing is a usage error" 2
cr_eq "the usage errors wrote nothing" "$before" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/seal")"

# a single group keeps the order-free parsing it always had
cr_run bash "$ctl" peer "$RUN_ID" add --basis "单组仍不挑顺序" --llama peer-d --coingecko peerd
cr_rc "a single group in another order still registers" 0
cr_eq "the single group gets the next id" "p03" "$CR_OUT"

# ---- transient DefiLlama outages (no response) are retried up to 2 extra times before recording n.d.
# fixture chart: 30 points of 2 -> a 30d sum of 60 (independent of code under test); 404 is not_found and
# must not be retried. Peer TVLs of peer-c / peer-d are 300 / 400 from STUB_PEER_TVL_C / _D.
seed "估值登记单测：取数瞬时失败重试" "the retry run's "
f_log="$tmp/retry_urls.log"
f_cnt="$tmp/retry_fees_cnt"
: > "$f_log"; rm -f "$f_cnt"
STUB_PEER_LOG="$f_log" STUB_PEER_FLAKY_SUBSTR="summary/fees/peer-c?dataType=dailyFees" \
STUB_PEER_FLAKY_FAILS=2 STUB_PEER_FLAKY_COUNT="$f_cnt" \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerc --llama peer-c --basis "费用序列前两次无响应"
cr_rc "peer add succeeds when dailyFees answers on the third try" 0
cr_eq "the recovered dailyFees window sum is booked (30 x 2 = 60, not n.d.)" "60" \
    "$(awk -F'\t' '$1 == "p01_fees_30d" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "dailyFees was requested 3 times (2 failures + 1 success)" "3" \
    "$(grep -c 'summary/fees/peer-c?dataType=dailyFees' "$f_log" || true)"

f_log2="$tmp/retry_tvl_urls.log"
f_cnt2="$tmp/retry_tvl_cnt"
: > "$f_log2"; rm -f "$f_cnt2"
STUB_PEER_LOG="$f_log2" STUB_PEER_FLAKY_SUBSTR="/tvl/peer-d" \
STUB_PEER_FLAKY_FAILS=2 STUB_PEER_FLAKY_COUNT="$f_cnt2" \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerd --llama peer-d --basis "TVL 前两次无响应"
cr_rc "peer add is not refused when /tvl recovers within the retries" 0
cr_eq "the recovered TVL is booked (400)" "400" \
    "$(awk -F'\t' '$1 == "p02_tvl" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "/tvl/peer-d was requested 3 times" "3" \
    "$(grep -c '/tvl/peer-d' "$f_log2" || true)"

f_log3="$tmp/retry_down_urls.log"
f_cnt3="$tmp/retry_down_cnt"
: > "$f_log3"; rm -f "$f_cnt3"
STUB_PEER_LOG="$f_log3" STUB_PEER_FLAKY_SUBSTR="summary/fees/peer-b?dataType=dailyRevenue" \
STUB_PEER_FLAKY_FAILS=10 STUB_PEER_FLAKY_COUNT="$f_cnt3" STUB_PEER_TVL_B=250 \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "收入持续无响应只重试两次"
cr_rc "a persistently down chart still lets a peer with TVL register" 0
cr_has "after 3 failed attempts the revenue row is n.d. with the no-response reason" "$RUN_DIR/facts.tsv" \
    '^p03_revenue_30d\tn\.d\..*源不可用（无响应）'
cr_eq "a persistently down chart is tried 3 times total, not forever" "3" \
    "$(grep -c 'summary/fees/peer-b?dataType=dailyRevenue' "$f_log3" || true)"

# ---- CoinPaprika fallback tickers also go through retry_down when /coins/markets is down
printf '%s\n' '{"id":"peerb-paprika","name":"Peer B","symbol":"PEERB","total_supply":600,"max_supply":1000,"quotes":{"USD":{"price":2,"market_cap":900,"volume_24h":1}}}' > "$tmp/paprika_retry.json"
seed "估值登记单测：CoinPaprika 备用源瞬时重试" "the paprika retry run's "
p_log="$tmp/paprika_retry_urls.log"
p_cnt="$tmp/paprika_retry_cnt"
: > "$p_log"; rm -f "$p_cnt"
STUB_PEER_LOG="$p_log" STUB_PEER_CG=down STUB_PEER_TVL_B=250 STUB_PEER_PAPRIKA="$tmp/paprika_retry.json" \
STUB_PEER_FLAKY_SUBSTR="api.coinpaprika.com/v1/tickers/peerb-paprika" STUB_PEER_FLAKY_FAILS=2 STUB_PEER_FLAKY_COUNT="$p_cnt" \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "备用源前两次无响应第三次恢复" --paprika peerb-paprika
cr_rc "peer add recovers when CoinPaprika answers on the 3rd try" 0
cr_eq "recovered CoinPaprika market cap is booked (900, not exit 3)" "900" \
    "$(awk -F'\t' '$1 == "p01_market_cap" { print $2; exit }' "$RUN_DIR/facts.tsv")"
cr_eq "CoinPaprika tickers URL requested 3 times (2 failures + 1 success)" "3" \
    "$(grep -c 'api.coinpaprika.com/v1/tickers/peerb-paprika' "$p_log" || true)"

p_log2="$tmp/paprika_down_urls.log"
p_cnt2="$tmp/paprika_down_cnt"
: > "$p_log2"; rm -f "$p_cnt2"
p_peers_before="$(cat "$RUN_DIR/peers.tsv")"
STUB_PEER_LOG="$p_log2" STUB_PEER_CG=down STUB_PEER_TVL_B=250 STUB_PEER_PAPRIKA="$tmp/paprika_retry.json" \
STUB_PEER_FLAKY_SUBSTR="api.coinpaprika.com/v1/tickers/peerb-paprika" STUB_PEER_FLAKY_FAILS=10 STUB_PEER_FLAKY_COUNT="$p_cnt2" \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "备用源持续无响应" --paprika peerb-paprika
cr_rc "persistently down CoinPaprika still refuses with exit 3 when CG is down" 3
cr_eq "persistently down CoinPaprika tickers tried 3 times total, not forever" "3" \
    "$(grep -c 'api.coinpaprika.com/v1/tickers/peerb-paprika' "$p_log2" || true)"
cr_eq "refused persistent CoinPaprika outage registered no peer" "$p_peers_before" "$(cat "$RUN_DIR/peers.tsv")"

f_log4="$tmp/retry_404_urls.log"
: > "$f_log4"
STUB_PEER_LOG="$f_log4" STUB_PEER_NO_CHARTS=1 \
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "404 不重试"
cr_rc "a peer whose charts are 404 still registers on its TVL" 0
cr_eq "a 404 (not_found) chart is requested once per dataType, never retried (fees, revenue, holders_revenue = 3)" "3" \
    "$(grep -c 'summary/fees/peer-a' "$f_log4" || true)"

# ---- peer exclude / include and scenario prefix de-duplication
# peer exclude writes a facts.tsv marker row peer_excluded_<pid> (value 1 excluded, 0 included) so the
# exclusion itself is inside the sealed ledger; peers.tsv stays four columns.
cr_run bash "$ctl" init "估值登记单测：peer exclude 闸门前" --asset HYPE
early_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$ctl" peer "$early_id" exclude --peer p01 --reason "测试" --reason-code yield_interest --facts market_cap
cr_rc "peer exclude before thesis done exits 3" 3

seed "估值登记单测：peer exclude 与情景前缀" "the peer-exclude run's "
export STUB_PEER_MARKETS="$tmp/markets.json" STUB_PEER_TVL=250 STUB_PEER_TVL_B=250 STUB_PEER_CHART="$tmp/chart.json"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "算力毛费"
cr_rc "exclude fixture peer 1 registers" 0
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peerb --llama peer-b --basis "推理消费"
cr_rc "exclude fixture peer 2 registers" 0

b4="$(cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01
cr_rc "peer exclude without --reason is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业费用含节点分账毛额口径不可比" --facts market_cap
cr_rc "peer exclude without --reason-code is a usage error" 2
cr_out "missing --reason-code message names the allowed codes" 'yield_interest.*gross_vs_burn.*subsidy.*double_count.*other'
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业费用含节点分账毛额口径不可比" --reason-code gross_vs_burn
cr_rc "peer exclude without --facts and without --claims is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业费用含节点分账毛额口径不可比" --reason-code bogus_code --facts market_cap
cr_rc "peer exclude with a reason-code outside the closed set is a usage error" 2
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "" --reason-code gross_vs_burn --facts market_cap
cr_rc "peer exclude with an empty reason is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer no-such-peer --reason "不存在" --reason-code yield_interest --facts market_cap
cr_rc "peer exclude for an unregistered peer is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业金库收益口径不同" --reason-code yield_interest --facts no_such_fact
cr_rc "peer exclude --facts naming an unregistered fact key is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业分配依赖补贴" --reason-code subsidy --claims c99
cr_rc "peer exclude --claims naming an unregistered claim id is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业金库收益口径不同" --reason-code yield_interest --facts "market_cap,"
cr_rc "peer exclude --facts with an empty item after comma is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "凑不够字数" --reason-code other --facts market_cap
cr_rc "peer exclude --reason-code other with reason shorter than 20 non-space chars is refused" 1
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "   只有十个字的兜底理由         " --reason-code other --facts market_cap
cr_rc "peer exclude --reason-code other counts non-space characters only" 1
cr_run bash "$ctl" peer "$RUN_ID" include --peer p01 --reason-code yield_interest --facts market_cap
cr_rc "peer include rejects --reason-code with a usage error" 2
cr_run perl -I"$CR_ROOT/scripts/ledger" "$CR_ROOT/scripts/valuation/valuation_calc.pl" "$RUN_DIR" peer exclude \
    --peer p01 --reason "直接调脚本也必须有理由码" --facts market_cap
cr_rc "valuation_calc.pl itself enforces --reason-code on peer exclude" 2
cr_eq "refused peer exclude wrote nothing" "$b4" "$(cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/seal")"

ex_reason="同业费用含节点分账毛额，主体为净回购销毁，口径不可比"
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p02 --reason "$ex_reason" --reason-code gross_vs_burn --facts market_cap --claims c01
cr_rc "peer exclude with valid reason-code and facts/claims exits 0" 0
cr_has "peer_excluded_p02 row booked with value 1" "$RUN_DIR/facts.tsv" '^peer_excluded_p02\t1\t'
cr_eq "peer_excluded_p02 note stores reason_code and refs without polluting peer_excluded_reason" "ok" \
    "$(perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_rows -e '
        my $run = $ARGV[0];
        my ($r) = grep { $_->[0] eq "peer_excluded_p02" } facts_rows($run);
        my $n = $r ? ($r->[7] // "") : "";
        print(($n =~ /^reason_code=gross_vs_burn; refs=market_cap,c01; exclude_reason=(.+)\z/s
            && $1 eq $ARGV[1]) ? "ok" : "bad:$n");
    ' "$RUN_DIR" "$ex_reason")"
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer peer-b --reason "$ex_reason" --reason-code gross_vs_burn --facts market_cap --claims c01
cr_rc "repeating peer exclude by coingecko id is idempotent and exits 0" 0
cr_eq "idempotent peer exclude leaves one marker row" "1" \
    "$(grep -c '^peer_excluded_p02	' "$RUN_DIR/facts.tsv" || true)"
cr_eq "seal still verifies after peer exclude" "ok" \
    "$(perl -I"$CR_ROOT/scripts/ledger" -MLedger -e 'print Ledger::seal_status($ARGV[0])' "$RUN_DIR")"
cr_eq "peers.tsv still has four columns" "4" \
    "$(awk -F'\t' 'NR==1 { print NF }' "$RUN_DIR/peers.tsv")"

cr_run bash "$ctl" peer "$RUN_ID" include --peer p02
cr_rc "peer include exits 0" 0
cr_has "peer include flips marker value to 0" "$RUN_DIR/facts.tsv" '^peer_excluded_p02\t0\t'
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p02 --reason "$ex_reason" --reason-code other --facts circ_supply,market_cap --claims c01
cr_rc "peer exclude with controlled other code and >=20-char specific reason exits 0" 0
cr_run bash "$ctl" peer "$RUN_ID" include --peer p02 --reason "复核后恢复入样"

cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "bear：自带中文冒号前缀的假设" --revenue 0.8 --multiple 0.8 --facts market_cap
cr_rc "scenario with repeated bear prefix exits 0" 0
cr_eq "ledger stores one bear： prefix, not bear：bear：" "bear：自带中文冒号前缀的假设" \
    "$(awk -F'\t' '$2=="scenario" && $3=="-" && $12=="-" { print $4; exit }' "$RUN_DIR/judgments.tsv")"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "bull: 自带英文冒号前缀的假设" --revenue 1.2 --multiple 1.2 --facts market_cap
cr_rc "scenario with bull: prefix exits 0" 0
cr_has "ASCII colon prefix stripped and normalized to one fullwidth prefix" "$RUN_DIR/judgments.tsv" \
    'scenario\t-\tbull：自带英文冒号前缀的假设\t'

# a batch missing two CoinGecko ids names BOTH ids in one refusal; a batch with two unconfirmed
# llama slugs names BOTH slugs — the caller does not have to retry one id at a time.
export STUB_PEER_MARKETS="$tmp/markets4.json"
b4="$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/seal")"
cr_run bash "$ctl" peer "$RUN_ID" add \
    --coingecko peerc --llama peer-c --basis "有效的 c" \
    --coingecko nosuch-alpha --llama nosuch-slug-a --basis "无效 a" \
    --coingecko nosuch-beta --llama nosuch-slug-b --basis "无效 b"
cr_rc "batch with two unknown CoinGecko ids exits 3" 3
cr_out "batch refusal names the first missing CoinGecko id" 'nosuch-alpha'
cr_out "batch refusal names the second missing CoinGecko id" 'nosuch-beta'

STUB_PEER_NO_CHARTS=1 cr_run bash "$ctl" peer "$RUN_ID" add \
    --coingecko peerc --llama bad-slug-a --basis "无 TVL 与图 a" \
    --coingecko peerd --llama bad-slug-b --basis "无 TVL 与图 b"
cr_rc "batch with two unconfirmable slugs exits 3" 3
cr_out "batch refusal names the first bad slug" 'bad-slug-a'
cr_out "batch refusal names the second bad slug" 'bad-slug-b'
cr_eq "failed batches left ledger and seal untouched" "$b4" "$(cat "$RUN_DIR/peers.tsv"; cat "$RUN_DIR/facts.tsv"; cat "$RUN_DIR/seal")"

# ---- peer basis quality gate: bare source names, pure URLs and placeholders are refused (r034/r035 lesson)
seed "同业 basis 质量闸" "basisq-"
pb0="$(cat "$RUN_DIR/peers.tsv" 2>/dev/null || true)"
for bad_basis in "DefiLlama 协议页" "DefiLlama" "协议页" "https://defillama.com/protocol/peer-a" "占位依据" "同上"; do
    cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "$bad_basis"
    cr_rc "peer add refuses generic basis [$bad_basis] with exit 1" 1
done
cr_eq "generic peer basis refusals wrote no peer rows" "$pb0" "$(cat "$RUN_DIR/peers.tsv" 2>/dev/null || true)"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "按量推理计费触发链上回购销毁，Fees 与销毁口径一致"
cr_rc "peer add accepts a mechanism-specific basis" 0

# ---- assumption basis placeholders and n.d. evidence facts are refused at registration
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1000000000 --basis "数据不可用，占位符"
cr_rc "assumption refuses 占位符/数据不可用 basis" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "先按占位比例填" --tier B
cr_rc "assumption refuses 占位 in holder_share basis too" 1
perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_upsert,reseal -e '
    facts_upsert($ARGV[0], ["nd_evid_fact", "n.d.", "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "源不可用（HTTP 429）"]);
    reseal($ARGV[0]);
' "$RUN_DIR"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 120 --basis "拿缺失事实当依据" --evidence nd_evid_fact
cr_rc "assumption refuses an n.d. fact as --evidence" 1
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 105 --basis "按流通量与解锁表推算" --evidence circ_supply
cr_rc "assumption accepts a valued --evidence fact" 0


# ---- peer add also books holders_revenue (dailyHoldersRevenue) windows; 404 on holders chart never blocks registration
hr_fcol() { awk -F'\t' -v k="$1" -v c="${2:-2}" '$1 == k { print $c; exit }' "$RUN_DIR/facts.tsv"; }

export STUB_PEER_TVL=250 STUB_PEER_CHART="$tmp/chart.json"
export STUB_PEER_NO_HR=""
seed "同业持币人收入正常入账" "HR-ok " HR-ok
export STUB_PEER_LOG="$tmp/hr_peer_log.txt"
: > "$STUB_PEER_LOG"
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "按量推理计费，费用与持币人回购口径相近"
cr_rc "peer add with holders_revenue chart exits 0" 0
cr_eq "p01_holders_revenue_30d sums the dailyHoldersRevenue chart (30×2 = 60)" "60" "$(hr_fcol p01_holders_revenue_30d)"
cr_eq "p01_holders_revenue_30d source is DefiLlama" "DefiLlama" "$(hr_fcol p01_holders_revenue_30d 4)"
cr_eq "p01_holders_revenue_30d endpoint names dailyHoldersRevenue" "/summary/fees/peer-a?dataType=dailyHoldersRevenue" "$(hr_fcol p01_holders_revenue_30d 5)"
cr_eq "peer add requested dailyHoldersRevenue chart once for the one peer" "1" "$(grep -c 'dataType=dailyHoldersRevenue' "$STUB_PEER_LOG")"

export STUB_PEER_NO_HR=1
seed "同业持币人收入图 404 容错" "HR-404 " HR-404
cr_run bash "$ctl" peer "$RUN_ID" add --coingecko peera --llama peer-a --basis "按量推理计费，费用与持币人回购口径相近"
cr_rc "peer add still exits 0 when dailyHoldersRevenue chart returns 404" 0
cr_eq "p01_fees_30d is still booked when holders chart 404s" "60" "$(hr_fcol p01_fees_30d)"
cr_eq "p01_holders_revenue_30d is n.d. when holders chart 404s" "n.d." "$(hr_fcol p01_holders_revenue_30d)"
cr_has "p01_holders_revenue_30d n.d. reason records not-found" "$RUN_DIR/facts.tsv" \
    '^p01_holders_revenue_30d\tn\.d\..*检索范围内未发现'
unset STUB_PEER_NO_HR STUB_PEER_LOG

# ---- holder_share --tier registration rules: --tier required only for holder_share, A/B/C/D closed set,
# value inside/outside band NEVER changes the exit code of assumption add (soft band), tier stored in facts.tsv
# key holder_share_tier while judgments.tsv row keeps the verbatim basis.
seed "holder_share --tier 登记规则" "tier-reg-"
treg_dir="$RUN_DIR"
treg_j0="$(cat "$RUN_DIR/judgments.tsv")"
treg_f0="$(cat "$RUN_DIR/facts.tsv")"
treg_s0="$(cat "$RUN_DIR/seal")"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半收入"
cr_rc "holder_share without --tier is a usage error" 2
cr_out "missing --tier message lists tiers A B C D" 'A.*B.*C.*D'
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半收入" --tier ""
cr_rc "holder_share with empty --tier is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半收入" --tier E
cr_rc "holder_share with --tier E is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半收入" --tier b
cr_rc "holder_share with lowercase --tier b is a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 120 --basis "按解锁表推算" --tier B
cr_rc "supply_12m rejects --tier with a usage error" 2
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "一成折现率" --tier A
cr_rc "discount_rate rejects --tier with a usage error" 2
cr_run perl -I"$CR_ROOT/scripts/ledger" "$CR_ROOT/scripts/valuation/valuation_calc.pl" "$RUN_DIR" assumption add \
    --key holder_share --value 50 --basis "直接调脚本也必须有档位"
cr_rc "valuation_calc.pl itself enforces --tier on holder_share assumption" 2
cr_eq "rejected --tier registrations left judgments.tsv untouched" "$treg_j0" "$(cat "$RUN_DIR/judgments.tsv")"
cr_eq "rejected --tier registrations left facts.tsv untouched" "$treg_f0" "$(cat "$RUN_DIR/facts.tsv")"
cr_eq "rejected --tier registrations left seal untouched" "$treg_s0" "$(cat "$RUN_DIR/seal")"

cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --tier B \
    --basis "官方公布固定比例购毁但治理可调整，分母为已入账链上收入" --evidence fees_30d
cr_rc "holder_share 50 with in-band --tier B exits 0" 0
cr_eq "in-band registration books holder_share_tier=B in facts.tsv" "B" \
    "$(awk -F'\t' '$1 == "holder_share_tier" { print $2 }' "$treg_dir/facts.tsv")"
cr_eq "holder_share basis text in judgments.tsv stays verbatim without tier suffix" "0" \
    "$(awk -F'\t' '$2 == "assumption" && $5 == "holder_share" && $12 !~ /^已被 / { print $4 }' "$treg_dir/judgments.tsv" | grep -c 'tier=' || true)"

cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 20 --tier B \
    --basis "团队自由裁量回购且无固定比例承诺，但暂按 B 档登记测试软约束"
cr_rc "holder_share 20 outside tier B 40-75 band is NOT refused (soft band, exit 0)" 0
cr_eq "out-of-band soft registration still updates holder_share_tier=B" "B" \
    "$(awk -F'\t' '$1 == "holder_share_tier" { print $2 }' "$treg_dir/facts.tsv")"
cr_eq "out-of-band soft registration stores value 20 as current assumption" "20" \
    "$(awk -F'\t' '$2 == "assumption" && $5 == "holder_share" && $12 !~ /^已被 / { print $6 }' "$treg_dir/judgments.tsv")"

cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 75 --tier A --basis "硬编码自动回购下限测试"
cr_rc "holder_share 75 is inside tier A inclusive lower bound (75-100)" 0
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 0 --tier D --basis "无价值捕获路径，D 档固定为 0"
cr_rc "holder_share 0 with --tier D exits 0" 0
cr_eq "holder_share_tier follows the latest registration to D" "D" \
    "$(awk -F'\t' '$1 == "holder_share_tier" { print $2 }' "$treg_dir/facts.tsv")"
cr_eq "seal still verifies after tier assumption updates" "ok" \
    "$(perl -I"$CR_ROOT/scripts/ledger" -MLedger -e 'print Ledger::seal_status($ARGV[0])' "$treg_dir")"
