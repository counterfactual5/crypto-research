# 30_market_format.sh — ledger formatting the acceptance probe leaves to the unit suite: exact units, exact
# n.d. reasons (现有/需要), the inputs: and 单源 notes, the DISAGREE magnitude, and the series file layout.
# Reuses the probe's kit (fixture generator, stub, oracle) read-only via CR_R1_LIB=1.
probe="$CR_ROOT/tests/acceptance/r1_pipeline.sh"
# shellcheck source=../../acceptance/r1_pipeline.sh
CR_R1_LIB=1 . "$probe"
build_kit
for v in ok nosupply disagree ambiguous short; do perl "$WORK/gen.pl" "$WORK/fx/$v" "$v"; done

col() { # <run dir> <key> <column>: the first facts row with that key, that column
    awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/facts.tsv"
}

walk_market() { # <home dir> <variant> [fail list]: init -> scope -> market; sets RUN_ID and RUN_DIR
    use_home "$1" "$2" "${3:-}"
    cr_run bash "$CTL" init "格式检查" --asset HYPE
    cr_rc "init 退出 0（$2${3:+，$3}）" 0
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
    cr_run bash "$CTL" scope "$RUN_ID"
    cr_rc "scope 退出 0（$2${3:+，$3}）" 0
    cr_run bash "$CTL" market "$RUN_ID"
    cr_rc "market 退出 0（$2${3:+，$3}）" 0
    RUN_DIR="$1/$RUN_ID"
}

# ---- the ok fixture: units, note shapes, series layout
walk_market "$(cr_tmp)/home" ok
cr_eq "change_24h holds the percent number" "-1.21" "$(col "$RUN_DIR" change_24h 2)"
cr_eq "change_24h unit is %" "%" "$(col "$RUN_DIR" change_24h 3)"
cr_eq "ret_1d unit is % (the ledger stores fractions times 100)" "%" "$(col "$RUN_DIR" ret_1d 3)"
cr_eq "closes counts the chosen series' bars" "201" "$(col "$RUN_DIR" closes 2)"
cr_eq "closes unit is 点" "点" "$(col "$RUN_DIR" closes 3)"
cr_eq "closes names the provider with more bars" "CoinGecko" "$(col "$RUN_DIR" closes 4)"
cr_eq "btc_closes unit is 点" "点" "$(col "$RUN_DIR" btc_closes 3)"
cr_eq "price note lists the used keys" "inputs: price_binance,price_coingecko,price_llama" "$(col "$RUN_DIR" price 8)"
cr_eq "market_cap is a USD row" "USD" "$(col "$RUN_DIR" market_cap 3)"
cr_eq "pos_90d has no unit" "-" "$(col "$RUN_DIR" pos_90d 3)"
cr_eq "beta_90d has no unit" "-" "$(col "$RUN_DIR" beta_90d 3)"
cr_eq "ath_date keeps the date and a 日期 unit" "日期" "$(col "$RUN_DIR" ath_date 3)"
cr_eq "derived rows write endpoint -" "-" "$(col "$RUN_DIR" ret_1d 5)"
bad="$(awk -F'\t' 'NF != 8 { print NR }' "$RUN_DIR/facts.tsv" | paste -sd, -)"
cr_eq "every facts row has eight tab-separated columns" "" "$bad"
cr_eq "series/closes.tsv has one row per bar, no header" "201" "$(awk -F'\t' '$1 ~ /^[0-9][0-9][0-9][0-9]-/ { c++ } END { print c + 0 }' "$RUN_DIR/series/closes.tsv")"
cr_eq "series rows are date<TAB>close only" "" "$(awk -F'\t' 'NF != 2 || $2 !~ /^[0-9.]+$/ { print NR }' "$RUN_DIR/series/closes.tsv" | paste -sd, -)"

# ---- the short fixture: exact 现有/需要 numbers, counted in close bars
walk_market "$(cr_tmp)/home-short" short
cr_eq "ret_90d names the existing and the needed bars" "历史不足（现有 41 根，需要 91 根）" "$(col "$RUN_DIR" ret_90d 8)"
cr_eq "pos_90d needs 90 bars" "历史不足（现有 41 根，需要 90 根）" "$(col "$RUN_DIR" pos_90d 8)"
cr_eq "beta_90d needs 61 bars for 60 pairs" "历史不足（现有 41 根，需要 61 根）" "$(col "$RUN_DIR" beta_90d 8)"
cr_eq "high_200d needs 200 bars" "历史不足（现有 41 根，需要 200 根）" "$(col "$RUN_DIR" high_200d 8)"
cr_eq "vol_30d fits 41 bars and holds a value" "%" "$(col "$RUN_DIR" vol_30d 3)"
cr_eq "vol_30d is a derived row" "测算" "$(col "$RUN_DIR" vol_30d 4)"

# ---- the disagree fixture: the DISAGREE note carries the magnitude
walk_market "$(cr_tmp)/home-dis" disagree
cr_eq "price_llama carries DISAGREE with one decimal" "DISAGREE 7.0%" "$(col "$RUN_DIR" price_llama 8)"
cr_eq "the sources within 5% carry no DISAGREE" "" "$(col "$RUN_DIR" price_binance 8)$(col "$RUN_DIR" price_coingecko 8)"
cr_eq "price still takes the median" "55" "$(col "$RUN_DIR" price 2)"

# ---- Binance and simple/price down: exactly one price source, the 单源 note, the exact down reasons
walk_market "$(cr_tmp)/home-one" ok "ticker simple"
cr_eq "price is the single remaining source" "55.05" "$(col "$RUN_DIR" price 2)"
cr_eq "the single-source note says 单源" "inputs: price_llama 单源" "$(col "$RUN_DIR" price 8)"
cr_eq "price_binance is n.d. with its unit" "n.d." "$(col "$RUN_DIR" price_binance 2)"
cr_eq "price_binance names the tried provider" "Binance" "$(col "$RUN_DIR" price_binance 4)"
cr_eq "price_binance names the tried endpoint" "/api/v3/ticker/24hr" "$(col "$RUN_DIR" price_binance 5)"
cr_eq "a dead endpoint reasons 源不可用（无响应）" "源不可用（无响应）" "$(col "$RUN_DIR" price_binance 8)"
cr_eq "price_coingecko names the tried provider" "CoinGecko" "$(col "$RUN_DIR" price_coingecko 4)"
cr_eq "price_coingecko names the tried endpoint" "/api/v3/simple/price" "$(col "$RUN_DIR" price_coingecko 5)"
cr_out "market names every 源不可用 item" '^n\.d\. price_binance: 源不可用'

# ---- the nosupply fixture: a 2xx without the field reasons 检索范围内未发现
walk_market "$(cr_tmp)/home-nos" nosupply
cr_eq "max_supply is n.d." "n.d." "$(col "$RUN_DIR" max_supply 2)"
cr_eq "max_supply names the tried provider" "CoinGecko" "$(col "$RUN_DIR" max_supply 4)"
cr_eq "max_supply names the tried endpoint" "/api/v3/coins/{id}" "$(col "$RUN_DIR" max_supply 5)"
cr_eq "max_supply reasons 检索范围内未发现（响应无 max_supply）" "检索范围内未发现（响应无 max_supply）" "$(col "$RUN_DIR" max_supply 8)"
