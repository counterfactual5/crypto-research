#!/usr/bin/perl
# tests/perl/ledger_valuation.t — the valuation-side contract in Ledger.pm: judgments_append allocates
# the next two-digit id of the four new kinds (a assumption, b scenario, r ruling, v rating) next to
# t/s/e and continues after the highest one present; peers_append allocates pNN in registration order;
# judgments_set_state carries the supersede text 已被 <id> 取代; unknown kinds and ids past the two
# digits still die; the seal verifies after every append and one reseal. Expected values are
# hand-copied from the column table of docs/design/pipeline.md §1. Offline: a temp home, no fetches.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }
sub row_of { my ($run, $id) = @_; for my $r (Ledger::judgments_rows($run)) { return $r if $r->[0] eq $id } return undef }

my $home = tempdir(CLEANUP => 1);
my $id = Ledger::create_run($home, "估值账本单测", "HYPE");
my $run = "$home/$id";

# ---- one id per kind across all seven, each sequence independent
my @ids = Ledger::judgments_append($run,
    ['thesis', '-', '论点一', '-', '-', '-', '-', '-', '-', 'c01', '-', '2026-12-09T00:00:00Z'],
    ['signpost', 't01', '-', '费用', '低于 1 亿', '月初', '-', '-', '-', 't01', '-', '2026-12-09T00:00:01Z'],
    ['catalyst', '-', '解锁', '-', '-', '-', '2027-01-15', 'src', 'high', '-', '-', '2026-12-09T00:00:02Z'],
    ['assumption', '-', 'supply_12m=80.3（依据：解锁表）', 'supply_12m', '80.3', '-', '-', 'circ_supply', '-', 'circ_supply', '待证据', '2026-12-09T00:00:03Z'],
    ['scenario', '-', 'bear：费用下滑', 'revenue,multiple', '0.8,0.8', '12 个月后', '-', '-', '-', 'tvl', '-', '2026-12-09T00:00:04Z'],
    ['ruling', '-', '目标价跟第 1 法；另一法折价的原因：偏乐观', 'tp_method1,tp_method2', '1', '-', '-', '-', '-', 'tp_method1;tp_method2', '-', '2026-12-09T00:00:05Z'],
    ['rating', '-', '买入（目标空间 900%）；评级口径: 买入 >15% · 增持 5-15% · 中性 -5-5% · 减持 <-5%（较现价的目标空间）', 'upside_base', '900', '12 个月后', '-', 'docs/SPEC.md:77', '-', 'tp_base;price', '草稿，待分析师确认', '2026-12-09T00:00:06Z']);
ok_('the seven kinds get t01 s01 e01 a01 b01 r01 v01', join(',', @ids) eq 't01,s01,e01,a01,b01,r01,v01');

@ids = Ledger::judgments_append($run,
    ['assumption', '-', 'supply_12m=90（依据：新解锁表）', 'supply_12m', '90', '-', '-', 'circ_supply', '-', 'circ_supply', '-', '2026-12-09T00:00:07Z'],
    ['scenario', '-', 'bear：更深下滑', 'revenue,multiple', '0.5,0.5', '12 个月后', '-', '-', '-', 'tvl', '-', '2026-12-09T00:00:08Z'],
    ['ruling', '-', '目标价跟第 2 法；另一法折价的原因：偏保守', 'tp_method1,tp_method2', '2', '-', '-', '-', '-', 'tp_method1;tp_method2', '-', '2026-12-09T00:00:09Z'],
    ['rating', '-', '中性（目标空间 0%）；评级口径: 买入 >15% · 增持 5-15% · 中性 -5-5% · 减持 <-5%（较现价的目标空间）', 'upside_base', '0', '12 个月后', '-', 'docs/SPEC.md:77', '-', 'tp_base;price', '草稿，待分析师确认', '2026-12-09T00:00:10Z']);
ok_('the second of each valuation kind continues a02 b02 r02 v02', join(',', @ids) eq 'a02,b02,r02,v02');

Ledger::reseal($run);
ok_('the seal verifies after the appends and one reseal', Ledger::seal_status($run) eq 'ok');

my $r = row_of($run, 'a01');
ok_('an assumption row keeps the key/value cells and the evidence in 来源 and 引用',
    join('|', @$r) eq 'a01|assumption|-|supply_12m=80.3（依据：解锁表）|supply_12m|80.3|-|-|circ_supply|-|circ_supply|待证据|2026-12-09T00:00:03Z');
$r = row_of($run, 'b01');
ok_('a scenario row keeps name:text, revenue,multiple and 12 个月后',
    join('|', @$r) eq 'b01|scenario|-|bear：费用下滑|revenue,multiple|0.8,0.8|12 个月后|-|-|-|tvl|-|2026-12-09T00:00:04Z');
$r = row_of($run, 'r01');
ok_('a ruling row keeps the follow number and the two method keys',
    join('|', @$r) eq 'r01|ruling|-|目标价跟第 1 法；另一法折价的原因：偏乐观|tp_method1,tp_method2|1|-|-|-|-|tp_method1;tp_method2|-|2026-12-09T00:00:05Z');
$r = row_of($run, 'v01');
ok_('a rating row keeps the band text, upside and the SPEC citation',
    join('|', @$r) eq 'v01|rating|-|买入（目标空间 900%）；评级口径: 买入 >15% · 增持 5-15% · 中性 -5-5% · 减持 <-5%（较现价的目标空间）|upside_base|900|12 个月后|-|docs/SPEC.md:77|-|tp_base;price|草稿，待分析师确认|2026-12-09T00:00:06Z');

# the next id continues after the highest one present, whatever wrote the earlier rows
Ledger::write_atomic("$run/judgments.tsv",
    "b09\tscenario\t-\thand\t-\t-\t-\t-\t-\t-\t-\t-\t2026-12-09T00:00:11Z\n" .
    "v42\trating\t-\thand\t-\t-\t-\t-\t-\t-\t-\t-\t2026-12-09T00:00:12Z\n");
Ledger::reseal($run);
@ids = Ledger::judgments_append($run, ['scenario', '-', '续', 'revenue,multiple', '1,1', '12 个月后', '-', '-', '-', '-', '-', '2026-12-09T00:00:13Z'],
                                ['rating', '-', '续', 'upside_base', '0', '12 个月后', '-', 'docs/SPEC.md:77', '-', 'tp_base;price', '草稿，待分析师确认', '2026-12-09T00:00:13Z']);
ok_('appends after a hand-written b09/v42 get b10 and v43', join(',', @ids) eq 'b10,v43');

# unknown kind still dies, nothing written
my $before = slurp("$run/judgments.tsv");
my $died = 0;
{ local $@; eval { Ledger::judgments_append($run, ['rumour', 'x', '-', '-', '-', '-', '-', '-', '-', '-', '-', 't']) }; $died = 1 if $@; }
ok_('an unknown judgment kind still dies', $died);

# two digits per kind: past v99 the append dies
Ledger::write_atomic("$run/judgments.tsv", "v99\trating\t-\tfull\t-\t-\t-\t-\t-\t-\t-\t-\t2026-12-09T00:00:14Z\n");
Ledger::reseal($run);
$died = 0;
{ local $@; eval { Ledger::judgments_append($run, ['rating', '-', '第100条', 'upside_base', '0', '12 个月后', '-', '-', '-', '-', '-', 't']) }; $died = 1 if $@; }
ok_('appending past v99 dies instead of emitting a three-digit id', $died);

# ---- the supersede: judgments_set_state writes 已被 <id> 取代 into the 状态 column only
Ledger::write_atomic("$run/judgments.tsv",
    "a01\tassumption\t-\tsupply_12m=80.3（依据：解锁表）\tsupply_12m\t80.3\t-\t-\tcirc_supply\t-\tcirc_supply\t-\t2026-12-09T00:00:15Z\n" .
    "a02\tassumption\t-\tsupply_12m=90（依据：新解锁表）\tsupply_12m\t90\t-\t-\tcirc_supply\t-\tcirc_supply\t-\t2026-12-09T00:00:16Z\n");
Ledger::reseal($run);
Ledger::judgments_set_state($run, 'a01', '已被 a02 取代');
Ledger::reseal($run);
ok_('the seal verifies after the supersede and a reseal', Ledger::seal_status($run) eq 'ok');
ok_('the superseded row names its successor and keeps every other cell',
    slurp("$run/judgments.tsv") eq "a01\tassumption\t-\tsupply_12m=80.3（依据：解锁表）\tsupply_12m\t80.3\t-\t-\tcirc_supply\t-\tcirc_supply\t已被 a02 取代\t2026-12-09T00:00:15Z\n" .
        "a02\tassumption\t-\tsupply_12m=90（依据：新解锁表）\tsupply_12m\t90\t-\t-\tcirc_supply\t-\tcirc_supply\t-\t2026-12-09T00:00:16Z\n");

# ---- peers_append: pNN in registration order, three columns of payload, append-only
@ids = Ledger::peers_append($run, ['peera', 'peer-a', '同赛道：永续合约 DEX'],
                            ['peerc', 'peer-c', '同赛道：永续合约 DEX']);
ok_('the first two peers get p01 and p02', join(',', @ids) eq 'p01,p02');
@ids = Ledger::peers_append($run, ['peerd', 'peer-d', '同赛道：永续合约 DEX']);
ok_('the third peer continues to p03', join(',', @ids) eq 'p03');
Ledger::reseal($run);
ok_('the seal verifies after peers_append and a reseal', Ledger::seal_status($run) eq 'ok');
my @peers = Ledger::peers_rows($run);
ok_('peers_rows holds the three rows in registration order with the basis',
    join('|', @{ $peers[0] }) eq 'p01|peera|peer-a|同赛道：永续合约 DEX'
    && join('|', @{ $peers[2] }) eq 'p03|peerd|peer-d|同赛道：永续合约 DEX');

# continuing after a hand-written high id
Ledger::write_atomic("$run/peers.tsv",
    "p01\tpeera\tpeer-a\tbasis\np09\tpeery\tpeer-y\tbasis\n");
Ledger::reseal($run);
@ids = Ledger::peers_append($run, ['peerz', 'peer-z', 'basis']);
ok_('a peer appended after a hand-written p09 gets p10', join(',', @ids) eq 'p10');

# two digits: past p99 the append dies
Ledger::write_atomic("$run/peers.tsv", "p99\tpeerq\tpeer-q\tbasis\n");
Ledger::reseal($run);
$died = 0;
{ local $@; eval { Ledger::peers_append($run, ['peerr', 'peer-r', 'basis']) }; $died = 1 if $@; }
ok_('appending past p99 dies instead of emitting a three-digit id', $died);

exit($fail ? 1 : 0);
