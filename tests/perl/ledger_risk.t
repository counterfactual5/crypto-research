#!/usr/bin/perl
# tests/perl/ledger_risk.t — the sources-and-risks contract in Ledger.pm: a fact row that carries a
# value from a named provider puts its endpoint (without the query string) into sources.tsv as a
# first-hand row (published -, retrieved = the fetched date, url -), a 测算 row and an n.d. row put in
# nothing, the same provider and endpoint is not written twice, ids run n01 upwards and continue after
# a hand-written n09, past 99 the append dies without writing; a claim's source goes in as a
# second-hand row with the url only when the source starts with http; risks_write stores the rows as
# given and risks_rows reads them back with the seal intact. Expected values are hand-copied from the
# column table of docs/design/pipeline.md §1. Offline: a temp home, no fetches.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }
sub cell { my ($run, $r, $c) = @_; for my $row (Ledger::sources_rows($run)) { return $row->[$c] if ($row->[0] // '') eq $r } return undef }

my $home = tempdir(CLEANUP => 1);
my $id = Ledger::create_run($home, "风险账本单测", "HYPE");
my $run = "$home/$id";
my $TS = '2026-12-09T01:02:03Z';

# ---- facts: only a valued row from a named provider with an endpoint makes a source row
Ledger::facts_upsert($run,
    ["price", 10, "USD", "测算", "-", $TS, $TS, "inputs: price_binance"],
    ["beta_90d", 1.2, "-", "测算", "/api/v3/coins/hyperliquid/market_chart", $TS, $TS, ""],
    ["market_cap", 1000, "USD", "CoinGecko", "-", $TS, $TS, ""],
    ["tvl", "n.d.", "USD", "DefiLlama", "/tvl/hyperliquid", $TS, $TS, "源不可用（无响应）"]);
my @none = Ledger::sources_rows($run);
ok_('a 测算 row (with or without an endpoint), an endpoint-less row and an n.d. row put no source row in', @none == 0);

Ledger::facts_upsert($run, ["fdv", 1500, "USD", "CoinGecko", "/api/v3/coins/hyperliquid", "2026-11-30T05:06:07Z", $TS, ""]);
my @src = Ledger::sources_rows($run);
ok_('the first valued fact row makes exactly one source row', scalar @src == 1);
ok_('the row is the first-hand tier with the provider and the endpoint and dashes in published/url',
    join('|', @{ $src[0] }) eq 'n01|一手|CoinGecko|/api/v3/coins/hyperliquid|-|2026-11-30|-');
ok_('the retrieval date is the fact\'s fetched_at date, not the day of the call', cell($run, 'n01', 5) eq '2026-11-30');

# the endpoint is stored without its query string, and the same provider and endpoint never twice
Ledger::facts_upsert($run,
    ["p01_market_cap", 500, "USD", "CoinGecko", "/api/v3/coins/markets?vs_currency=usd&ids=peera", $TS, $TS, ""],
    ["p02_market_cap", 900, "USD", "CoinGecko", "/api/v3/coins/markets?vs_currency=usd&ids=peerb", $TS, $TS, ""]);
ok_('the query string is stripped from the endpoint', cell($run, 'n02', 3) eq '/api/v3/coins/markets');
my @two = Ledger::sources_rows($run);
ok_('the same provider and endpoint registers once (two peer ids, one row)', @two == 2);

# a different endpoint gets the next id in registration order
Ledger::facts_upsert($run, ["tvl", 250, "USD", "DefiLlama", "/tvl/hyperliquid", $TS, $TS, ""]);
ok_('the next distinct source continues n01 n02 n03', join(',', map { $_->[0] } Ledger::sources_rows($run)) eq 'n01,n02,n03');
Ledger::reseal($run);
ok_('the seal verifies after the fact-driven appends and a reseal', Ledger::seal_status($run) eq 'ok');

# ---- a hand-written high id: the next append continues after it
Ledger::write_atomic($run . '/sources.tsv',
    "n09\t一手\tBinance\t/api/v3/klines\t-\t2026-12-09\t-\n");
Ledger::reseal($run);
my @ids = Ledger::sources_append($run, ['一手', 'CoinGecko', '/api/v3/simple/price', '-', '2026-12-10', '-']);
ok_('an append after a hand-written n09 gets n10', join(',', @ids) eq 'n10');

# ---- past 99 sources the append dies and writes nothing
my @full = map { sprintf("n%02d\t一手\tP%d\t/ep/%d\t-\t2026-12-09\t-", $_, $_, $_) } 1 .. 99;
Ledger::write_atomic($run . '/sources.tsv', join('', map { "$_\n" } @full));
Ledger::reseal($run);
my $before = slurp($run . '/sources.tsv');
my $died = 0;
{ local $@; eval { Ledger::sources_append($run, ['一手', 'P100', '/ep/100', '-', '2026-12-09', '-']) }; $died = 1 if $@; }
ok_('appending past 99 sources dies instead of emitting a three-digit id', $died);
ok_('the dying append wrote nothing', slurp($run . '/sources.tsv') eq $before);

# ---- claims: the source goes in as second-hand, the url only for a source starting with http
Ledger::write_atomic($run . '/sources.tsv', "n01\t一手\tCoinGecko\t/api/v3/simple/price\t-\t2026-12-09\t-\n");
Ledger::reseal($run);
Ledger::claims_append($run,
    ['inflation', '年化排放约 2.7%', 'https://docs.example/hip', '-', '未核验'],
    ['unlocks', '明年三月解锁三成', '代币经济学文档', '2027-03', '未核验']);
my @rows = Ledger::sources_rows($run);
my ($hip) = grep { ($_->[3] // '') eq 'https://docs.example/hip' } @rows;
my ($doc) = grep { ($_->[3] // '') eq '代币经济学文档' } @rows;
ok_('an http claim source lands as a second-hand row with its url', defined $hip
    && join('|', map { $hip->[$_] // '' } 1, 2, 6) eq '二手|-|https://docs.example/hip');
ok_('a non-http claim source lands as second-hand with the url at -', defined $doc
    && join('|', map { $doc->[$_] // '' } 1, 2, 6) eq '二手|-|-');
ok_('the claim source row dates the retrieval today', defined $hip && $hip->[5] eq substr(Ledger::utc_now(), 0, 10));

Ledger::claims_append($run, ['value_capture', '回购开关', '', '-', '未核验']);
ok_('a claim without a source puts no source row in', scalar(grep { ($_->[3] // '') eq '' } Ledger::sources_rows($run)) == 0);
Ledger::claims_append($run, ['inflation', '检索范围内未发现', '闸门', '-', '检索范围内未发现']); # what the fundamentals gate writes
ok_('a claim the gate wrote is nobody\'s source', scalar(grep { ($_->[3] // '') eq '闸门' } Ledger::sources_rows($run)) == 0);

# the claim rows themselves are untouched by the source bookkeeping
my @claims = Ledger::claims_rows($run);
ok_('the claims keep their ids and cells', join('|', @{ $claims[0] }) eq 'c01|inflation|年化排放约 2.7%|https://docs.example/hip|-|未核验');

# ---- risks_write / risks_rows: the table as the caller worked it out, seal intact
Ledger::risks_write($run,
    ['contracts', '有记录', '发现：审计没过', 'https://docs.example/audit', 'high', 't01', '2026-12-09T00:00:00Z'],
    ['unlocks', '检索范围内未发现', '查过：代币经济学文档、官方公告', '-', '-', '-', '2026-12-09T00:00:01Z'],
    ['correlation', '有记录', '脚本入账：beta_90d=1.2、corr_90d=0.8', 'facts:beta_90d,corr_90d', '-', '-', '2026-12-09T00:00:02Z']);
my @risks = Ledger::risks_rows($run);
ok_('risks_rows reads back the three rows risks_write stored', scalar @risks == 3
    && join('|', @{ $risks[0] }) eq 'contracts|有记录|发现：审计没过|https://docs.example/audit|high|t01|2026-12-09T00:00:00Z'
    && join('|', @{ $risks[2] }) eq 'correlation|有记录|脚本入账：beta_90d=1.2、corr_90d=0.8|facts:beta_90d,corr_90d|-|-|2026-12-09T00:00:02Z');
Ledger::risks_write($run, grep { ($_->[0] // '') ne 'unlocks' } Ledger::risks_rows($run));
ok_('writing the table again without a row drops that row (the caller replaces)', scalar Ledger::risks_rows($run) == 2);
Ledger::reseal($run);
ok_('the seal verifies after the risk writes and one reseal', Ledger::seal_status($run) eq 'ok');

exit($fail ? 1 : 0);
