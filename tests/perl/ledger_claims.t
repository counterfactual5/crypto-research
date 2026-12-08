#!/usr/bin/perl
# tests/perl/ledger_claims.t — the claims table contract in Ledger.pm: create_run seeds the fundamentals
# state row, claims_append allocates the next two-digit id (c01...) after the highest one present, keeps
# the five payload fields, caps at c99 instead of emitting a three-digit id, and the seal survives the
# appends plus a reseal. Offline: a temp home, no fetches.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }

my $home = tempdir(CLEANUP => 1);
my $id = Ledger::create_run($home, "HYPE 的基本面", "HYPE");
my $run = "$home/$id";
ok_('create_run seeds the fundamentals state row as todo',
    slurp("$run/state.tsv") eq "scope\ttodo\nmarket\ttodo\nfundamentals\ttodo\n");

my @ids = Ledger::claims_append($run, ['inflation', '第一条', 'https://docs.example/a', '-', '未核验']);
ok_('the first claim gets c01', join(',', @ids) eq 'c01');
@ids = Ledger::claims_append($run, ['unlocks', '第二条', 'docs/b.md', '2027-01', '未核验']);
ok_('the next claim gets c02', join(',', @ids) eq 'c02');
@ids = Ledger::claims_append($run, ['value_capture', '第三条', 'docs/c.md', '-', '未核验'],
                             ['value_capture', '第四条', 'docs/d.md', '-', '未核验']);
ok_('two appends in one call get c03 and c04', join(',', @ids) eq 'c03,c04');

Ledger::reseal($run);
ok_('the seal verifies after appends and a reseal', Ledger::seal_status($run) eq 'ok');
my @rows = Ledger::claims_rows($run);
ok_('claims_rows returns every appended row in order',
    scalar(@rows) == 4 && $rows[0][0] eq 'c01' && $rows[3][0] eq 'c04');
ok_('each row keeps its five payload fields after the id',
    join('|', @{$rows[1]}) eq 'c02|unlocks|第二条|docs/b.md|2027-01|未核验');

# the next id continues after the highest one present, whatever wrote the earlier rows
Ledger::write_atomic("$run/claims.tsv", "c09\tinflation\thand\twritten\t-\t未核验\n");
Ledger::reseal($run);
my @ids2 = Ledger::claims_append($run, ['inflation', '续一条', 'docs/e.md', '-', '未核验']);
ok_('an append after a hand-written c09 gets c10', join(',', @ids2) eq 'c10');

# the id is two digits: past c99 the append refuses instead of emitting c100
Ledger::write_atomic("$run/claims.tsv", "c99\tinflation\tfull\ttable\t-\t未核验\n");
Ledger::reseal($run);
my $died = 0;
{
    local $@;
    eval { Ledger::claims_append($run, ['inflation', '第100条', 'docs/f.md', '-', '未核验']) };
    $died = 1 if $@;
}
ok_('appending past c99 dies instead of emitting a three-digit id', $died);
ok_('the refused append wrote nothing', slurp("$run/claims.tsv") eq "c99\tinflation\tfull\ttable\t-\t未核验\n");

exit($fail ? 1 : 0);
