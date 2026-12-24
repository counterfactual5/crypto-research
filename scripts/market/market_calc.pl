#!/usr/bin/perl
# market_calc.pl <run dir> — the market stage: fetches every item of docs/design/pipeline.md §4 through the
# fetch command, picks each series by "more bars wins" (a tie keeps Binance), computes the derived values and
# writes the ledger in one pass (one reseal). Priority tables are tried in order; a fallback source is tried
# only when the earlier one yields no value. Exit: 0 ok | 3 gate not met (no price from any source, the
# scope stage has not confirmed the identity, or a close in a series is not positive). On a gate failure
# nothing is written.
use strict;
use warnings;
use JSON::PP ();
use Ledger qw(table_get table_upsert state_get state_set reseal series_store utc_now utc_from_epoch);
use Fetch qw(fetch_json retry_down);
use MarketMath qw(median mean pstd logret beta_corr max_of min_of);

my $usage = "usage: market_calc.pl <run dir>\n";
my $run = shift @ARGV or die $usage;
die $usage if @ARGV;
die "market_calc: $run is not a run directory\n" unless -d $run;

my $BTC_CG_ID   = 'bitcoin';    # the fixed benchmark: BTC on every source
my $BTC_SYMBOL  = 'BTCUSDT';

sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }

my $ticker = table_get($run, 'scope.tsv', 'ticker');
my $cg_id  = table_get($run, 'scope.tsv', 'coingecko_id');
gate_fail('范围阶段未完成：scope.tsv 还没有 coingecko_id（先照 next 执行范围阶段）')
    unless defined $cg_id && $cg_id ne '';
gate_fail('scope.tsv 还没有 ticker 行') unless defined $ticker && $ticker ne '';
# the thesis stage cites these rows: once it is done the ledger no longer takes a new set of them
# (docs/design/pipeline.md §3 — the same rule the valuation, risk and report stages follow)
gate_fail('论点阶段已完成，行情不再改写；要更新行情，另起一个新运行')
    if (state_get($run, 'thesis') // '') eq 'done';

my $NOW = utc_now();

# ---------------------------------------------------------------- small helpers

sub num { # a JSON scalar -> a number, undef when it is not one
    my ($v) = @_;
    return undef if !defined $v || ref $v || $v eq '';
    return undef unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
    return $v + 0;
}

sub hval { # <hashref> <key, ...>: the value at the nested path, undef when a level is not a hash
    my ($h, @keys) = @_;
    for my $k (@keys) {
        return undef unless ref($h) eq 'HASH';
        $h = $h->{$k};
    }
    return $h;
}

sub row { my ($k, $v, $unit, $src, $ep, $asof, $note) = @_; return [$k, $v, $unit, $src, $ep, $asof, $NOW, defined $note ? $note : ''] }
sub nd_row { # key, unit, tried [source, endpoint] pairs, reason
    my ($k, $unit, $tried, $reason) = @_;
    return [$k, 'n.d.', $unit, join(',', map { $_->[0] } @$tried), join(',', map { $_->[1] } @$tried), $NOW, $NOW, $reason];
}
sub hist_note { my ($have, $need) = @_; return "历史不足（现有 $have 根，需要 $need 根）" }
sub field_missing { my ($f) = @_; return "检索范围内未发现（响应无 $f）" }

sub day_of_ms {
    my ($ms) = @_;
    my @t = gmtime(int($ms / 1000));
    return sprintf('%04d-%02d-%02d', $t[5] + 1900, $t[4] + 1, $t[3]);
}

sub klines_rows { # a Binance klines array -> [date, close] rows, undef when one close is not a number
    my ($doc) = @_;
    return undef unless ref($doc) eq 'ARRAY';
    my @rows;
    for my $k (@$doc) {
        my $c = num($k->[4]);
        return undef unless defined $c;
        push @rows, [day_of_ms($k->[0]), $c];
    }
    return \@rows;
}

sub chart_rows { # a CoinGecko market_chart -> the 00:00 UTC points of every day but the last, plus the
    # request-time point; matches the oracle's reading of the endpoint. The live chart carries the running
    # day's 00:00 point as well; the request-time point supersedes it, and one close a day is the invariant.
    my ($doc) = @_;
    my $prices = ref($doc) eq 'HASH' ? $doc->{prices} : undef;
    return undef unless $prices && ref($prices) eq 'ARRAY' && @$prices;
    my $last_day = day_of_ms($prices->[-1][0]);
    my @rows;
    for my $i (0 .. $#$prices - 1) {
        my $d = day_of_ms($prices->[$i][0]);
        push @rows, [$d, $prices->[$i][1] + 0] if ($prices->[$i][0] % 86_400_000) == 0 && $d ne $last_day;
    }
    push @rows, [day_of_ms($prices->[-1][0]), $prices->[-1][1] + 0];
    return \@rows;
}

sub pick_series { # (binance rows, coingecko rows) -> (rows, source, endpoint): more bars wins, tie keeps Binance
    my ($bn, $cg) = @_;
    if ($bn && (!$cg || @$bn >= @$cg)) { return ($bn, 'Binance', '/api/v3/klines') }
    if ($cg) { return ($cg, 'CoinGecko', $_[2]) }
    return (undef, undef, undef);
}

# ---------------------------------------------------------------- the fetches (one request per document)

my $sym = uc($ticker) . 'USDT';
my $f_bn_t   = fetch_json($run, 'binance_ticker',     "https://api.binance.com/api/v3/ticker/24hr?symbol=$sym");
my $f_bn_tb  = fetch_json($run, 'binance_ticker_btc', "https://api.binance.com/api/v3/ticker/24hr?symbol=$BTC_SYMBOL");
my $f_coin   = retry_down(sub { fetch_json($run, 'coingecko_coin',     "https://api.coingecko.com/api/v3/coins/$cg_id?localization=false&tickers=false&market_data=true&community_data=false&developer_data=false&sparkline=false") });
my $f_simple = retry_down(sub { fetch_json($run, 'coingecko_simple',   "https://api.coingecko.com/api/v3/simple/price?ids=$cg_id,$BTC_CG_ID&vs_currencies=usd&include_market_cap=true") });
my $f_chart  = retry_down(sub { fetch_json($run, 'coingecko_chart',    "https://api.coingecko.com/api/v3/coins/$cg_id/market_chart?vs_currency=usd&days=200&interval=daily") });
my $f_chartb = retry_down(sub { fetch_json($run, 'coingecko_chart_btc', "https://api.coingecko.com/api/v3/coins/$BTC_CG_ID/market_chart?vs_currency=usd&days=200&interval=daily") });
my $f_kl     = fetch_json($run, 'binance_klines',     "https://api.binance.com/api/v3/klines?symbol=$sym&interval=1d&limit=1000");
my $f_klb    = fetch_json($run, 'binance_klines_btc', "https://api.binance.com/api/v3/klines?symbol=$BTC_SYMBOL&interval=1d&limit=1000");
my $f_llama  = fetch_json($run, 'llama_prices',       "https://coins.llama.fi/prices/current/coingecko:$cg_id,coingecko:$BTC_CG_ID");
my $f_fng    = fetch_json($run, 'fear_greed',         "https://api.alternative.me/fng/?limit=30");

# ---------------------------------------------------------------- raw rows

my @rows;

# price_binance / btc_price_binance
for my $p (['price_binance', $f_bn_t], ['btc_price_binance', $f_bn_tb]) {
    my ($k, $f) = @$p;
    my $doc = $f->{class} eq 'ok' && ref($f->{doc}) eq 'HASH' ? $f->{doc} : undef;
    my $v = $doc ? num($doc->{lastPrice}) : undef;
    if (defined $v) { push @rows, row($k, $v, 'USD', 'Binance', '/api/v3/ticker/24hr', $NOW) }
    else {
        my $reason = $f->{class} eq 'ok' ? field_missing('lastPrice') : $f->{reason};
        push @rows, nd_row($k, 'USD', [['Binance', '/api/v3/ticker/24hr']], $reason);
    }
}

# price_coingecko / btc_price_coingecko from one simple/price request
my $simple_doc = $f_simple->{class} eq 'ok' ? $f_simple->{doc} : undef;
for my $p (['price_coingecko', $cg_id], ['btc_price_coingecko', $BTC_CG_ID]) {
    my ($k, $id) = @$p;
    my $rec = $simple_doc && ref($simple_doc) eq 'HASH' && ref($simple_doc->{$id}) eq 'HASH' ? $simple_doc->{$id} : undef;
    my $v = $rec ? num($rec->{usd}) : undef;
    if (defined $v) { push @rows, row($k, $v, 'USD', 'CoinGecko', '/api/v3/simple/price', $NOW) }
    else {
        my $reason = $f_simple->{class} eq 'ok' ? "检索范围内未发现（响应无 $id.usd）" : $f_simple->{reason};
        push @rows, nd_row($k, 'USD', [['CoinGecko', '/api/v3/simple/price']], $reason);
    }
}

# price_llama / btc_price_llama from one coins.llama.fi request
my $llama_coins = $f_llama->{class} eq 'ok' && ref($f_llama->{doc}) eq 'HASH' ? $f_llama->{doc}{coins} : undef;
for my $p (['price_llama', "coingecko:$cg_id"], ['btc_price_llama', "coingecko:$BTC_CG_ID"]) {
    my ($k, $ck) = @$p;
    my $rec = $llama_coins && ref($llama_coins) eq 'HASH' && ref($llama_coins->{$ck}) eq 'HASH' ? $llama_coins->{$ck} : undef;
    my $v = $rec ? num($rec->{price}) : undef;
    if (defined $v) {
        my $asof = $rec->{timestamp} ? utc_from_epoch($rec->{timestamp}) : $NOW;
        push @rows, row($k, $v, 'USD', 'DefiLlama', '/prices/current/coingecko:…', $asof);
    }
    else {
        my $reason = $f_llama->{class} eq 'ok' ? "检索范围内未发现（响应无 $ck）" : $f_llama->{reason};
        push @rows, nd_row($k, 'USD', [['DefiLlama', '/prices/current/coingecko:…']], $reason);
    }
}

# the multi-row price items: every row |v − median| / |median| > 5% gets DISAGREE and the magnitude
for my $trio (['price_binance', 'price_coingecko', 'price_llama', 'price'],
              ['btc_price_binance', 'btc_price_coingecko', 'btc_price_llama', 'btc_price']) {
    my ($k1, $k2, $k3, $ksum) = @$trio;
    my @members = grep { $_->[0] eq $k1 || $_->[0] eq $k2 || $_->[0] eq $k3 } @rows;
    my @vals = map { $_->[1] } grep { $_->[1] ne 'n.d.' } @members;
    for my $m (@members) {
        if (@vals > 1 && $m->[1] ne 'n.d.') {
            my $med = median(@vals);
            my $dev = abs($m->[1] - $med) / abs($med);
            $m->[7] = sprintf('DISAGREE %.1f%%', $dev * 100) if $dev > 0.05;
        }
    }
    if (@vals) {
        my @used = map { $_->[0] } grep { $_->[1] ne 'n.d.' } @members;
        my $note = 'inputs: ' . join(',', @used);
        $note .= ' 单源' if @used == 1;
        push @rows, row($ksum, median(@vals), 'USD', '测算', '-', $NOW, $note);
    }
    else {
        push @rows, nd_row($ksum, 'USD', [['测算', '-']], $members[0][7]);
    }
}

# market_cap: CoinGecko coins/{id} -> simple/price
my $coin_doc = $f_coin->{class} eq 'ok' && ref($f_coin->{doc}) eq 'HASH' ? $f_coin->{doc} : undef;
my $coin_md  = $coin_doc && ref($coin_doc->{market_data}) eq 'HASH' ? $coin_doc->{market_data} : undef;
{
    my @tried = (['CoinGecko', '/api/v3/coins/{id}'], ['CoinGecko', '/api/v3/simple/price']);
    my @reasons;
    my $v;
    my $asof = $NOW;
    if (defined $coin_md) {
        $v = num(hval($coin_md, 'market_cap', 'usd'));
        push @reasons, field_missing('market_cap.usd') unless defined $v;
    }
    else { push @reasons, $f_coin->{reason} }
    if (!defined $v && defined $simple_doc) {
        my $v2 = num(hval($simple_doc, $cg_id, 'market_cap'));
        if (defined $v2) { $v = $v2; splice @tried, 0, 1; @reasons = () }
        else { push @reasons, "检索范围内未发现（响应无 $cg_id.market_cap）" }
    }
    if (defined $v) { push @rows, row('market_cap', $v, 'USD', 'CoinGecko', $tried[0][1], $asof) }
    else { push @rows, nd_row('market_cap', 'USD', \@tried, join('；', @reasons)) }
}

# the single-source fields of coins/{id}
for my $p (['fdv',          'fully_diluted_valuation.usd', ['fully_diluted_valuation', 'usd'], 'USD'],
           ['circ_supply',  'circulating_supply',          ['circulating_supply'],             '枚'],
           ['total_supply', 'total_supply',                ['total_supply'],                   '枚'],
           ['max_supply',   'max_supply',                  ['max_supply'],                     '枚'],
           ['ath',          'ath.usd',                     ['ath', 'usd'],                     'USD'],
           ['volume_24h',   'total_volume.usd',            ['total_volume', 'usd'],            'USD']) {
    my ($k, $field, $path, $unit) = @$p;
    if (!defined $coin_md) { push @rows, nd_row($k, $unit, [['CoinGecko', '/api/v3/coins/{id}']], $f_coin->{reason}) }
    else {
        my $v = num(hval($coin_md, @$path));
        if (defined $v) { push @rows, row($k, $v, $unit, 'CoinGecko', '/api/v3/coins/{id}', $NOW) }
        else { push @rows, nd_row($k, $unit, [['CoinGecko', '/api/v3/coins/{id}']], field_missing($field)) }
    }
}

# CoinPaprika fallback: only when CoinGecko coins/{id} is an outage (class "down") — never when CoinGecko
# answered and lacks a field such as max_supply. Only still-n.d. market_cap/circ_supply/total_supply rows
# are filled, and a candidate must match symbol AND name AND sit within 15% of the multi-source median price.
# A failed lookup leaves the original n.d. rows (provenance and reason text included) byte-identical.
if ($f_coin->{class} eq 'down') {
    my %need_nd;
    for my $r (@rows) {
        $need_nd{$r->[0]} = 1 if ($r->[1] // '') eq 'n.d.'
            && ($r->[0] eq 'market_cap' || $r->[0] eq 'circ_supply' || $r->[0] eq 'total_supply');
    }
    if (%need_nd) {
        my $cp = retry_down(sub { fetch_json($run, 'coinpaprika_tickers', 'https://api.coinpaprika.com/v1/tickers') });
        my $list = ($cp->{class} eq 'ok' && ref($cp->{doc}) eq 'ARRAY') ? $cp->{doc} : undef;
        my ($pnow) = map { $_->[1] + 0 } grep { $_->[0] eq 'price' && ($_->[1] // '') ne 'n.d.' } @rows;
        my $want_sym = uc($ticker);
        # a symbol is not an identity: the name (or the id behind its symbol prefix) must also be the asset's
        my $plain = sub { my $t = lc($_[0] // ''); $t =~ s/[^a-z0-9]//g; return $t };
        my %want_name = map { $plain->($_) => 1 }
            grep { defined $_ && $_ ne '' && $_ ne '-' } $cg_id, table_get($run, 'scope.tsv', 'llama_slug');
        my @cand;
        if ($list && defined $pnow && $pnow > 0) {
            for my $it (@$list) {
                next unless ref($it) eq 'HASH';
                next unless defined $it->{symbol} && uc($it->{symbol}) eq $want_sym;
                (my $id_tail = $it->{id} // '') =~ s/\A[^-]*-//;
                next unless $want_name{ $plain->($it->{name}) } || $want_name{ $plain->($id_tail) };
                my $q = hval($it, 'quotes', 'USD');
                next unless ref($q) eq 'HASH';
                my $cp_price = num($q->{price});
                next unless defined $cp_price && $cp_price > 0;
                next if abs($cp_price - $pnow) / $pnow > 0.15;
                my $mc = num($q->{market_cap});
                push @cand, [$it, $q, defined $mc ? $mc : 0];
            }
        }
        if (@cand) {
            my @sorted = sort { $b->[2] <=> $a->[2] } @cand;
            my ($best, $bq) = ($sorted[0][0], $sorted[0][1]);
            my %fill = (
                market_cap   => num($bq->{market_cap}),
                circ_supply  => num($best->{circulating_supply}),
                total_supply => num($best->{total_supply}),
            );
            for my $r (@rows) {
                my $k = $r->[0];
                next unless $need_nd{$k} && $r->[1] eq 'n.d.';
                my $v = $fill{$k};
                next unless defined $v;
                my $unit = $k eq 'market_cap' ? 'USD' : '枚';
                $r = row($k, $v, $unit, 'CoinPaprika', '/v1/tickers', $NOW,
                    "inputs: CoinPaprika /v1/tickers（CoinGecko coins/{id} 源不可用兜底；symbol=$want_sym、名称一致且与现价偏差 ≤15% 匹配）");
            }
        }
    }
}

# ath_date: the ISO moment CoinGecko reports, at second precision
if (!defined $coin_md) { push @rows, nd_row('ath_date', '日期', [['CoinGecko', '/api/v3/coins/{id}']], $f_coin->{reason}) }
else {
    my $d = hval($coin_md, 'ath_date', 'usd');
    if (defined $d && !ref $d && $d ne '') {
        my $v = $d =~ /\A(\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2})/ ? "$1Z" : $d;
        push @rows, row('ath_date', $v, '日期', 'CoinGecko', '/api/v3/coins/{id}', $NOW);
    }
    else { push @rows, nd_row('ath_date', '日期', [['CoinGecko', '/api/v3/coins/{id}']], field_missing('ath_date.usd')) }
}

# change_24h: Binance 24hr ticker -> CoinGecko coins/{id}
{
    my $bn_doc = $f_bn_t->{class} eq 'ok' && ref($f_bn_t->{doc}) eq 'HASH' ? $f_bn_t->{doc} : undef;
    my $v = defined $bn_doc ? num($bn_doc->{priceChangePercent}) : undef;
    my @tried = (['Binance', '/api/v3/ticker/24hr']);
    my $ep = '/api/v3/ticker/24hr';
    my $asof = $NOW;
    if (!defined $v) {
        push @tried, ['CoinGecko', '/api/v3/coins/{id}'];
        $ep = '/api/v3/coins/{id}';
        if (defined $coin_md) {
            $v = num($coin_md->{price_change_percentage_24h});
        }
    }
    if (defined $v) { push @rows, row('change_24h', $v, '%', $tried[-1][0], $ep, $asof) }
    else {
        my @reasons;
        push @reasons, $f_bn_t->{class} eq 'ok' ? field_missing('priceChangePercent') : $f_bn_t->{reason};
        push @reasons, field_missing('price_change_percentage_24h') if defined $coin_md;
        push @rows, nd_row('change_24h', '%', \@tried, join('；', @reasons));
    }
}

# ---------------------------------------------------------------- the series

my ($cl_rows, $cl_src, $cl_ep) = pick_series(klines_rows($f_kl->{doc}), chart_rows($f_chart->{doc}),
                                             "/api/v3/coins/$cg_id/market_chart");
my ($bc_rows, $bc_src, $bc_ep) = pick_series(klines_rows($f_klb->{doc}), chart_rows($f_chartb->{doc}),
                                             "/api/v3/coins/$BTC_CG_ID/market_chart");

# a repeated date would silently overwrite a day in the series file: one close a day, or no booking
sub dup_date { # [date, close, ...] -> the first date that appears twice, '' when none
    my ($rows) = @_;
    my %seen;
    for my $r (@$rows) { return $r->[0] if $seen{ $r->[0] }++ }
    return '';
}
my $dup_cl = $cl_rows ? dup_date($cl_rows) : '';
my $dup_bc = $bc_rows ? dup_date($bc_rows) : '';
gate_fail("日线序列出现重复日期 $dup_cl（closes）：一天一行，重复说明响应有问题，不入账") if $dup_cl ne '';
gate_fail("日线序列出现重复日期 $dup_bc（btc_closes）：一天一行，重复说明响应有问题，不入账") if $dup_bc ne '';

my $cl_reason;
if ($cl_rows) { push @rows, row('closes', scalar @$cl_rows, '点', $cl_src, $cl_ep, $NOW) }
else {
    my @tried = (['Binance', '/api/v3/klines'], ['CoinGecko', '/api/v3/coins/{id}/market_chart']);
    my @reasons;
    push @reasons, 'Binance /api/v3/klines：'
        . ($f_kl->{class} eq 'ok' ? '检索范围内未发现（响应无可用 klines）' : $f_kl->{reason});
    push @reasons, "CoinGecko /api/v3/coins/$cg_id/market_chart："
        . ($f_chart->{class} eq 'ok' ? '检索范围内未发现（响应无可用 prices）' : $f_chart->{reason});
    $cl_reason = join('；', @reasons);
    push @rows, nd_row('closes', '点', \@tried, $cl_reason);
}
my $bc_reason;
if ($bc_rows) { push @rows, row('btc_closes', scalar @$bc_rows, '点', $bc_src, $bc_ep, $NOW) }
else {
    my @tried = (['Binance', '/api/v3/klines'], ['CoinGecko', '/api/v3/coins/bitcoin/market_chart']);
    my @reasons;
    push @reasons, $f_klb->{class} eq 'ok' ? '检索范围内未发现（响应无可用 klines）' : $f_klb->{reason};
    push @reasons, $f_chartb->{class} eq 'ok' ? '检索范围内未发现（响应无可用 prices）' : $f_chartb->{reason};
    $bc_reason = join('；', @reasons);
    push @rows, nd_row('btc_closes', '点', \@tried, $bc_reason);
}

# ---------------------------------------------------------------- the gate: no price from any source -> not released

my @price_vals = map { $_->[1] } grep { $_->[0] =~ /\Aprice_(binance|coingecko|llama)\z/ && $_->[1] ne 'n.d.' } @rows;
unless (@price_vals) {
    gate_fail('行情未完成：现价没有记录（价格来源全部不可用）；其余数据项未入账');
}

# ---------------------------------------------------------------- the derived values (pipeline §4)

sub derived { my ($k, $v, $unit, $note) = @_; return [$k, $v, $unit, '测算', '-', $NOW, $NOW, defined $note ? $note : ''] }
sub derived_nd { my ($k, $unit, $reason) = @_; return [$k, 'n.d.', $unit, '测算', '-', $NOW, $NOW, $reason] }

if ($cl_rows) {
    my @c = map { $_->[1] } @$cl_rows;
    gate_fail('收盘价出现非正值：日线序列不可用，行情未完成，未入账') if grep { $_ <= 0 } @c;
    my @r = logret(\@c);
    for my $k (1, 7, 30, 90) {
        if (@c > $k) { push @rows, derived("ret_${k}d", ($c[-1] / $c[-1 - $k] - 1) * 100, '%', 'inputs: closes') }
        else { push @rows, derived_nd("ret_${k}d", '%', hist_note(scalar @c, $k + 1)) }
    }
    for my $n (20, 55, 200) {
        my $ok = @c >= $n;
        push @rows, derived("high_${n}d", $ok ? max_of(@c[-$n .. -1]) : 'n.d.', 'USD', $ok ? 'inputs: closes' : hist_note(scalar @c, $n));
        push @rows, derived("low_${n}d", $ok ? min_of(@c[-$n .. -1]) : 'n.d.', 'USD', $ok ? 'inputs: closes' : hist_note(scalar @c, $n));
    }
    if (@c >= 90) {
        my @w = @c[-90 .. -1];
        my ($lo, $hi) = (min_of(@w), max_of(@w));
        push @rows, derived('pos_90d', $hi == $lo ? 'n.d.' : ($c[-1] - $lo) / ($hi - $lo), '-',
                            $hi == $lo ? '检索范围内未发现（90 根收盘没有波动）' : 'inputs: closes');
    }
    else { push @rows, derived_nd('pos_90d', '-', hist_note(scalar @c, 90)) }
    if (@r >= 30) { push @rows, derived('vol_30d', pstd(@r[-30 .. -1]) * sqrt(365) * 100, '%', 'inputs: closes') }
    else { push @rows, derived_nd('vol_30d', '%', hist_note(scalar @c, 31)) }
    if (@r >= 90) {
        my @z = @r[-90 .. -1];
        push @rows, derived('z_1d', ($r[-1] - mean(@z)) / pstd(@z), '-', 'inputs: closes');
    }
    else { push @rows, derived_nd('z_1d', '-', hist_note(scalar @c, 91)) }
    my $ath_row = (grep { $_->[0] eq 'ath' } @rows)[0];
    if ($ath_row->[1] ne 'n.d.') {
        push @rows, derived('dd_from_ath', ($c[-1] / $ath_row->[1] - 1) * 100, '%', 'inputs: closes,ath');
    }
    else { push @rows, derived_nd('dd_from_ath', '%', $ath_row->[7]) }
}
else {
    for my $k ('ret_1d', 'ret_7d', 'ret_30d', 'ret_90d', 'high_20d', 'low_20d', 'high_55d', 'low_55d',
               'high_200d', 'low_200d', 'pos_90d', 'vol_30d', 'z_1d', 'dd_from_ath') {
        my $unit = $k =~ /\A(high_|low_|dd_from_ath)/ ? ($k eq 'dd_from_ath' ? '%' : 'USD') : ($k =~ /\A(ret_|vol_30d)/ ? '%' : '-');
        push @rows, derived_nd($k, $unit, $cl_reason);
    }
}

if ($bc_rows) {
    my @b = map { $_->[1] } @$bc_rows;
    gate_fail('BTC 收盘价出现非正值：BTC 日线序列不可用，行情未完成，未入账') if grep { $_ <= 0 } @b;
    for my $k (1, 7, 30, 90) {
        if (@b > $k) { push @rows, derived("btc_ret_${k}d", ($b[-1] / $b[-1 - $k] - 1) * 100, '%', 'inputs: btc_closes') }
        else { push @rows, derived_nd("btc_ret_${k}d", '%', hist_note(scalar @b, $k + 1)) }
    }
    for my $k (30, 90) {
        my $ar = (grep { $_->[0] eq "ret_${k}d" } @rows)[0];
        my $br = (grep { $_->[0] eq "btc_ret_${k}d" } @rows)[0];
        if ($ar->[1] ne 'n.d.' && $br->[1] ne 'n.d.') {
            push @rows, derived("excess_${k}d", $ar->[1] - $br->[1], '%', "inputs: ret_${k}d,btc_ret_${k}d");
        }
        else {
            push @rows, derived_nd("excess_${k}d", '%', $ar->[1] eq 'n.d.' ? $ar->[7] : $br->[7]);
        }
    }
}
else {
    for my $k ('btc_ret_1d', 'btc_ret_7d', 'btc_ret_30d', 'btc_ret_90d') {
        push @rows, derived_nd($k, '%', $bc_reason);
    }
    for my $k (30, 90) {
        my $ar = (grep { $_->[0] eq "ret_${k}d" } @rows)[0];
        push @rows, derived_nd("excess_${k}d", '%', defined $ar && $ar->[1] ne 'n.d.' ? $bc_reason : $ar->[7]);
    }
}

# beta and correlation: the two series aligned by date, the last min(pairs, 90) pairs, at least 60
if ($cl_rows && $bc_rows) {
    my %btc_by_date = map { $_->[0] => $_->[1] } @$bc_rows;
    my (@ax, @bx);
    for my $row (@$cl_rows) {
        if (exists $btc_by_date{ $row->[0] }) { push @ax, $row->[1]; push @bx, $btc_by_date{ $row->[0] } }
    }
    my $pairs = @ax - 1;
    if ($pairs >= 60) {
        my $k = $pairs < 90 ? $pairs : 90;
        my @x = logret(\@ax);
        my @y = logret(\@bx);
        my ($beta, $corr) = beta_corr([@x[-$k .. -1]], [@y[-$k .. -1]]);
        push @rows, derived('beta_90d', $beta, '-', 'inputs: closes,btc_closes');
        push @rows, derived('corr_90d', $corr, '-', 'inputs: closes,btc_closes');
    }
    else {
        push @rows, derived_nd('beta_90d', '-', hist_note(scalar @ax, 61));
        push @rows, derived_nd('corr_90d', '-', hist_note(scalar @ax, 61));
    }
}
else {
    my $reason = $cl_rows ? $bc_reason : $cl_reason;
    push @rows, derived_nd('beta_90d', '-', $reason);
    push @rows, derived_nd('corr_90d', '-', $reason);
}

# ---------------------------------------------------------------- the market's sentiment (pipeline §4)

# The Fear and Greed Index is the whole crypto market's, one reading a UTC day, and much of it is price and
# volume: it is booked for a short-term observation and no valuation reads it. A reading is picked by its
# calendar day and never by its place in the answer, so a day the source skipped leaves 历史不足 instead of
# letting a neighbour's reading stand in for it.
{
    my ($src, $ep) = ('Alternative.me', '/fng/');
    my $note = '全市场情绪（0 极度恐惧到 100 极度贪婪），不是本资产的情绪；输入含价格与成交，与价格类指标不独立；不进估值与评级';
    my $bad_value = '检索范围内未发现（读数不是 0 到 100 的数）';
    my @tried = ([$src, $ep]);
    my $data = $f_fng->{class} eq 'ok' && ref($f_fng->{doc}) eq 'HASH' && ref($f_fng->{doc}{data}) eq 'ARRAY'
             ? $f_fng->{doc}{data} : undef;
    my ($answer, $n, $unplaced) = ($data ? 1 : 0, 0, 0);
    my %by_day;
    if ($data) {
        for my $d (@$data) {
            next unless ref($d) eq 'HASH';
            $n++;
            my $ts = num($d->{timestamp});
            unless (defined $ts && $ts > 0 && $ts == int($ts)) { $unplaced++; next }
            my $v = num($d->{value});
            my $class = defined $d->{value_classification} && !ref($d->{value_classification}) ? $d->{value_classification} : '';
            $by_day{ int($ts / 86_400) } = [$v, $ts, $class, !defined $v || $v < 0 || $v > 100];
        }
    }
    my @days = sort { $b <=> $a } keys %by_day; # newest first
    my $no_answer = !$answer ? $f_fng->{reason}
                  : !@days  ? ($n ? '检索范围内未发现（读数都没有可用的时间）' : '检索范围内未发现（响应无 data）') : '';
    my ($latest, $lday) = @days ? ($by_day{ $days[0] }, $days[0]) : (undef, undef);

    if ($no_answer) { push @rows, nd_row('fear_greed', '点', \@tried, $no_answer) }
    elsif ($latest->[3]) { push @rows, nd_row('fear_greed', '点', \@tried, $bad_value) }
    else { push @rows, row('fear_greed', $latest->[0], '点', $src, $ep, utc_from_epoch($latest->[1]), $note) }

    my $class_reason = $no_answer || $latest->[3] ? ($no_answer || $bad_value)
                     : $latest->[2] eq '' ? '检索范围内未发现（响应无 value_classification）' : '';
    if ($class_reason ne '') { push @rows, nd_row('fear_greed_class', '档', \@tried, $class_reason) }
    else { push @rows, row('fear_greed_class', $latest->[2], '档', $src, $ep, utc_from_epoch($latest->[1]), '提供方的档位原文') }

    # a window that ends at the latest reading: how many of its days have no reading
    my $unplaced_note = "检索范围内未发现（有 $unplaced 个读数没有可用的时间）";

    my ($r7, $r7_reason) = (undef, $no_answer);
    if ($r7_reason eq '' && $unplaced) { $r7_reason = $unplaced_note }
    elsif ($r7_reason eq '' && !exists $by_day{ $lday - 7 }) {
        my $miss = grep { !exists $by_day{ $lday - $_ } } 0 .. 7;
        $r7_reason = "历史不足（现有 $n 个读数，最近 8 天缺 $miss 天）";
    }
    elsif ($r7_reason eq '') {
        my $d = $by_day{ $lday - 7 };
        $d->[3] ? ($r7_reason = $bad_value) : ($r7 = $d);
    }
    if ($r7) { push @rows, row('fear_greed_7d_ago', $r7->[0], '点', $src, $ep, utc_from_epoch($r7->[1]), "inputs: $src 读数里最新一天向前第 7 天") }
    else { push @rows, nd_row('fear_greed_7d_ago', '点', \@tried, $r7_reason) }

    my ($chg, $chg_reason) = (undef, $no_answer);
    $chg_reason = $bad_value if $chg_reason eq '' && $latest && $latest->[3];
    $chg_reason = $r7_reason if $chg_reason eq '' && !$r7;
    if ($chg_reason eq '') { push @rows, derived('fear_greed_chg_7d', $latest->[0] - $r7->[0], '点', 'inputs: fear_greed,fear_greed_7d_ago') }
    else { push @rows, derived_nd('fear_greed_chg_7d', '点', $chg_reason) }

    my ($avg, $avg_reason) = (undef, $no_answer);
    $avg_reason = $unplaced_note if $avg_reason eq '' && $unplaced;
    if ($avg_reason eq '') {
        my ($miss, $bad) = (0, 0);
        for my $d ($lday - 29 .. $lday) {
            if (!exists $by_day{$d}) { $miss++ }
            elsif ($by_day{$d}[3]) { $bad++ }
        }
        if ($bad) { $avg_reason = '检索范围内未发现（最近 30 个读数里有不是 0 到 100 的数）' }
        elsif ($miss) { $avg_reason = "历史不足（现有 $n 个读数，最近 30 天缺 $miss 天）" }
        else { $avg = mean(map { $by_day{$_}[0] } $lday - 29 .. $lday) }
    }
    if (defined $avg) { push @rows, derived('fear_greed_avg_30d', $avg, '点', 'inputs: 恐惧与贪婪读数里最新一天与它之前的 29 天') }
    else { push @rows, derived_nd('fear_greed_avg_30d', '点', $avg_reason) }
}

# ---------------------------------------------------------------- write once, reseal once

table_upsert($run, 'facts.tsv', @rows);
series_store($run, 'closes', @$cl_rows)     if $cl_rows;
series_store($run, 'btc_closes', @$bc_rows) if $bc_rows;
state_set($run, 'market', 'done');
reseal($run);

print "行情完成\n";
for my $r (@rows) {
    next unless $r->[1] eq 'n.d.' && $r->[7] =~ /源不可用/;
    print "n.d. $r->[0]: $r->[7]\n";
}
# Surface the common VVV-class footgun: no Binance pair + CoinGecko 429 → closes cascade.
my ($closes_row) = grep { $_->[0] eq 'closes' } @rows;
if ($closes_row && $closes_row->[1] eq 'n.d.') {
    print "NOTE: closes 不可用（"
        . ($closes_row->[7] // '')
        . "）。区间收益/波动率/beta/结构高低点会成片 n.d.；无 Binance 交易对时只能靠 CoinGecko 日线，遇 429 请稍后重跑 market。\n";
}
my @px_ok = grep { $_->[0] =~ /\Aprice_(binance|coingecko|llama)\z/ && $_->[1] ne 'n.d.' } @rows;
if (@px_ok == 1) {
    print "NOTE: 现价仅单源 $px_ok[0][0]=$px_ok[0][1]；双源交叉校验未覆盖。\n";
}
exit 0;
