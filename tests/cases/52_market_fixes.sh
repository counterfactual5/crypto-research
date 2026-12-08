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
