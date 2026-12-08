#!/usr/bin/perl
# tests/perl/ledger_judgments.t — the judgments table and the verify-side claims contract in Ledger.pm:
# judgments_append allocates the next two-digit id per kind (t thesis, s signpost, e catalyst) continuing
# after the highest one present, keeps the twelve payload fields, refuses unknown kinds and a kind past
# e99; judgments_set_state rewrites only the 状态 column; claims_pad widens short rows with '-';
# claims_import_verify rewrites the given rows to the ten-column shape and widens the rest; claims_append
# joins the widened shape. Expected values are hand-copied from the column table of docs/design/pipeline.md
# §1. Offline: a temp home, no fetches.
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
my $id = Ledger::create_run($home, "判断表单测", "HYPE");
my $run = "$home/$id";

# ---- judgments_append: one id per kind, independent sequences
my @ids = Ledger::judgments_append($run,
    ['thesis', '-', '排放递减叠加回购', '-', '-', '-', '-', '-', '-', 'c01;fees_30d', '-', '2026-12-09T00:00:00Z']);
ok_('the first thesis gets t01', join(',', @ids) eq 't01');
@ids = Ledger::judgments_append($run,
    ['signpost', 't01', '-', '近 30 天费用', '低于 1 亿', '每月 5 日', '-', '-', '-', 't01', '-', '2026-12-09T00:00:01Z'],
    ['catalyst', '-', '团队解锁', '-', '-', '-', '2027-01-15', 'https://docs.example/u', 'high', '-', '-', '2026-12-09T00:00:02Z']);
ok_('a signpost and a catalyst in one call get s01 and e01', join(',', @ids) eq 's01,e01');
@ids = Ledger::judgments_append($run, ['thesis', '-', '第二条论点', '-', '-', '-', '-', '-', '-', 'c02', '-', '2026-12-09T00:00:03Z']);
ok_('the second thesis continues the t sequence to t02', join(',', @ids) eq 't02');

Ledger::reseal($run);
ok_('the seal verifies after appends and a reseal', Ledger::seal_status($run) eq 'ok');

my $r = row_of($run, 't01');
ok_('a thesis row keeps type word, 论点=-, text, citations, 状态=-, timestamp',
    join('|', @$r) eq 't01|thesis|-|排放递减叠加回购|-|-|-|-|-|-|c01;fees_30d|-|2026-12-09T00:00:00Z');
$r = row_of($run, 's01');
ok_('a signpost row keeps the thesis in 论点 and 引用 and the three cells',
    join('|', @$r) eq 's01|signpost|t01|-|近 30 天费用|低于 1 亿|每月 5 日|-|-|-|t01|-|2026-12-09T00:00:01Z');
$r = row_of($run, 'e01');
ok_('a catalyst row keeps date, source and impact in columns 8-10',
    join('|', @$r) eq 'e01|catalyst|-|团队解锁|-|-|-|2027-01-15|https://docs.example/u|high|-|-|2026-12-09T00:00:02Z');

# the next id continues after the highest one present, whatever wrote the earlier rows
Ledger::write_atomic("$run/judgments.tsv",
    "t09\tthesis\t-\thand\t-\t-\t-\t-\t-\t-\tc01\t-\t2026-12-09T00:00:04Z\n" .
    "e42\tcatalyst\t-\thand\t-\t-\t-\t-\t-\t-\t-\t-\t2026-12-09T00:00:05Z\n");
Ledger::reseal($run);
@ids = Ledger::judgments_append($run, ['thesis', '-', '续一条', '-', '-', '-', '-', '-', '-', '-', '-', '2026-12-09T00:00:06Z'],
                                ['catalyst', '-', '续一条', '-', '-', '-', '-', '-', '-', '-', '-', '2026-12-09T00:00:06Z']);
ok_('appends after a hand-written t09/e42 get t10 and e43', join(',', @ids) eq 't10,e43');

# unknown kind dies, nothing written
my $before = slurp("$run/judgments.tsv");
my $died = 0;
{ local $@; eval { Ledger::judgments_append($run, ['rumour', 'x', '-', '-', '-', '-', '-', '-', '-', '-', '-', 't']) }; $died = 1 if $@; }
ok_('an unknown judgment kind dies', $died);
ok_('the refused append wrote nothing', slurp("$run/judgments.tsv") eq $before);

# two digits per kind: past e99 the append dies instead of emitting a three-digit id
Ledger::write_atomic("$run/judgments.tsv", "e99\tcatalyst\t-\tfull\t-\t-\t-\t-\t-\t-\t-\t-\t2026-12-09T00:00:07Z\n");
Ledger::reseal($run);
$died = 0;
{ local $@; eval { Ledger::judgments_append($run, ['catalyst', '-', '第100条', '-', '-', '-', '-', '-', '-', '-', '-', 't']) }; $died = 1 if $@; }
ok_('appending past e99 dies instead of emitting a three-digit id', $died);

# ---- judgments_set_state rewrites only column 12
Ledger::write_atomic("$run/judgments.tsv",
    "t01\tthesis\t-\t论点一\t-\t-\t-\t-\t-\t-\tc01\t-\t2026-12-09T00:00:08Z\n");
Ledger::reseal($run);
Ledger::judgments_set_state($run, 't01', '已撤回（写错了）');
Ledger::reseal($run);
ok_('the seal verifies after set_state and a reseal', Ledger::seal_status($run) eq 'ok');
ok_('set_state writes 已撤回（原因） into 状态 and keeps every other cell',
    slurp("$run/judgments.tsv") eq "t01\tthesis\t-\t论点一\t-\t-\t-\t-\t-\t-\tc01\t已撤回（写错了）\t2026-12-09T00:00:08Z\n");
$died = 0;
{ local $@; eval { Ledger::judgments_set_state($run, 't99', 'x') }; $died = 1 if $@; }
ok_('set_state on an unknown id dies', $died);

# ---- claims_pad widens short rows, leaves wide rows alone
Ledger::write_atomic("$run/claims.tsv",
    "c01\tinflation\t甲\tsrc-a\t-\t未核验\n" .
    "c02\tunlocks\t乙\tsrc-b\t2027-01\t检索范围内未发现\n");
Ledger::reseal($run);
Ledger::claims_pad($run, 10);
Ledger::reseal($run);
ok_('the seal verifies after claims_pad and a reseal', Ledger::seal_status($run) eq 'ok');
ok_('claims_pad appends four dashes to a six-column row',
    (Ledger::claims_rows($run))[0][9] eq '-' && @{ (Ledger::claims_rows($run))[0] } == 10);
ok_('claims_pad keeps the original five payload cells of a gate row',
    join('|', @{ (Ledger::claims_rows($run))[1] }) eq 'c02|unlocks|乙|src-b|2027-01|检索范围内未发现|-|-|-|-');

# ---- claims_import_verify: rewrites the given rows, widens the rest
Ledger::claims_import_verify($run,
    'c01' => ['已确认', "research:r9346897fdc46391b/c01", 'unchecked', 'attested', '引句未核对']);
Ledger::reseal($run);
ok_('the seal verifies after import and a reseal', Ledger::seal_status($run) eq 'ok');
my @rows = Ledger::claims_rows($run);
ok_('the updated row is id, five payload cells, then the five verdict cells',
    join('|', @{$rows[0]}) eq 'c01|inflation|甲|src-a|-|已确认|research:r9346897fdc46391b/c01|unchecked|attested|引句未核对');
ok_('the untouched row is padded to ten columns',
    join('|', @{$rows[1]}) eq 'c02|unlocks|乙|src-b|2027-01|检索范围内未发现|-|-|-|-');

# ---- claims_append joins the widened shape after a verdict
@ids = Ledger::claims_append($run, ['inflation', '核验之后登记', 'src-c', '-', '未核验']);
ok_('a claim added after the widening gets c03', join(',', @ids) eq 'c03');
@rows = Ledger::claims_rows($run);
ok_('the new claim is born ten columns wide', scalar @{$rows[2]} == 10 && $rows[2][9] eq '-');
ok_('the new claim keeps the six payload cells in front',
    join('|', @{$rows[2]}[0 .. 5]) eq 'c03|inflation|核验之后登记|src-c|-|未核验');

exit($fail ? 1 : 0);
