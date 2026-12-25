# 71_valuation_calc_unit.sh — the valuation script part on ledgers seeded with small numbers chosen for
# hand arithmetic: the eight multiples per peer and for the subject, the peer medians with the MAD outlier
# rule (a planted outlier flagged and kept in the table, MAD = 0 and fewer than three peers not
# flagged), the even-count median, method 1 (three medians, median of the implied caps), the one-period
# DCF of method 2, the target price (lower of the two, then "only one method"), the divergence rounded
# to four decimals, the scenario prices from the registered ratios, the upside and every rating band
# edge 15 / 5 / -5 / -6 with the supersede chains of the assumption and the rating rows. Expected
# values are computed by the formulas of docs/design/pipeline.md §7 written out in the assertions.
# Offline: the ledger is seeded through Ledger.pm; the entry runs with a fetch command that never runs.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # the calc fetches nothing
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # verify records 源不可用 without research

fcol() { awk -F'\t' -v k="$1" -v c="${2:-2}" '$1 == k { print $c; exit }' "$RUN_DIR/facts.tsv"; }
jcol() { awk -F'\t' -v k="$1" -v c="$2" '$1 == k { print $c; exit }' "$RUN_DIR/judgments.tsv"; }
cur_rating() { awk -F'\t' '$2 == "rating" && $12 == "-" { print; exit }' "$RUN_DIR/judgments.tsv"; }
g() { awk "BEGIN { printf \"%.12g\", $1 }"; }  # the value format the ledger holds; awk evaluates the expression

finish_thesis() { # claim, verify (源不可用), thesis t01 with s01, the gate
    cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
    cr_run bash "$ctl" verify "$RUN_ID"
    cr_run bash "$ctl" thesis "$RUN_ID" add --text "论点一" --claims c01
    cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
    cr_run bash "$ctl" thesis "$RUN_ID" --done
    cr_rc "the thesis gate passes ($q)" 0
}
seed_thesis_done() { # <question> <seed perl file>: init, the seed, then finish_thesis
    local q="$1" seedf="$2"
    cr_run bash "$ctl" init "$q" --asset HYPE
    cr_rc "init exits 0 ($q)" 0
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"
    # the seed file is do'd: it sees $run as the package global (do shares globals, not lexicals)
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert peers_append state_set reseal);
        our $run = $ARGV[0];
        my $seedf = $ARGV[1];
        do $seedf or die "seed: $@\n";
    ' "$RUN_DIR" "$seedf"
    finish_thesis
}

# the peer rows of run A: mults fees 10 / 11 / 100, revenue 5 / 5.5 / 100, tvl 10 / 11 / 10, holders_revenue 10 / 11 / 20
cat > "$tmp/seedA.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6, 12, 6],
    ['peerb', 'peer-b', 1606, 2409, 146, 12, 24, 12],
    ['peerc', 'peer-c', 7300, 10950, 730, 6, 6, 30],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f, $r, $hr) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
    # 90d = 3 × 30d so the annualized peer multiples match across short windows
    push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "/api/v3/coins/markets", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fdv", $fd, "USD", "CoinGecko", "/api/v3/coins/markets", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_tvl", $tvl, "USD", "DefiLlama", "/tvl/$slug", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fees_30d", $f, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fees_90d", $f * 3, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_revenue_30d", $r, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_revenue_90d", $r * 3, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_holders_revenue_30d", $hr, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_holders_revenue_90d", $hr * 3, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    # circ_supply stays near supply_12m=3 (run A); run D overwrites it before the band-edge supplies
    ["circ_supply", 3, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_90d", 18, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_90d", 36, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["holders_revenue_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["holders_revenue_90d", 18, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

# run A: all four assumptions, three scenarios, one calc — the full arithmetic
seed_thesis_done "估值算术单测 A" "$tmp/seedA.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量" --evidence circ_supply
cr_eq "a01" "a01" "$CR_OUT"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value -58.9041095890411 --basis "近一年趋势"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "折现率"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0" 0
cr_eq "state records valuation_calc ok" "ok" "$(awk -F'\t' '$1 == "valuation_calc" { print $2 }' "$RUN_DIR/state.tsv")"

# the multiples: ann = 30 天之和 × 365 / 30 → fees 6 → 73, 12 → 146; revenue 12 → 146, 24 → 292, 6 → 73
cr_eq "mult_fees = market_cap / (fees_30d × 365/30)" "$(g 1000/73)" "$(fcol mult_fees)"
cr_eq "mult_revenue = market_cap / (revenue_30d × 365/30)" "$(g 1000/146)" "$(fcol mult_revenue)"
cr_eq "mult_tvl = market_cap / tvl" "$(g 4)" "$(fcol mult_tvl)"
cr_eq "mult_fees_fdv uses the fdv as the numerator" "$(g 1500/73)" "$(fcol mult_fees_fdv)"
cr_eq "peer p01_mult_fees = 730 / 73" "$(g 10)" "$(fcol p01_mult_fees)"
cr_eq "peer p02_mult_revenue = 1606 / 292" "$(g 1606/292)" "$(fcol p02_mult_revenue)"
cr_eq "peer p03_mult_tvl = 7300 / 730" "$(g 10)" "$(fcol p03_mult_tvl)"
cr_has "the fees multiple's note names the annualization" "$RUN_DIR/facts.tsv" '^mult_fees\t.*365 / 30'
cr_has "the tvl multiple's note says it is not annualized" "$RUN_DIR/facts.tsv" '^mult_tvl\t.*TVL（不年化）'

# the medians and the MAD rule: fees (10, 11, 100) median 11 MAD 1 → p03 flagged and kept;
# tvl (10, 11, 10) MAD 0 → not flagged
cr_eq "peer_median_mult_fees is the median of 10/11/100" "$(g 11)" "$(fcol peer_median_mult_fees)"
cr_eq "peer_median_mult_revenue is the median of 5/5.5/100" "$(g 5.5)" "$(fcol peer_median_mult_revenue)"
cr_eq "peer_median_mult_tvl is the median of 10/11/10" "$(g 10)" "$(fcol peer_median_mult_tvl)"
# 30d main window still books both short/medium comparisons; matching annualized rates → same medians
cr_eq "compare_30d revenue median mirrors the 30d main window" "$(g 5.5)" "$(fcol compare_30d_peer_median_mult_revenue)"
cr_eq "compare_90d revenue median matches when 90d = 3×30d" "$(g 5.5)" "$(fcol compare_90d_peer_median_mult_revenue)"
cr_eq "compare_90d tp_method1 matches the 30d method when rates match" "$(g 803/3)" "$(fcol compare_90d_tp_method1)"
cr_eq "compare_90d tp_method2 matches the 30d method when rates match" "$(g 100)" "$(fcol compare_90d_tp_method2)"
# seedA has no *_1y rows: fee/revenue compare_365d medians are n.d., but the key must exist (not absent → BRIEF「账本无键」);
# peer_flow_n < 2 → compare tp is n.d.（单同业情景）, not a TVL-only solid structure print
cr_eq "short primary without 365d peers books 被迫短窗" "被迫短窗" "$(fcol valuation_window_note)"
cr_eq "compare_365d revenue median is booked even without 1y history" "n.d." "$(fcol compare_365d_peer_median_mult_revenue)"
cr_eq "compare_365d fees median discloses missing 1y peers" "n.d." "$(fcol compare_365d_peer_median_mult_fees)"
cr_has "compare_365d_tp_method1 is booked on a short primary window" "$RUN_DIR/facts.tsv" '^compare_365d_tp_method1\t'
cr_eq "compare_365d_tp_method1 is n.d. under fee/revenue peer shortage" "n.d." "$(fcol compare_365d_tp_method1)"
cr_has "compare_365d_tp_method1 names 单同业情景" "$RUN_DIR/facts.tsv" 'compare_365d_tp_method1\tn\.d\.\t.*单同业情景'
cr_has "the fees median names three peers" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*同业 3 个（p01,p02,p03）'
cr_has "the fees median flags the outlier p03" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*离群: p03'
cr_has "the tvl median has MAD 0 so no outlier" "$RUN_DIR/facts.tsv" 'peer_median_mult_tvl.*离群: 无'
cr_has "the fdv fees median flags p03 too" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees_fdv.*离群: p03'
cr_eq "the outlier stays in the table (p03_mult_fees kept)" "$(g 100)" "$(fcol p03_mult_fees)"

# holders_revenue leg: peer annualized hr = 73, 146, 365 -> mults 730/73=10, 1606/146=11, 7300/365=20 -> median 11
cr_eq "peer_median_mult_holders_revenue = median(10, 11, 20) = 11" "11" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "mult_holders_revenue = 1000 / (6×365/30) = 1000/73" "$(g 1000/73)" "$(fcol mult_holders_revenue)"
cr_eq "compare_90d holders_revenue peer median is also 11" "11" "$(fcol compare_90d_peer_median_mult_holders_revenue)"
cr_has "compare_90d holders_revenue median note cites 90d holders_revenue upstream keys" "$RUN_DIR/facts.tsv" \
    '^compare_90d_peer_median_mult_holders_revenue\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\tinputs: p01_market_cap,p01_holders_revenue_90d'

# method 1: median(11×73, 5.5×146, 10×250) = median(803, 803, 2500) = 803, / supply 3
cr_eq "tp_method1 = 803 / 3" "$(g 803/3)" "$(fcol tp_method1)"
cr_eq "tp_method1_fdv = median(16.5×73, 8.25×146, 15×250) / 3" "$(g 1204.5/3)" "$(fcol tp_method1_fdv)"
cr_has "tp_method1's note starts with inputs:" "$RUN_DIR/facts.tsv" '^tp_method1\t267.*inputs:'
# method 2 (plan A): rev12 = 146 × (1 + G/100) = 60; hrev12 = 60×0.5 = 30; holder median is 11 (not revenue median 5.5):
# (hrev12 + hrev12×11) / 1.2 / 3 = 30×12 / 3.6 = 100. Using the revenue median would wrongly give 30×6.5/3.6 = 54.1667.
cr_eq "tp_method2 = (30 + 30×11)/1.2/3 = 100 (uses holders_revenue median, not revenue median)" "100" "$(fcol tp_method2)"
# the target price takes the lower method, the divergence is rounded to four decimals
cr_eq "tp_target is the lower of 267.66… and 100" "$(g 100)" "$(fcol tp_target)"
cr_has "the note says it follows the lower one" "$RUN_DIR/facts.tsv" '^tp_target\t100.*取两法中较低者'
cr_eq "tp_divergence = (803/3 − 100) / 100 × 100, rounded to four decimals" "167.6667" "$(fcol tp_divergence)"
# the scenarios: tp_target × revenue ratio × multiple ratio
cr_eq "tp_bear = 100 × 0.8 × 0.8" "$(g 64)" "$(fcol tp_bear)"
cr_eq "tp_base = 100 × 1 × 1" "$(g 100)" "$(fcol tp_base)"
cr_eq "tp_bull = 100 × 1.25 × 1.2" "$(g 150)" "$(fcol tp_bull)"
cr_eq "upside_base = (100 − 10) / 10 × 100" "$(g 900)" "$(fcol upside_base)"
cr_eq "the rating row leaves the 论点 cell empty, as every row's column order fixes it" "-" "$(printf '%s\n' "$(cur_rating)" | cut -f3)"
cr_eq "the rating is 买入 above 15" "买入" "$(printf '%s\n' "$(cur_rating)" | cut -f4 | sed 's/（.*//')"
cr_has "the rating row cites tp_base and price" "$RUN_DIR/judgments.tsv" '^v01\trating.*tp_base;price'

# a ruling decides the target price even when it picks the higher method; the next calc follows it and
# names the ruling, and a later ruling supersedes the earlier one
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 1 --reason "第二法把终点价值压在收入倍数上，偏乐观"
cr_eq "r01" "r01" "$CR_OUT"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_eq "with a ruling for method 1 the target is method 1's price, the higher one" "$(g 803/3)" "$(fcol tp_target)"
cr_has "the note names the ruling it follows" "$RUN_DIR/facts.tsv" '^tp_target\t.*；跟: r01（裁定）'
cr_eq "the base scenario follows the target" "$(g 803/3)" "$(fcol tp_base)"
cr_eq "upside_base = (803/3 − 10) / 10 × 100, rounded to four decimals" "2576.6667" "$(fcol upside_base)"
cr_run bash "$ctl" ruling "$RUN_ID" add --follow 2 --reason "改跟第二法"
cr_eq "r02" "r02" "$CR_OUT"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_eq "with a later ruling for method 2 the target is method 2's price" "$(g 100)" "$(fcol tp_target)"
cr_eq "the earlier ruling is superseded" "已被 r02 取代" "$(jcol r01 12)"
cr_has "the note names the later ruling" "$RUN_DIR/facts.tsv" '^tp_target\t100\t.*；跟: r02（裁定）'

# ---- run B: two peers — the even median, no outlier below three peers
cat > "$tmp/seedB.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6, 12],
    ['peerb', 'peer-b', 1606, 2409, 146, 12, 24],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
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
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 B" "$tmp/seedB.pl"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0 with two peers" 0
cr_eq "the even median is the average of the middle two (10 and 11)" "$(g 10.5)" "$(fcol peer_median_mult_fees)"
cr_eq "the even median of 5 and 5.5" "$(g 5.25)" "$(fcol peer_median_mult_revenue)"
cr_has "two peers stay unflagged (fewer than three)" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*离群: 无'
cr_has "the note counts two peers" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*同业 2 个（p01,p02）'

# ---- run C: MAD = 0 (three equal multiples) and method 2 without its assumptions
cat > "$tmp/seedC.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6, 12],
    ['peerb', 'peer-b', 1460, 2190, 146, 12, 24],
    ['peerc', 'peer-c', 2190, 3285, 219, 18, 36],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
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
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 C" "$tmp/seedC.pl"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0 without assumptions" 0
cr_eq "three equal multiples have the median 10" "$(g 10)" "$(fcol peer_median_mult_fees)"
cr_has "a MAD of zero flags nobody" "$RUN_DIR/facts.tsv" 'peer_median_mult_fees.*离群: 无'
cr_eq "method 1 without supply_12m is n.d." "n.d." "$(fcol tp_method1)"
cr_has "its reason names supply_12m" "$RUN_DIR/facts.tsv" '^tp_method1\tn\.d\..*源不可用（缺：supply_12m）'
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 80.3 --basis "12 个月后的流通量"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the recalc with supply_12m exits 0" 0
cr_eq "method 1 = 730 / 80.3" "$(g 730/80.3)" "$(fcol tp_method1)"
cr_eq "method 2 without its three assumptions is n.d." "n.d." "$(fcol tp_method2)"
cr_has "method 2's reason names the three assumptions" "$RUN_DIR/facts.tsv" \
    '^tp_method2\tn\.d\..*源不可用（缺：revenue_growth,holder_share,discount_rate）'
cr_eq "the target follows the only method with a result (run C)" "$(g 730/80.3)" "$(fcol tp_target)"
cr_has "the note says only method 1 has a result" "$RUN_DIR/facts.tsv" '^tp_target\t.*只有第 1 法有结果'
cr_eq "one method means no divergence" "n.d." "$(fcol tp_divergence)"

# ---- run D: the rating band edges, each solved by supply_12m alone; every edge supersedes the
# assumption and the rating row of the edge before. 803 / S lands the base price p% above 10.
seed_thesis_done "估值算术单测 D" "$tmp/seedA.pl"
# band-edge supplies land near 70–85; keep circ_supply inside the [1/3, 3] assume band
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["circ_supply", 80, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续" --revenue 1 --multiple 1 --facts tvl
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts tvl
for edge in "15 增持 11.5" "5 增持 10.5" "-5 中性 9.5" "-6 减持 9.4"; do
    set -- $edge; pct="$1"; band="$2"; div="$3"
    s="$(perl -e 'printf "%.17g", 803 / $ARGV[0]' -- "$div")"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value "$s" --basis "解出目标空间 $pct%"
    cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
    cr_rc "the calc for the $pct% edge exits 0" 0
    cr_eq "upside $pct lands on $pct" "$pct" "$(fcol upside_base)"
    cr_eq "upside $pct rates $band" "$band" "$(printf '%s\n' "$(cur_rating)" | cut -f4 | sed 's/（.*//')"
done
cr_eq "four calcs leave four rating rows" "4" "$(awk -F'\t' '$2 == "rating" { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"
cr_eq "the first rating row is superseded" "已被 v02 取代" "$(jcol v01 12)"
cr_eq "the second rating row is superseded" "已被 v03 取代" "$(jcol v02 12)"
cr_eq "exactly one rating row stays current" "1" "$(printf '%s\n' "$(cur_rating)" | grep -c .)"
cr_eq "four supply_12m registrations leave four assumption rows" \
    "4" "$(awk -F'\t' '$2 == "assumption" && $5 == "supply_12m" { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"
cr_eq "only the last assumption row is active" "a01,a02,a03" \
    "$(awk -F'\t' '$2 == "assumption" && $5 == "supply_12m" && $12 ~ /^已被 / { print $1 }' "$RUN_DIR/judgments.tsv" | paste -sd, -)"

# ---- run E: the three implied caps of method 1 are distinct, so a wrong synthesis cannot coincide with
# the right one (in run A two of them are both 803). Subject: fees 6 -> 73, revenue 12 -> 146, tvl 250.
# Peers: a (730, 73, 6, 24) -> 10 / 2.5 / 10; b (1460, 146, 12, 6) -> 10 / 20 / 10.
cat > "$tmp/seedE.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6, 24],
    ['peerb', 'peer-b', 1460, 2190, 146, 12, 6],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
    push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fdv", $fd, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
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
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 E" "$tmp/seedE.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0 on run E" 0
cr_eq "the fees median of 10 and 10" "$(g 10)" "$(fcol peer_median_mult_fees)"
cr_eq "the revenue median of 2.5 and 20" "$(g 11.25)" "$(fcol peer_median_mult_revenue)"
# implied caps: fees 10×73 = 730, revenue 11.25×146 = 1642.5, tvl 10×250 = 2500; the median is the revenue one
cr_eq "tp_method1 = median(730, 1642.5, 2500) / 3, not the fees or the tvl cap alone" "$(g 547.5)" "$(fcol tp_method1)"
cr_eq "tp_method1_fdv = median(1095, 2463.75, 3750) / 3" "$(g 821.25)" "$(fcol tp_method1_fdv)"
cr_eq "method 2 stays n.d. without its assumptions" "n.d." "$(fcol tp_method2)"
cr_eq "the target follows the only method with a result (run E)" "$(g 547.5)" "$(fcol tp_target)"

# ---- run F: no peer has a revenue row: the revenue median is n.d.; method 1 drops that leg and
# still computes over fees+tvl (有效腿: 2); method 2 stays n.d. (terminal needs the revenue median)
cat > "$tmp/seedF.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6],
    ['peerb', 'peer-b', 1460, 2190, 146, 12],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
    push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fdv", $fd, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_tvl", $tvl, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fees_30d", $f, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["tvl", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 F" "$tmp/seedF.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量"
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 100 --basis "全部分给持有者" --tier A
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "折现率"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0 on run F" 0
cr_has "the subject's own revenue multiple is a value" "$RUN_DIR/facts.tsv" "^mult_revenue\t$(g 1000/146)\t"
cr_has "a peer without a revenue row has an n.d. revenue multiple naming the missing row" "$RUN_DIR/facts.tsv" '^p01_mult_revenue\tn\.d\..*源不可用（缺：p01_revenue_30d）'
cr_has "the revenue median is n.d. when no peer has it" "$RUN_DIR/facts.tsv" '^peer_median_mult_revenue\tn\.d\..*源不可用（没有同业有这一项）'
# fees 10×73=730, tvl 10×250=2500; even median of two legs = 1615; / supply 3
cr_eq "method 1 drops the revenue leg and medians the two valid caps" "$(g 1615/3)" "$(fcol tp_method1)"
cr_has "method 1 remarks the two valid legs" "$RUN_DIR/facts.tsv" '^tp_method1\t.*有效腿: 2（fees,tvl）'
cr_has "method 2 is n.d. without the holders_revenue median, all four assumptions given" "$RUN_DIR/facts.tsv" '^tp_method2\tn\.d\..*源不可用（缺：peer_median_mult_holders_revenue）'
cr_eq "the target follows the only method with a result (run F)" "$(g 1615/3)" "$(fcol tp_target)"
cr_eq "the rating content has no embedded band legend" "-" \
    "$(printf '%s\n' "$(cur_rating)" | cut -f4 | grep -o '评级口径' || echo '-')"

# when every peer's underlying multiple is missing as 检索范围内未发现 (e.g. TVL absent on DefiLlama),
# the median's n.d. reason says 检索范围内未发现 too, not 源不可用 (venue r028 showed 源不可用 for HTTP-400 TVLs)
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run) = @ARGV;
    facts_upsert($run,
        map { ["p0${_}_tvl", "n.d.", "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "检索范围内未发现（TVL 响应不是数字）"] } (1, 2));
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part re-runs after marking peer TVLs not-found" 0
cr_has "an all not-found TVL leg labels its median n.d. as 检索范围内未发现" "$RUN_DIR/facts.tsv" \
    '^peer_median_mult_tvl\tn\.d\..*检索范围内未发现（没有同业有这一项）'
cr_has "the all missing-row revenue median still says 源不可用" "$RUN_DIR/facts.tsv" \
    '^peer_median_mult_revenue\tn\.d\..*源不可用（没有同业有这一项）'

# ---- run G: subject TVL = 0 drops the TVL leg (does not zero the median into the fee leg alone by force);
# with fees+revenue still valid, method 1 uses those two
cat > "$tmp/seedG.pl" <<'SEED'
my @peers = (
    ['peera', 'peer-a', 730, 1095, 73, 6, 12],
    ['peerb', 'peer-b', 1606, 2409, 146, 12, 24],
);
my ($i, @rows) = (0);
for my $p (@peers) {
    my ($id, $slug, $mc, $fd, $tvl, $f, $r) = @$p; $i++;
    my $n = sprintf('p%02d', $i);
    push @rows, ["${n}_market_cap", $mc, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fdv", $fd, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_tvl", $tvl, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_fees_30d", $f, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
                ["${n}_revenue_30d", $r, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["tvl", 0, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_30d", 6, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_30d", 12, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 G" "$tmp/seedG.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "the script part exits 0 on run G (tvl=0)" 0
cr_eq "mult_tvl is n.d. when subject tvl is zero" "n.d." "$(fcol mult_tvl)"
# fees med 10.5×73=766.5, revenue med 5.25×146=766.5; median of two = 766.5; /3
cr_eq "method 1 ignores the zero TVL leg" "$(g 766.5/3)" "$(fcol tp_method1)"
cr_has "method 1 remarks fees and revenue only" "$RUN_DIR/facts.tsv" '^tp_method1\t.*有效腿: 2（fees,revenue）'
cr_eq "the rating row does not embed 评级口径" "-" \
    "$(awk -F'\t' '$2=="rating" && $12=="-" { print $4 }' "$RUN_DIR/judgments.tsv" | grep -o '评级口径' || echo '-')"

# ---- run H: holder_share=0 → method 2 n.d.（无持币人路径）
seed_thesis_done "估值算术单测 H" "$tmp/seedA.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量" --evidence circ_supply
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value -58.9041095890411 --basis "近一年趋势"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 0 --basis "无持币人分配" --tier D
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "折现率"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "holder_share=0 calc exits 0" 0
cr_eq "method 2 is n.d. when holder_share is 0" "n.d." "$(fcol tp_method2)"
cr_has "method 2 names 无持币人路径 for holder_share=0" "$RUN_DIR/facts.tsv" \
    '^tp_method2\tn\.d\..*无持币人路径：holder_share=0'

# ---- run I: value_capture all 检索范围内未发现 → method 2 n.d.
seed_thesis_done "估值算术单测 I" "$tmp/seedA.pl"
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "检索范围内未发现" --source "https://docs.example/vc"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 3 --basis "12 个月后的流通量" --evidence circ_supply
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value -58.9041095890411 --basis "近一年趋势"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购用掉一半" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 20 --basis "折现率"
cr_run bash "$ctl" valuation "$RUN_ID" --window 30d
cr_rc "no-capture-path calc exits 0" 0
cr_eq "method 2 is n.d. when value_capture is absent" "n.d." "$(fcol tp_method2)"
cr_has "method 2 names 价值捕获主张为检索范围内未发现" "$RUN_DIR/facts.tsv" \
    '^tp_method2\tn\.d\..*价值捕获主张为检索范围内未发现'

# ---- run J: peer exclude removes a peer from medians and peer_flow_n without deleting its per-peer row
# Hand arithmetic (365d window, so annual flow = fees_1y directly, no 365/days fraction):
# before exclude: fees mults 10,20,30 (med 20), rev mults 5,10,15 (med 10), tvl mult 2 (all); mc 100/200/300.
# method 1 caps = median(20*100, 10*200, 2*250) = median(2000,2000,500) = 2000, / supply_12m=5 -> 400.
# exclude p01 -> remaining peers p02,p03: fees med = median(20,30) = 25, rev med = median(10,15) = 12.5;
# method 1 caps = median(25*100, 12.5*200, 2*250) = median(2500,2500,500) = 2500, /5 -> 500.
# method 2 with G=10, HS=50, R=10: rev12 = 200*1.1 = 220, hrev12 = 220*0.5 = 110;
# peer holders_revenue_1y = 5, 10, 10 -> holder mults 100/5=20, 200/10=20, 300/10=30 -> median 20 before exclude.
# after excluding p01 -> holder median over p02,p03 is median(20,30) = 25; tp2 = 20*(1+25) = 520 (4% from tp1=500, no ruling).
cat > "$tmp/seedJ.pl" <<'SEED'
my $ts = "2026-12-07T00:00:00Z";
my @peers = (
    ['pa', 'pa-s', 100, 200, 50, 10, 20, 5],
    ['pb', 'pb-s', 200, 400, 100, 10, 20, 10],
    ['pc', 'pc-s', 300, 600, 150, 10, 20, 10],
);
my (@rows, $i);
for my $p (@peers) {
    my ($cg, $slug, $mc, $fd, $tvl, $f, $r, $hr) = @$p;
    my $id = sprintf('p%02d', ++$i);
    push @rows,
        ["${id}_market_cap", $mc, "USD", "CoinGecko", "/api/v3/coins/markets", $ts, $ts, ""],
        ["${id}_fdv", $fd, "USD", "CoinGecko", "/api/v3/coins/markets", $ts, $ts, ""],
        ["${id}_tvl", $tvl, "USD", "DefiLlama", "/tvl/$slug", $ts, $ts, ""],
        ["${id}_fees_1y", $f, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_revenue_1y", $r, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_holders_revenue_1y", $hr, "USD", "DefiLlama", "-", $ts, $ts, ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", $ts, $ts, "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["circ_supply", 3, "枚", "CoinGecko", "-", $ts, $ts, ""],
    ["tvl", 250, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["fees_1y", 100, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["revenue_1y", 200, "USD", "DefiLlama", "-", $ts, $ts, ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道费用'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

add_j_assumptions() {
    cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 5 --basis "12 个月流通" --evidence circ_supply
    cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 10 --basis "增速"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购比例" --tier B
    cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "折现率"
}

seed_thesis_done "估值算术单测 J：peer exclude 剔除倍数样本" "$tmp/seedJ.pl"
add_j_assumptions
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "baseline 365d calc before exclude exits 0" 0
cr_eq "baseline fees median is 20" "20" "$(fcol peer_median_mult_fees)"
cr_eq "baseline method 1 target is 400" "400" "$(fcol tp_method1)"
cr_eq "baseline holders_revenue median is 20 (mults 20, 20, 30)" "20" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "baseline method 2 = hrev12×(1+20)/1.1/5 = 110×21/5.5 = 420" "420" "$(fcol tp_method2)"
cr_eq "J baseline valuation_peer_spread is '-' when fee spread 30/10=3 (<10x)" "-" "$(fcol valuation_peer_spread)"
cr_eq "J baseline books all 5 no_exclude keys as inactive '-'" "5" \
    "$(awk -F'\t' '$1 ~ /^no_exclude_/ && $2 == "-" {n++} END {print n+0}' "$RUN_DIR/facts.tsv")"

cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "同业费用为毛服务费，与主体回购销毁口径不可比" --reason-code gross_vs_burn --claims c01
cr_rc "peer exclude p01 exits 0" 0
# before recomputing, gate must notice booked valuation facts no longer match registration
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "gate after exclude without recalc exits 3" 3
cr_out "gate asks to recalc after peer exclude" '账本里的登记改了'

cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "recalc after peer exclude exits 0" 0
cr_eq "excluded peer keeps its per-peer multiple row for disclosure" "10" "$(fcol p01_mult_fees)"
cr_has "excluded peer's multiple note says 口径排除" "$RUN_DIR/facts.tsv" 'p01_mult_fees\t10\t.*口径排除'
cr_eq "fees median recomputes over remaining p02,p03 to 25" "25" "$(fcol peer_median_mult_fees)"
cr_eq "revenue median recomputes to 12.5" "12.5" "$(fcol peer_median_mult_revenue)"
cr_eq "peer_flow_n drops to 2 after excluding one peer" "2" "$(fcol valuation_peer_flow_n)"
cr_has "median note lists excluded peer ids" "$RUN_DIR/facts.tsv" '^peer_median_mult_fees\t.*排除未入样.*p01'
cr_eq "method 1 recomputes to 500" "500" "$(fcol tp_method1)"
cr_eq "holders_revenue median recomputes over remaining p02,p03 to 25" "25" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "excluded peer keeps its per-peer holders_revenue multiple for disclosure" "20" "$(fcol p01_mult_holders_revenue)"
cr_eq "method 2 recomputes with holder median 25 to 110×26/5.5 = 520" "520" "$(fcol tp_method2)"
cr_eq "target price is min(500,520)=500" "500" "$(fcol tp_target)"
# counterfactual = no peer excluded = Run J baseline (hand arithmetic above):
# fees med of (10,20,30)=20, rev med of (5,10,15)=10, holder med of (20,20,30)=20;
# tp1 = median(20*100,10*200,2*250)/5 = 2000/5 = 400; tp2 = 110*(1+20)/1.1/5 = 420.
cr_eq "J counterfactual fees median without exclusion is baseline 20" "20" "$(fcol no_exclude_peer_median_mult_fees)"
cr_eq "J counterfactual revenue median without exclusion is baseline 10" "10" "$(fcol no_exclude_peer_median_mult_revenue)"
cr_eq "J counterfactual holders_revenue median without exclusion is baseline 20" "20" "$(fcol no_exclude_peer_median_mult_holders_revenue)"
cr_eq "J counterfactual method 1 without exclusion is baseline 400 (vs formal 500)" "400" "$(fcol no_exclude_tp_method1)"
cr_eq "J counterfactual method 2 without exclusion is baseline 420 (vs formal 520)" "420" "$(fcol no_exclude_tp_method2)"
cr_eq "J no_exclude median note cites p01 back in sample and labels counterfactual" "1" \
    "$(awk -F'\t' '$1=="no_exclude_peer_median_mult_fees" && $8 ~ /p01_mult_fees/ && $8 ~ /未排除口径对照/ {n++} END {print n+0}' "$RUN_DIR/facts.tsv")"
cr_eq "J valuation_peer_spread stays '-' when in-sample fee ratio is 30/20=1.5" "-" "$(fcol valuation_peer_spread)"

cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts fees_1y
b_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续现状" --revenue 1 --multiple 1 --facts fees_1y
ba_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts fees_1y
bu_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
for sid in "$b_id" "$ba_id" "$bu_id"; do
    cr_run bash "$ctl" signpost "$RUN_ID" add --scenario "$sid" --observe "费用" --threshold "跌破 80" --at "季后"
done
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "recalc after scenarios so scenario target facts match ledger" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "valuation --done passes with one peer excluded via peer exclude" 0
cr_out "valuation --done NOTE discloses excluded peer and reason" '^NOTE: .*口径排除.*p01.*毛服务费'

cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p02 --reason "封盘后尝试排除" --reason-code gross_vs_burn --claims c01
cr_rc "peer exclude after valuation --done exits 3" 3
cr_run bash "$ctl" peer "$RUN_ID" include --peer p01
cr_rc "peer include after valuation --done exits 3" 3

# exclude two of three peers -> peer_flow_n 1 -> relative methods n.d.; peer include restores
seed_thesis_done "估值算术单测 J2：排除到只剩一家同业" "$tmp/seedJ.pl"
add_j_assumptions
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p01 --reason "口径排除一" --reason-code gross_vs_burn --claims c01
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p02 --reason "口径排除二" --reason-code gross_vs_burn --claims c01
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "J2 calc with only one remaining peer exits 0" 0
cr_eq "J2 peer_flow_n is 1" "1" "$(fcol valuation_peer_flow_n)"
cr_eq "J2 method 1 is n.d. under n=1" "n.d." "$(fcol tp_method1)"
cr_has "J2 method 1 note names n=1" "$RUN_DIR/facts.tsv" '^tp_method1\t.*n=1'
cr_eq "J2 counterfactual method 1 stays numeric 400 even when formal method 1 is n.d." "400" "$(fcol no_exclude_tp_method1)"
cr_eq "J2 counterfactual fees median stays 20 while formal thin sample has no median" "20" "$(fcol no_exclude_peer_median_mult_fees)"
cr_run bash "$ctl" peer "$RUN_ID" include --peer p02
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "after peer include p02 flow_n returns to 2" "2" "$(fcol valuation_peer_flow_n)"
cr_eq "after peer include p02 method 1 recomputes to 500 over p02,p03" "500" "$(fcol tp_method1)"
cr_run bash "$ctl" peer "$RUN_ID" include --peer p01
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "J2 after peer include p01 all 5 no_exclude keys reset to '-' without stale numbers" "5" \
    "$(awk -F'\t' '$1 ~ /^no_exclude_/ && $2 == "-" {n++} END {print n+0}' "$RUN_DIR/facts.tsv")"

# ---- run Jspread: peer multiple spread >10x warning (n=3 and n=2) + exclude/include counterfactual lifecycle
# Hand arithmetic (365d window, subject fees_1y=100, revenue_1y=200, tvl=250, supply_12m=5, G=10, HS=50, R=10):
# peer fees mults: p01=80/10=8, p02=200/10=20, p03=900/10=90 -> max/min = 90/8 = 11.25 (>10x); med(8,20,90)=20;
#   without p02: n=2 over (8,90), mean = (8+90)/2 = 49.
# peer revenue mults: p01=80/5=16, p02=200/20=10, p03=900/45=20 -> max/min = 20/10 = 2 (<10x); med=16; without p02 med(16,20)=18.
# peer tvl mults: p01=80/50=1.6, p02=200/100=2, p03=900/150=6 -> med=2; without p02 med(1.6,6)=3.8.
# peer holders_revenue mults: p01=80/4=20, p02=200/10=20, p03=900/30=30 -> med=20; without p02 med(20,30)=25.
# all 3 in sample: tp1 = median(20*100=2000, 16*200=3200, 2*250=500)/5 = 2000/5 = 400; tp2 = 20*(1+20) = 420.
# exclude p02: formal tp1 = median(49*100=4900, 18*200=3600, 3.8*250=950)/5 = 3600/5 = 720; formal tp2 = 20*(1+25) = 520.
cat > "$tmp/seedJspread.pl" <<'SEED'
my $ts = "2026-12-07T00:00:00Z";
my @peers = (
    ['spa', 'spa-s', 80, 120, 50, 10, 5, 4],
    ['spb', 'spb-s', 200, 300, 100, 10, 20, 10],
    ['spc', 'spc-s', 900, 1200, 150, 10, 45, 30],
);
my (@rows, $i);
for my $p (@peers) {
    my ($cg, $slug, $mc, $fd, $tvl, $f, $r, $hr) = @$p;
    my $id = sprintf('p%02d', ++$i);
    push @rows,
        ["${id}_market_cap", $mc, "USD", "CoinGecko", "/api/v3/coins/markets", $ts, $ts, ""],
        ["${id}_fdv", $fd, "USD", "CoinGecko", "-", $ts, $ts, ""],
        ["${id}_tvl", $tvl, "USD", "DefiLlama", "/tvl/$slug", $ts, $ts, ""],
        ["${id}_fees_1y", $f, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_revenue_1y", $r, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_holders_revenue_1y", $hr, "USD", "DefiLlama", "-", $ts, $ts, ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", $ts, $ts, "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["circ_supply", 3, "枚", "CoinGecko", "-", $ts, $ts, ""],
    ["tvl", 250, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["fees_1y", 100, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["revenue_1y", 200, "USD", "DefiLlama", "-", $ts, $ts, ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道费用'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

seed_thesis_done "估值算术单测 JspreadA：n=3 入样倍数跨度超十倍纯警示" "$tmp/seedJspread.pl"
add_j_assumptions
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "JspreadA calc with fee spread 11.25x exits 0" 0
cr_eq "JspreadA valuation_peer_spread is warn at fee max/min 11.25 (>10x)" "warn" "$(fcol valuation_peer_spread)"
cr_has "JspreadA spread note names fee range endpoints, ids and 11.25x" "$RUN_DIR/facts.tsv" \
    '^valuation_peer_spread.*费用腿 8\.00×（p01）～90\.00×（p03），跨度 11\.25×（n=3'
cr_eq "JspreadA n=3 spread note omits n=2 two-mean wording" "0" \
    "$(printf '%s\n' "$(fcol valuation_peer_spread 8)" | awk '/两家均值/{n++} END {print n+0}')"
cr_eq "JspreadA spread note does not flag revenue leg whose max/min is only 2" "0" \
    "$(printf '%s\n' "$(fcol valuation_peer_spread 8)" | awk '/收入腿/{n++} END {print n+0}')"
cr_eq "JspreadA fee median is 20 (outlier tagged but not removed)" "20" "$(fcol peer_median_mult_fees)"
cr_eq "JspreadA method 1 is hand-derived 400" "400" "$(fcol tp_method1)"
cr_eq "JspreadA method 2 is hand-derived 420" "420" "$(fcol tp_method2)"

cr_run bash "$ctl" scenario "$RUN_ID" add --name bear --text "下滑两成" --revenue 0.8 --multiple 0.8 --facts fees_1y
b_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$ctl" scenario "$RUN_ID" add --name base --text "延续现状" --revenue 1 --multiple 1 --facts fees_1y
ba_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$ctl" scenario "$RUN_ID" add --name bull --text "各增两成" --revenue 1.25 --multiple 1.2 --facts fees_1y
bu_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
for sid in "$b_id" "$ba_id" "$bu_id"; do
    cr_run bash "$ctl" signpost "$RUN_ID" add --scenario "$sid" --observe "费用" --threshold "跌破 80" --at "季后"
done
cr_run bash "$ctl" valuation "$RUN_ID"
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "JspreadA valuation --done passes despite >10x spread warning (pure warning)" 0

seed_thesis_done "估值算术单测 JspreadB：排除 p02 后 n=2 跨度与排除前后对照" "$tmp/seedJspread.pl"
add_j_assumptions
cr_run bash "$ctl" peer "$RUN_ID" exclude --peer p02 --reason "测试排除中间倍数同业后的均值退化与对照" --reason-code gross_vs_burn --claims c01
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "JspreadB recalc after excluding p02 exits 0" 0
cr_eq "JspreadB formal fees median over (8,90) degenerates to mean 49" "49" "$(fcol peer_median_mult_fees)"
cr_eq "JspreadB formal method 1 is hand-derived 720" "720" "$(fcol tp_method1)"
cr_eq "JspreadB formal method 2 is hand-derived 520" "520" "$(fcol tp_method2)"
cr_eq "JspreadB spread warns on n=2 sample" "warn" "$(fcol valuation_peer_spread)"
cr_has "JspreadB n=2 note states 两家均值 and n<3 离群检验不启用" "$RUN_DIR/facts.tsv" \
    '^valuation_peer_spread.*两家均值.*n<3 离群检验不启用'
cr_eq "JspreadB counterfactual fees median (unexcluded 20) differs from formal 49" "20" "$(fcol no_exclude_peer_median_mult_fees)"
cr_eq "JspreadB counterfactual revenue median (unexcluded 16) differs from formal 18" "16" "$(fcol no_exclude_peer_median_mult_revenue)"
cr_eq "JspreadB counterfactual holders median (unexcluded 20) differs from formal 25" "20" "$(fcol no_exclude_peer_median_mult_holders_revenue)"
cr_eq "JspreadB counterfactual method 1 (unexcluded 400) differs from formal 720" "400" "$(fcol no_exclude_tp_method1)"
cr_eq "JspreadB counterfactual method 2 (unexcluded 420) differs from formal 520" "420" "$(fcol no_exclude_tp_method2)"
cr_eq "JspreadB formal method 1 stays 720 (counterfactual never leaks into formal target)" "720" "$(fcol tp_method1)"

# ---- JspreadC: exact boundary 10x is NOT >10x
cat > "$tmp/seedJedge.pl" <<'SEED'
my $ts = "2026-12-07T00:00:00Z";
my @peers = (
    ['edgea', 'edgea-s', 80, 100, 40, 10, 8, 8],
    ['edgeb', 'edgeb-s', 800, 1000, 400, 10, 80, 80],
);
my (@rows, $i);
for my $p (@peers) {
    my ($cg, $slug, $mc, $fd, $tvl, $f, $r, $hr) = @$p;
    my $id = sprintf('p%02d', ++$i);
    push @rows,
        ["${id}_market_cap", $mc, "USD", "CoinGecko", "/api/v3/coins/markets", $ts, $ts, ""],
        ["${id}_fdv", $fd, "USD", "CoinGecko", "-", $ts, $ts, ""],
        ["${id}_tvl", $tvl, "USD", "DefiLlama", "/tvl/$slug", $ts, $ts, ""],
        ["${id}_fees_1y", $f, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_revenue_1y", $r, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_holders_revenue_1y", $hr, "USD", "DefiLlama", "-", $ts, $ts, ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", $ts, $ts, "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["circ_supply", 3, "枚", "CoinGecko", "-", $ts, $ts, ""],
    ["tvl", 250, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["fees_1y", 100, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["revenue_1y", 200, "USD", "DefiLlama", "-", $ts, $ts, ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道费用'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "估值算术单测 JspreadC：恰好十倍边界不触发跨度警示" "$tmp/seedJedge.pl"
add_j_assumptions
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "JspreadC exact 10x (80/8) does not trigger strict >10x warning" "-" "$(fcol valuation_peer_spread)"
cr_eq "JspreadC fees median over (8,80) is mean 44" "44" "$(fcol peer_median_mult_fees)"

# ---- run K: real short-window main deviation with 365d anchor n=1 -> warn, keep numeric target
# p01 mc=7300, fees_90d=22.5 -> annual 22.5*365/90=91.25 -> mult 80; fees_1y=730 -> 365d mult 10.
# p02 mc=14600, fees_90d=45 -> annual 45*365/90=182.5 -> mult 80; no fees_1y -> 365d flow n = 1.
# revenue_90d p01=45 (annual 182.5 -> 7300/182.5=40), p02=90 (annual 365 -> 14600/365=40) -> rev med 40.
# subject fees_90d=18 (annual 73), revenue_90d=36 (annual 146), tvl=0 -> method1 legs fees 80*73=5840 and rev 40*146=5840 -> /5 = 1168.
cat > "$tmp/seedK.pl" <<'SEED'
my $ts = "2026-12-07T00:00:00Z";
facts_upsert($run,
    ["p01_market_cap", 7300, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["p01_fdv", 14600, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["p01_tvl", 100, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p01_fees_90d", 22.5, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p01_revenue_90d", 45, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p01_holders_revenue_90d", 22.5, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p01_fees_1y", 730, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p02_market_cap", 14600, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["p02_fdv", 29200, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["p02_tvl", 200, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p02_fees_90d", 45, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p02_revenue_90d", 90, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["p02_holders_revenue_90d", 45, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["price", 10, "USD", "测算", "-", $ts, $ts, "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["circ_supply", 3, "枚", "CoinGecko", "-", $ts, $ts, ""],
    ["tvl", 0, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["fees_90d", 18, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["revenue_90d", 36, "USD", "DefiLlama", "-", $ts, $ts, ""]);
peers_append($run, ['pa', 'pa-s', '同赛道甲'], ['pb', 'pb-s', '同赛道乙']);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

seed_thesis_done "估值算术单测 K：短窗主窗偏离但 365d 锚 n=1" "$tmp/seedK.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 5 --basis "12 个月流通" --evidence circ_supply
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 10 --basis "增速"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --basis "回购比例" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "折现率"
cr_run bash "$ctl" valuation "$RUN_ID" --window 90d
cr_rc "90d forced short-window calc (365d n=1) exits 0" 0
cr_eq "90d fees median is 80" "80" "$(fcol peer_median_mult_fees)"
cr_eq "365d compare fees median is 10" "10" "$(fcol compare_365d_peer_median_mult_fees)"
cr_eq "warn path keeps numeric method 1 target 1168" "1168" "$(fcol tp_method1)"
# method 2 (plan A): holder median = 80 (same annualized hr as fees); rev12 = 146×1.1 = 160.6, hrev12 = 160.6×0.5 = 80.3;
# tp2 = hrev12×(1+80) / (1+10/100) / S = 80.3×81 / 1.1 / 5 = 6504.3 / 5.5 = 1182.6.
cr_eq "90d holders_revenue median is 80" "80" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "warn path keeps numeric method 2 target 1182.6 = 80.3×81/5.5" "1182.6" "$(fcol tp_method2)"
cr_eq "warn path keeps numeric tp_target 1168" "1168" "$(fcol tp_target)"
cr_eq "valuation_primary_deviation books warn" "warn" "$(fcol valuation_primary_deviation)"
cr_has "valuation_primary_deviation note names deviation and n=1 anchor" "$RUN_DIR/facts.tsv" \
    '^valuation_primary_deviation\twarn\t.*偏离.*n=1'
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "gate without scenarios still exits 3 on missing scenarios" 3
cr_no_out "gate recompute agrees with booked warn tp facts (no mismatch)" '账本里的登记改了'
cr_no_out "gate recompute agrees with booked warn rating (no band mismatch)" '评级与评级带不一致'

# ---- pure branch rules for the 365d-anchored hard n.d. path (n365>=2 reachable only when a short
# window was booked earlier and peers later gained 365d data; exercised directly on the two pure subs)
cr_run perl -e '
    my $file = $ARGV[0];
    open my $h, "<", $file or die $!;
    my $src = do { local $/; <$h> };
    my ($a) = $src =~ /(sub primary_deviation_action \{.*?\n\}\n)/s;
    my ($b) = $src =~ /(sub apply_primary_deviation_nd \{.*?\n\}\n)/s;
    die "missing pure helper subs" unless $a && $b;
    eval "$a\n$b\n1;\n" or die $@;
    my $bad = 0;
    my $chk = sub { my ($name, $cond) = @_; if (!$cond) { print STDERR "FAIL $name\n"; $bad++ } };
    $chk->("365d window never suppresses itself", primary_deviation_action("365d", 3, "d") eq "none");
    $chk->("no deviation detail is none", primary_deviation_action("90d", 3, "") eq "none");
    $chk->("n365>=2 with detail is nd", primary_deviation_action("90d", 2, "费用中位 8×") eq "nd");
    $chk->("n365=1 with detail is warn", primary_deviation_action("90d", 1, "费用中位 8×") eq "warn");
    my $c = {
        rows => [
            ["tp_method1", "10", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["tp_method1_fdv", "11", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["tp_method2", "12", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["tp_target", "10", "USD", "测算", "-", "t", "t", "inputs: x；跟: 取两法中较低者"],
            ["tp_divergence", "20", "%", "测算", "-", "t", "t", "inputs: x"],
            ["tp_bear", "8", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["tp_base", "10", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["tp_bull", "12", "USD", "测算", "-", "t", "t", "inputs: x"],
            ["upside_base", "10", "%", "测算", "-", "t", "t", "inputs: x"],
        ],
        tp1 => 10, tp1f => 11, tp2 => 12, target => 10, marker => "取两法中较低者",
        selected => 1, div => 20, up => 10, band => "中性", content => "中性（目标空间 10%）",
        tpscen => { bear => 8, base => 10, bull => 12 }, needs_ruling => 1,
    };
    my $why = "源不可用（主窗 90d 同业倍数偏离结构窗过大：费用中位 80× / 10× ≈ 8.0；阈值 >5×）";
    apply_primary_deviation_nd($c, $why);
    my %row = map { $_->[0] => $_ } @{ $c->{rows} };
    $chk->("tp1 cleared", !defined $c->{tp1} && !defined $c->{tp2} && !defined $c->{target});
    $chk->("tp_method1 row n.d. with reason", $row{tp_method1}[1] eq "n.d." && $row{tp_method1}[7] eq $why);
    $chk->("tp_target row n.d. and marker cleared", $row{tp_target}[1] eq "n.d." && !defined $c->{marker});
    $chk->("scenario and upside rows n.d.", $row{tp_bear}[1] eq "n.d." && $row{tp_base}[1] eq "n.d."
        && $row{tp_bull}[1] eq "n.d." && $row{upside_base}[1] eq "n.d.");
    $chk->("selected and div cleared", !defined $c->{selected} && !defined $c->{div});
    $chk->("rating becomes 无法评级（两法都没有结果）", $c->{content} eq "无法评级（两法都没有结果）"
        && $c->{band} eq "无法评级（两法都没有结果）" && $c->{needs_ruling} == 0);
    exit($bad ? 1 : 0);
' "$CR_ROOT/scripts/valuation/valuation_calc.pl"
cr_rc "primary deviation pure helpers behave per rule" 0

# ---- unanchored supply_12m (circ_supply row explicitly n.d. and assumption lacks --evidence):
# neither method may price per-token supply out of thin air; both TPs and adopted target go n.d. and
# the rating stays 无法评级 (valuation --done still completes with an honest 无法评级, not a deadlock).
cat > "$tmp/seed_unanchored.pl" <<'SEED'
my @rows = (
    ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["market_cap", "n.d.", "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "源不可用（HTTP 429）"],
    ["circ_supply", "n.d.", "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "源不可用（HTTP 429）"],
    ["tvl", 0, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_1y", 1000, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_1y", 500, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
);
for my $i (1, 2) {
    my $n = sprintf('p%02d', $i);
    push @rows,
        ["${n}_market_cap", 20000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["${n}_fees_1y", 100, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["${n}_revenue_1y", 50, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
        ["${n}_fees_30d", 10, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
}
push @rows, ["p01_fees_30d", 10, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
facts_upsert($run, @rows);
peers_append($run, ['peera', 'peer-a', '按量计费回购销毁与主体口径一致'], ['peerb', 'peer-b', '按量推理收费净收入销毁口径一致']);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

reg_full_stage_inputs() { # supplies scenarios + scenario signposts so valuation --done is only testing calc state
    for pair in "bear 0.5 0.6 低于 100 万美元 2027-03-01" "base 1 1 500 万至 800 万美元 2027-03-24" "bull 2 1.2 高于 1900 万美元 2027-04-01"; do
        set -- $pair
        cr_run bash "$ctl" scenario "$RUN_ID" add --name "$1" --text "情景 $1 假设" --revenue "$2" --multiple "$3" --facts fees_1y
        cr_run bash "$ctl" signpost "$RUN_ID" add --scenario "b0$( [ "$1" = bear ] && echo 1 || ([ "$1" = base ] && echo 2 || echo 3) )" --observe "DefiLlama 月度购毁" --threshold "$4 $5" --at "$6"
    done
}

seed_thesis_done "核心供应假设无证据硬闸" "$tmp/seed_unanchored.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1000000000 --basis "按粗估十二个月后流通规模填入"
cr_rc "unproven supply_12m registers as 待证据" 0
for spec in "revenue_growth 20" "holder_share 80" "discount_rate 20"; do
    set -- $spec
    if [[ "$1" == holder_share ]]; then
        cr_run bash "$ctl" assumption "$RUN_ID" add --key "$1" --value "$2" --basis "估值阶段参数" --tier A
    else
        cr_run bash "$ctl" assumption "$RUN_ID" add --key "$1" --value "$2" --basis "估值阶段参数"
    fi
done
reg_full_stage_inputs
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "valuation calc exits 0 even with unproven supply_12m" 0
cr_eq "unproven supply_12m makes tp_method1 n.d." "n.d." "$(fcol tp_method1)"
cr_eq "unproven supply_12m makes tp_method2 n.d." "n.d." "$(fcol tp_method2)"
cr_eq "unproven supply_12m makes adopted tp_target n.d." "n.d." "$(fcol tp_target)"
cr_eq "unproven supply_12m makes upside_base n.d." "n.d." "$(fcol upside_base)"
cr_eq "unproven supply_12m gives no single-peer reference price" "n.d." "$(fcol single_peer_ref_price)"
cr_has "unproven supply_12m tp_method1 reason names core assumption lack of evidence" "$RUN_DIR/facts.tsv" '^tp_method1\tn\.d\..*circ_supply.*supply_12m'
cr_has "rating row is 无法评级 naming unproven supply_12m" "$RUN_DIR/judgments.tsv" $'\t''rating''\t''-\t''无法评级（流通量 circ_supply 缺失'
# r035 retried: any non-n.d. fact passed as --evidence must not price tokens while circ_supply is n.d.
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 1000000000 --basis "按解锁时间表推算" --evidence price
cr_rc "supply_12m citing the spot price registers" 0
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "unrelated evidence cannot unlock a target while circ_supply is n.d." "n.d." "$(fcol tp_target)"
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "valuation --done completes honestly in 无法评级 instead of deadlocking" 0

# ---- single-peer n=1 reference price + compare window inputs lineage
cat > "$tmp/seed_single_peer.pl" <<'SEED'
my @rows = (
    ["price", 10, "USD", "测算", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["market_cap", 1000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["circ_supply", 100, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["tvl", 0, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_1y", 250, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_1y", 125, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["fees_30d", 15, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["revenue_30d", 8, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
);
# p01 has both 1y and 30d; p02 lacks 1y (only 200 days) but has 30d -> 365d flow n=1, 30d flow n=2
push @rows,
    ["p01_market_cap", 20000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p01_fees_1y", 5000, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p01_revenue_1y", 2500, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p01_fees_30d", 400, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p01_revenue_30d", 200, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p02_market_cap", 12000, "USD", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p02_fees_1y", "n.d.", "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "历史不足（现有 200 天，需要 365 天）"],
    ["p02_revenue_1y", "n.d.", "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "历史不足（现有 200 天，需要 365 天）"],
    ["p02_fees_30d", 300, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""],
    ["p02_revenue_30d", 150, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""];
facts_upsert($run, @rows);
peers_append($run, ['peera', 'peer-a', '按量计费回购销毁与主体口径一致'], ['peerb', 'peer-b', '按量推理收费净收入销毁口径一致']);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED
seed_thesis_done "单同业参照折算价与对照窗 inputs" "$tmp/seed_single_peer.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 105 --basis "流通量加线性解锁尾段" --evidence circ_supply
for spec in "revenue_growth 20" "holder_share 80" "discount_rate 20"; do
    set -- $spec
    if [[ "$1" == holder_share ]]; then
        cr_run bash "$ctl" assumption "$RUN_ID" add --key "$1" --value "$2" --basis "估值阶段参数" --tier A
    else
        cr_run bash "$ctl" assumption "$RUN_ID" add --key "$1" --value "$2" --basis "估值阶段参数"
    fi
done
reg_full_stage_inputs
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "single-peer valuation calc exits 0" 0
cr_eq "365d peer_flow_n is 1 (only p01 has 1y)" "1" "$(fcol valuation_peer_flow_n)"
cr_eq "single-peer keeps formal tp_method1 n.d." "n.d." "$(fcol tp_method1)"
cr_eq "single-peer keeps formal tp_target n.d." "n.d." "$(fcol tp_target)"
# p01 fees mult = 20000/5000 = 4, rev mult = 20000/2500 = 8; legs cap = 4*250=1000 and 8*125=1000; /S(105)
cr_eq "single_peer_ref_price is median(caps1)/S = 1000/105" "$(g 1000/105)" "$(fcol single_peer_ref_price)"
cr_has "single_peer_ref_price note labels itself non-target reference" "$RUN_DIR/facts.tsv" '^single_peer_ref_price\t.*非估值目标价'
cr_eq "compare_30d peer_flow_n is 2 (p01 and p02 both have 30d)" "2" "$(fcol compare_30d_valuation_peer_flow_n)"
cr_has "compare_30d median note inputs point to 30d upstream keys, not 365d mult keys" "$RUN_DIR/facts.tsv" \
    '^compare_30d_peer_median_mult_fees\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\t[^\t]+\tinputs: p01_market_cap,p01_fees_30d,p02_market_cap,p02_fees_30d'
cr_run perl -e 'open my $h, "<", $ARGV[0] or die; while (<$h>) { if (/^compare_30d_peer_median_mult_fees\t/) { exit(($0 =~ /inputs: p01_mult_fees/) ? 1 : 0) } } exit 1' "$RUN_DIR/facts.tsv"
cr_rc "compare_30d note no longer cites p01_mult_fees in inputs" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "single-peer valuation --done passes reconciliation including single_peer_ref_price" 0
cr_out "single-peer valuation --done still reports 无法评级" '^评级: 无法评级'


# ---- run L: plan A properties — holder_share scales method 2 proportionally, method 2 uses the holders_revenue
# median (not the revenue median or fees), n_hr < 2 blocks method 2 while method 1 survives, and a missing revenue
# median no longer blocks method 2 when the holders_revenue median is available.
# Shared seed L: 3 peers mc = 100, 200, 300; fees_1y = 10 (mults 10,20,30, med 20); revenue_1y = 10 (mults 10,20,30, med 20);
# holders_revenue_1y = 20, 20, 10 (mults 5, 10, 30 -> median 10, MAD = 5, no outlier: z of 30 is 0.6745*20/5 = 2.698 < 3.5);
# peer tvl = 50, 100, 150 (tvl mults all 2 -> median 2).
# Subject fees_1y = 50 (annual 50), revenue_1y = 200 (annual 200), tvl = 250:
#   method 1 implied caps = (20×50, 20×200, 2×250) = (1000, 4000, 500) -> median 1000 -> tp_method1 = 1000 / S(10) = 100.
# Method 2 (S = 10, G = 0, R = 10, rev12 = 200): divisor (1+R/100)*S = 1.1*10 = 11 = (1+med_hr):
#   HS = 50 -> hrev12 = 100 -> tp2 = 100*11/11 = 100; HS = 100 -> hrev12 = 200 -> tp2 = 200 (= 2 × 100).
cat > "$tmp/seedL.pl" <<'SEED'
my $ts = "2026-12-07T00:00:00Z";
my $mode = $ENV{SEED_L_MODE} // '';
my @peers = (
    ['la', 'la-s', 100, 200, 50, 10, 10, 20],
    ['lb', 'lb-s', 200, 400, 100, 10, 10, 20],
    ['lc', 'lc-s', 300, 600, 150, 10, 10, 10],
);
my (@rows, $i);
for my $p (@peers) {
    my ($cg, $slug, $mc, $fd, $tvl, $f, $r, $hr) = @$p;
    my $id = sprintf('p%02d', ++$i);
    my ($rv, $hv) = ($r, $hr);
    $hv = 'n.d.' if $mode eq 'one_hr' && $id ne 'p01';
    $rv = 'n.d.' if $mode eq 'no_rev';
    push @rows,
        ["${id}_market_cap", $mc, "USD", "CoinGecko", "-", $ts, $ts, ""],
        ["${id}_fdv", $fd, "USD", "CoinGecko", "-", $ts, $ts, ""],
        ["${id}_tvl", $tvl, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_fees_1y", $f, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_revenue_1y", $rv, "USD", "DefiLlama", "-", $ts, $ts, ""],
        ["${id}_holders_revenue_1y", $hv, "USD", "DefiLlama", "-", $ts, $ts, ""];
}
push @rows,
    ["price", 10, "USD", "测算", "-", $ts, $ts, "inputs: price_binance"],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["fdv", 1500, "USD", "CoinGecko", "-", $ts, $ts, ""],
    ["circ_supply", 10, "枚", "CoinGecko", "-", $ts, $ts, ""],
    ["tvl", 250, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["fees_1y", 50, "USD", "DefiLlama", "-", $ts, $ts, ""],
    ["revenue_1y", 200, "USD", "DefiLlama", "-", $ts, $ts, ""];
facts_upsert($run, @rows);
peers_append($run, map { [$_->[0], $_->[1], '同赛道'] } @peers);
state_set($run, $_, 'done') for qw(scope market fundamentals);
reseal($run);
SEED

add_l_assumptions() { # <holder_share>
    local hs_t
    hs_t="$(awk -v v="$1" 'BEGIN { if (v == 0) print "D"; else if (v <= 40) print "C"; else if (v <= 75) print "B"; else print "A" }')"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "12 个月流通" --evidence circ_supply
    cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value "$1" --basis "持币人分配比例" --tier "$hs_t"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "一成折现率"
}

# L1a: HS = 50 -> tp_method2 = 100
SEED_L_MODE="" seed_thesis_done "估值算术单测 L1a：第 2 法用持币人收入倍数" "$tmp/seedL.pl"
add_l_assumptions 50
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "L1a valuation calc exits 0" 0
cr_eq "L1a revenue median is 20 (deliberately different from holder median 10)" "20" "$(fcol peer_median_mult_revenue)"
cr_eq "L1a holders_revenue median is 10 (mults 5, 10, 30)" "10" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "L1a tp_method2 = 100×(1+10)/1.1/10 = 100" "100" "$(fcol tp_method2)"
cr_eq "L1a tp_method1 = median(1000,4000,500)/10 = 100" "100" "$(fcol tp_method1)"
cr_eq "L1a tp_target is 100" "100" "$(fcol tp_target)"

# L1b: HS = 100 (double L1a) -> tp_method2 = 200 (exactly 2 × 100; old formula barely moved when HS changed)
SEED_L_MODE="" seed_thesis_done "估值算术单测 L1b：holder_share 翻倍第 2 法同比翻倍" "$tmp/seedL.pl"
add_l_assumptions 100
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "L1b valuation calc exits 0" 0
cr_eq "L1b tp_method2 = 200×(1+10)/1.1/10 = 200 = 2 × L1a 100" "200" "$(fcol tp_method2)"

# L2: only p01 has holders_revenue (n_hr = 1) while fees/revenue sample n = 3 -> method 2 n.d., method 1 numeric
SEED_L_MODE="one_hr" seed_thesis_done "估值算术单测 L2：同业持币人收入仅 1 家" "$tmp/seedL.pl"
add_l_assumptions 50
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "L2 valuation calc exits 0" 0
cr_eq "L2 overall peer_flow_n stays 3 (not thin)" "3" "$(fcol valuation_peer_flow_n)"
cr_eq "L2 holders_revenue median over 1 valid peer is numeric 5" "5" "$(fcol peer_median_mult_holders_revenue)"
cr_eq "L2 tp_method2 is n.d. with n_hr=1" "n.d." "$(fcol tp_method2)"
cr_has "L2 tp_method2 reason names insufficient holders_revenue sample n=1" "$RUN_DIR/facts.tsv" \
    '^tp_method2\tn\.d\..*源不可用（同业持币人收入有效样本不足，n=1）'
cr_eq "L2 tp_method1 is still numeric 100" "100" "$(fcol tp_method1)"
cr_eq "L2 tp_target follows the only numeric method = 100" "100" "$(fcol tp_target)"

# L3: no peer has revenue (revenue median n.d., peer_flow_n = 3 from fees_1y) but 3 have holders_revenue -> method 2 computes
SEED_L_MODE="no_rev" seed_thesis_done "估值算术单测 L3：收入中位缺但持币人收入中位有" "$tmp/seedL.pl"
add_l_assumptions 50
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "L3 valuation calc exits 0" 0
cr_eq "L3 peer_median_mult_revenue is n.d." "n.d." "$(fcol peer_median_mult_revenue)"
cr_eq "L3 peer_flow_n is still 3 from fees" "3" "$(fcol valuation_peer_flow_n)"
cr_eq "L3 tp_method2 still computes to 100 without revenue median" "100" "$(fcol tp_method2)"

# ---- LT: holder_share --tier soft band writes valuation_holder_share_tier fact (warn/ok/-), never alters
# tp_method2 numbers, and tier/value edits without recalculation fail `valuation --done`.
# Independent hand arithmetic on seedL (same fixture as L1a): revenue_base = 200, revenue_growth = 0,
# discount_rate = 10, supply_12m = 10, holder median M_hr = 10 -> multiplier factor (1+10)/1.1/10 = 1,
# so tp_method2 = 200 * (HS/100) * 1 = 2*HS (HS=50 -> 100, HS=20 -> 40), independent of whether HS is in band.
SEED_L_MODE="" seed_thesis_done "估值算术单测 LT1：holder_share B 档区间外软提示不改公式" "$tmp/seedL.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "12 个月流通" --evidence circ_supply
cr_run bash "$ctl" assumption "$RUN_ID" add --key revenue_growth --value 0 --basis "持平"
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 20 --basis "按 B 档登记的低于区间测试值" --tier B
cr_run bash "$ctl" assumption "$RUN_ID" add --key discount_rate --value 10 --basis "一成折现率"
cr_run bash "$ctl" valuation "$RUN_ID"
cr_rc "LT1 valuation calc with out-of-band holder_share exits 0" 0
cr_eq "LT1 tp_method2 still equals exact formula 200*(20/100)*1 = 40" "40" "$(fcol tp_method2)"
cr_eq "LT1 valuation_holder_share_tier fact is warn" "warn" "$(fcol valuation_holder_share_tier)"
cr_has "LT1 warn note names tier B, band 40-75 and actual 20" "$RUN_DIR/facts.tsv" \
    '^valuation_holder_share_tier\twarn\t.*B.*40%.*75%.*20%'

cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_no_out "LT1 recalculated ledger does not report stale tier mismatch on --done" '估值没有重算'

cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --tier B --basis "移回 B 档区间内但故意不重算"
cr_rc "LT1 re-registering in-band holder_share 50 exits 0 before recalc" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "LT1 changing holder_share value after calc without recalc fails --done (exit 3)" 3
cr_out "LT1 stale mismatch names valuation_holder_share_tier" '估值没有重算.*valuation_holder_share_tier'

cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "LT1 after recalc holder_share_tier is ok for 50 in B band" "ok" "$(fcol valuation_holder_share_tier)"
cr_eq "LT1 after recalc tp_method2 returns to 2*50 = 100" "100" "$(fcol tp_method2)"

# Change ONLY --tier (value stays 50; A band 75-100 vs B band 40-75): tier-only edit must also fail --done.
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 50 --tier A --basis "只改档位不改数值也要重算"
cr_rc "LT2 changing only --tier after calc exits 0 on registration" 0
cr_run bash "$ctl" valuation "$RUN_ID" --done
cr_rc "LT2 tier-only edit without recalc also fails --done (exit 3)" 3
cr_out "LT2 stale mismatch from tier-only edit names valuation_holder_share_tier" '估值没有重算.*valuation_holder_share_tier'
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "LT2 holder_share 50 outside A band 75-100 becomes warn" "warn" "$(fcol valuation_holder_share_tier)"

# Inclusive band boundaries: A lower 75 -> ok, C upper 40 -> ok, D 0 -> ok (D 0 makes method 2 n.d. by holder_share=0 rule)
for edge in "75 A" "40 C"; do
    set -- $edge
    SEED_L_MODE="" seed_thesis_done "估值算术单测 LT3 边界：$1 在 $2 档闭区间端点" "$tmp/seedL.pl"
    cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "12 个月流通" --evidence circ_supply
    cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value "$1" --basis "区间闭端点测试" --tier "$2"
    cr_run bash "$ctl" valuation "$RUN_ID"
    cr_rc "LT3 calc exits 0 for boundary HS=$1 tier=$2" 0
    cr_eq "LT3 boundary HS=$1 at tier $2 inclusive endpoint is ok not warn" "ok" "$(fcol valuation_holder_share_tier)"
done

SEED_L_MODE="" seed_thesis_done "估值算术单测 LT4：D 档非零偏离与旧账本兼容" "$tmp/seedL.pl"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "12 个月流通" --evidence circ_supply
cr_run bash "$ctl" assumption "$RUN_ID" add --key holder_share --value 5 --basis "D 档应为 0 的偏离测试" --tier D
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "LT4 holder_share 5 in D tier (band 0) is warn" "warn" "$(fcol valuation_holder_share_tier)"

# Legacy ledger: holder_share assumption seeded straight into judgments.tsv without holder_share_tier fact
SEED_L_MODE="" seed_thesis_done "估值算术单测 LT5：旧账本未记档位时不误报 warn" "$tmp/seedL.pl"
perl -I"$CR_ROOT/scripts/ledger" -MLedger=judgments_append,reseal -e '
    my ($r) = @ARGV;
    judgments_append($r, ["assumption", "-", "holder_share=50（旧格式无档位）", "holder_share", "50", "-", "-", "-", "-", "-", "待证据", "2026-12-07T00:00:00Z"]);
    reseal($r);
' "$RUN_DIR"
cr_run bash "$ctl" assumption "$RUN_ID" add --key supply_12m --value 10 --basis "12 个月流通" --evidence circ_supply
cr_run bash "$ctl" valuation "$RUN_ID"
cr_eq "LT5 legacy ledger without holder_share_tier fact gets '-' (no warning)" "-" "$(fcol valuation_holder_share_tier)"
