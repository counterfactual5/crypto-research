#!/usr/bin/perl
# scope_calc.pl <run dir> [--id <coingecko id>] — the scope stage: resolves the asset identity through
# CoinGecko /search and writes the scope rows (ticker, name, coingecko_id, currency, as_of), each with a
# basis, plus the stage state, in one reseal. The identity is selected only when the candidates whose
# symbol equals the ticker are exactly one; with more, exit 3 and list them, with --id the one the human
# named (it must be among them). Exit: 0 ok | 3 gate not met.
use strict;
use warnings;
use JSON::PP ();
use Ledger qw(table_upsert state_set reseal utc_now);
use Fetch qw(fetch_json retry_down);

my $usage = "usage: scope_calc.pl <run dir> [--id <coingecko id>]\n";
my $run = shift @ARGV or die $usage;
my $opt_id = '';
if (@ARGV && $ARGV[0] eq '--id') { shift @ARGV; $opt_id = shift @ARGV // die $usage }
elsif (@ARGV && $ARGV[0] =~ /\A--id=(.+)\z/) { $opt_id = $1; shift @ARGV }
die $usage if @ARGV;
die "scope_calc: $run is not a run directory\n" unless -d $run;

sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }

my $ticker = Ledger::table_get($run, 'scope.tsv', 'ticker');
gate_fail("scope.tsv 还没有 ticker 行，先由 init 写入") unless defined $ticker && $ticker ne '';

my $search = retry_down(sub { fetch_json($run, 'coingecko_search', "https://api.coingecko.com/api/v3/search?query=$ticker") });
if ($search->{class} ne 'ok') {
    gate_fail("无法确认资产身份：CoinGecko /search " . $search->{reason});
}
my $coins = ref($search->{doc}) eq 'HASH' ? $search->{doc}{coins} : undef;
if (!$coins || ref($coins) ne 'ARRAY') {
    gate_fail('无法确认资产身份：检索范围内未发现（响应无 coins）');
}

my $lower = lc $ticker;
my @cand = grep { defined $_->{symbol} && lc($_->{symbol}) eq $lower } @$coins;

my ($id, $name, $basis_id);
if ($opt_id ne '') {
    # the human named one of the candidates; it must be among the symbol matches
    my @match = grep { defined $_->{id} && $_->{id} eq $opt_id } @cand;
    gate_fail("--id $opt_id 不在符号为 $ticker 的候选里，不猜") unless @match == 1;
    ($id, $name) = ($match[0]{id}, $match[0]{name});
    $basis_id = "人工点名 --id $opt_id（CoinGecko /search 候选）";
}
elsif (@cand == 1) {
    ($id, $name) = ($cand[0]{id}, $cand[0]{name});
    $basis_id = 'CoinGecko /search 符号唯一匹配';
}
elsif (@cand == 0) {
    gate_fail("符号 $ticker 没有候选（检索范围内未发现），不猜");
}
else {
    print STDERR "GATE: 符号 $ticker 有 " . scalar(@cand) . " 个候选，不猜；用 scope <运行编号> --id <id> 点名其一：\n";
    for my $c (@cand) { print STDERR "  $c->{id}\t$c->{name}\n" }
    exit 3;
}

my $now = utc_now();
table_upsert($run, 'scope.tsv',
    ['ticker',         $ticker, 'init --asset ' . $ticker],
    ['name',           $name,   "CoinGecko /search 候选名称（id=$id）"],
    ['coingecko_id',   $id,     $basis_id],
    ['currency',       'usd',   '计价口径：美元（SPEC 假设）'],
    ['as_of',          $now,    '范围确认时刻（UTC）'],
);
state_set($run, 'scope', 'done');
reseal($run);
print "范围确认: $ticker = $name (coingecko: $id)\n";
exit 0;
