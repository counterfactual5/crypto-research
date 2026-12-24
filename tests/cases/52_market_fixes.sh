# 52_market_fixes.sh — the three items deferred from the R1 review: the closes/btc_closes endpoint column
# carries the literal requested path for both series and both providers, a daily series with a repeated
# date is a gate failure instead of a silent overwrite, and ledger.md states the three-digit run id cap.
# Reuses the probe's kit (fixture generator, stub) read-only via CR_R1_LIB=1.
probe="$CR_ROOT/tests/acceptance/r1_pipeline.sh"
# shellcheck source=../../acceptance/r1_pipeline.sh
CR_R1_LIB=1 . "$probe"
build_kit
for v in ok short; do perl "$WORK/gen.pl" "$WORK/fx/$v" "$v"; done

col() { # <run dir> <key> <column>: the first facts row with that key, that column
    awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/facts.tsv"
}

walk_market() { # <home dir> <variant>: init -> scope -> market; sets RUN_ID and RUN_DIR
    use_home "$1" "$2"
    cr_run bash "$CTL" init "端点与重复日期检查" --asset HYPE
    cr_rc "init 退出 0（$2）" 0
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
    cr_run bash "$CTL" scope "$RUN_ID"
    cr_rc "scope 退出 0（$2）" 0
    cr_run bash "$CTL" market "$RUN_ID"
    RUN_DIR="$1/$RUN_ID"
}

# ---- the endpoint column is the literal requested path of the series that won
walk_market "$(cr_tmp)/home-ok" ok
cr_rc "market 退出 0（ok）" 0
cr_eq "closes picks CoinGecko" "CoinGecko" "$(col "$RUN_DIR" closes 4)"
cr_eq "closes endpoint is the literal requested path" "/api/v3/coins/hyperliquid/market_chart" "$(col "$RUN_DIR" closes 5)"
cr_eq "btc_closes picks Binance" "Binance" "$(col "$RUN_DIR" btc_closes 4)"
cr_eq "btc_closes endpoint is the literal requested path" "/api/v3/klines" "$(col "$RUN_DIR" btc_closes 5)"

walk_market "$(cr_tmp)/home-short" short
cr_rc "market 退出 0（short）" 0
cr_eq "btc_closes can pick CoinGecko too" "CoinGecko" "$(col "$RUN_DIR" btc_closes 4)"
cr_eq "the CoinGecko endpoint names the benchmark id" "/api/v3/coins/bitcoin/market_chart" "$(col "$RUN_DIR" btc_closes 5)"
cr_eq "the asset endpoint names the asset id" "/api/v3/coins/hyperliquid/market_chart" "$(col "$RUN_DIR" closes 5)"

# ---- a repeated date in a daily series is a gate failure, not a silent overwrite
# (Binance klines are down so the CoinGecko chart is the series that wins for closes)
home_dup="$(cr_tmp)/home-dup"
use_home "$home_dup" ok "klines"
perl -MTime::Local -MJSON::PP -e '
    my ($f) = @ARGV;
    my $d0 = Time::Local::timegm(0, 0, 0, 6, 11, 2026) * 1000; # 2026-12-06T00:00:00Z, twice on purpose
    my $d1 = $d0 + 86_400_000;
    my $now = Time::Local::timegm(0, 30, 9, 8, 11, 2026) * 1000;
    open my $h, ">", $f or die "cannot write $f: $!\n";
    print {$h} JSON::PP->new->canonical->encode({ prices => [[$d0, 50], [$d0, 51], [$d1, 52], [$now, 55]] }), "\n";
    close $h;
' "$STUB_FX/chart_hyperliquid.json"
cr_run bash "$CTL" init "重复日期" --asset HYPE
cr_rc "init 退出 0（重复日期）" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "scope 退出 0（重复日期）" 0
cr_run bash "$CTL" market "$RUN_ID"
cr_rc "market with a repeated date exits 3" 3
cr_out "the GATE line names the repeated date" 'GATE: .*重复日期.*2026-12-06'
cr_nofile "nothing was booked on the gate failure" "$home_dup/$RUN_ID/facts.tsv"
cr_eq "the market state is still todo" "todo" "$(awk -F'\t' '$1 == "market" { print $2 }' "$home_dup/$RUN_ID/state.tsv")"
cr_run bash "$CTL" next "$RUN_ID"
cr_out "next still offers the market stage" '^NEXT: bash scripts/crypto_research_ctl.sh market '

# ---- ledger.md states the three-digit run id cap
cr_has "ledger.md states what happens after 999 runs" "$CR_ROOT/references/ledger.md" '999'

# ---- market fetch resilience (r035 lesson: CoinGecko 429 left circ_supply n.d., which then let a
# placeholder supply_12m sail past check_supply_vs_circ). (1) transient down on coins/{id} is retried;
# (2) persistent down on coins/{id} falls back to CoinPaprika matched by symbol AND cross-checked price;
# (3) CoinPaprika is never queried when CoinGecko answers, and a failed fallback leaves n.d. rows untouched.
cp_home="$(cr_tmp)/home-cp"
use_home "$cp_home" ok "coin"
cp_fx="$(cr_tmp)/cp.json"
perl -MJSON::PP -e '
    my ($sfile, $out) = @ARGV;
    open my $h, "<", $sfile or die; local $/; my $s = JSON::PP->new->decode(<$h>); close $h;
    my $p = $s->{hyperliquid}{usd} or die "no hyperliquid usd in simple fixture";
    my $list = [
        { id => "hype-hyperliquid-wrapped", name => "Wrapped HYPE", symbol => "HYPE", circulating_supply => 7, total_supply => 8,
          quotes => { USD => { price => $p, market_cap => 99999999999 } } },
        { id => "decoy-hype", name => "Hyperliquid", symbol => "HYPE", circulating_supply => 111, total_supply => 222,
          quotes => { USD => { price => $p * 5, market_cap => 999999 } } },
        { id => "hype-hyperliquid", name => "Hyperliquid", symbol => "HYPE", circulating_supply => 333333333, total_supply => 555555555,
          max_supply => 1000000000,
          quotes => { USD => { price => $p * 1.02, market_cap => 12345678900 } } },
    ];
    open my $o, ">", $out or die; print {$o} JSON::PP->new->canonical->encode($list); close $o;
' "$STUB_FX/simple_price.json" "$cp_fx"

cp_wrap="$cp_home/wrap.sh"
cat > "$cp_wrap" <<'EOF'
#!/usr/bin/env bash
set -u
url="$1"; out="$2"
printf '%s\n' "$url" >> "$CP_URL_LOG"
if [[ "$url" == *api.coinpaprika.com/v1/tickers* ]]; then
    if [[ "${CP_MODE:-ok}" == fail ]]; then echo "paprika down" >&2; exit 1; fi
    printf '%s\n' 200; cat "$CP_JSON" > "$out"; exit 0
fi
if [[ "${COIN_FLAKY:-0}" == 1 && "$url" == *api.coingecko.com/api/v3/coins/hyperliquid\?* ]]; then
    n="$(cat "$CP_COUNT" 2>/dev/null || echo 0)"; n=$((n + 1)); echo "$n" > "$CP_COUNT"
    if [ "$n" -le 2 ]; then echo "coingecko transient 429" >&2; exit 1; fi
fi
exec bash "$REAL_STUB" "$url" "$out"
EOF
export CP_URL_LOG="$cp_home/urls.log" CP_JSON="$cp_fx" CP_COUNT="$cp_home/flaky.count" REAL_STUB="$WORK/stub.sh"
export CRYPTO_RESEARCH_FETCH="bash $cp_wrap"

# (A) transient 2x down on coins/{id} recovers via retry_down and still comes from CoinGecko
: > "$CP_URL_LOG"; echo 0 > "$CP_COUNT"
export COIN_FLAKY=1 CP_MODE=ok STUB_FAIL=""
cr_run bash "$CTL" init "行情重试恢复" --asset HYPE
cr_rc "retry init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "retry scope exits 0" 0
cr_run bash "$CTL" market "$RUN_ID"
cr_rc "market succeeds after 2 transient CoinGecko failures" 0
RUN_DIR="$cp_home/$RUN_ID"
export CRYPTO_RESEARCH_HOME="$cp_home"
want_circ="$(perl -MJSON::PP -e 'open my $h,"<",$ARGV[0] or die; local $/; my $j=JSON::PP->new->decode(<$h>); print $j->{market_data}{circulating_supply}' "$STUB_FX/coin_hyperliquid.json")"
cr_eq "circ_supply value recovered from CoinGecko after 2 transient failures" "$want_circ" "$(col "$RUN_DIR" circ_supply 2)"
cr_eq "flaky CoinGecko endpoint was actually attempted 3 times" "3" "$(cat "$CP_COUNT")"
cr_eq "CoinPaprika not called while CoinGecko eventually answers" "0" "$(grep -c 'coinpaprika' "$CP_URL_LOG" || true)"

# (B) persistent CoinGecko coins/{id} outage -> CoinPaprika fills only still-n.d. circ_supply/total_supply
export COIN_FLAKY=0 CP_MODE=ok STUB_FAIL="coin"
: > "$CP_URL_LOG"
cr_run bash "$CTL" init "行情备用源兜底" --asset HYPE
cr_rc "fallback init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "fallback scope exits 0" 0
cr_run bash "$CTL" market "$RUN_ID"
cr_rc "market exits 0 on CoinGecko coin outage with fallback" 0
RUN_DIR="$cp_home/$RUN_ID"
cr_eq "circ_supply filled from CoinPaprika" "333333333" "$(col "$RUN_DIR" circ_supply 2)"
cr_eq "circ_supply source is CoinPaprika" "CoinPaprika" "$(col "$RUN_DIR" circ_supply 4)"
cr_eq "total_supply filled from CoinPaprika" "555555555" "$(col "$RUN_DIR" total_supply 2)"
cr_eq "market_cap already had CoinGecko simple/price so is not overwritten" "CoinGecko" "$(col "$RUN_DIR" market_cap 4)"
cr_eq "max_supply stays n.d. (uncapped is not inferred from fallback)" "n.d." "$(col "$RUN_DIR" max_supply 2)"
cr_eq "cross-checked decoy HYPE with 5x price never fills anything" "333333333" "$(col "$RUN_DIR" circ_supply 2)"

# (C) fallback down too -> original n.d. provenance (CoinGecko only) is preserved
export CP_MODE=fail STUB_FAIL="coin simple"
cr_run bash "$CTL" init "备用源也挂时不改 n.d. 出处" --asset HYPE
cr_rc "outage init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "outage scope exits 0" 0
cr_run bash "$CTL" market "$RUN_ID"
cr_rc "market exits 0 even when both sources are down (llama/simple prices vary)" 0
RUN_DIR="$cp_home/$RUN_ID"
cr_eq "circ_supply still n.d. when fallback down" "n.d." "$(col "$RUN_DIR" circ_supply 2)"
cr_eq "circ_supply provenance stays CoinGecko only" "CoinGecko" "$(col "$RUN_DIR" circ_supply 4)"
cr_eq "market_cap provenance stays original CoinGecko pair" "CoinGecko,CoinGecko" "$(col "$RUN_DIR" market_cap 4)"

# (D) CoinGecko answers normally -> zero CoinPaprika requests
export CP_MODE=ok STUB_FAIL=""
: > "$CP_URL_LOG"
cr_run bash "$CTL" init "正常行情不碰备用源" --asset HYPE
cr_rc "normal init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "normal scope exits 0" 0
cr_run bash "$CTL" market "$RUN_ID"
cr_rc "normal market exits 0" 0
cr_eq "zero CoinPaprika requests when CoinGecko is healthy" "0" "$(grep -c 'coinpaprika' "$CP_URL_LOG" || true)"
export COIN_FLAKY=0
