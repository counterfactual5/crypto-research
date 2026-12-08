#!/usr/bin/perl
# tests/perl/ledger_seal.t — what the seal covers and how the tables behave: run.id, question.txt, every root
# table and every series file are each one byte away from tamper; the seal survives a full write cycle; the
# run id is never reused after a directory disappears. Offline: a temp home, no fetches.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }
sub flip_first_byte {
    my ($path) = @_;
    open my $h, '+<', $path or die "flip: $path: $!\n";
    binmode $h;
    my $t = do { local $/; <$h> };
    substr($t, 0, 1) = substr($t, 0, 1) eq 'a' ? 'b' : 'a';
    seek $h, 0, 0;
    print {$h} $t;
    truncate $h, length $t;
    close $h;
    return 1;
}

my $home = tempdir(CLEANUP => 1);
my $id = Ledger::create_run($home, "HYPE 现在能不能买", "HYPE");
my $run = "$home/$id";
ok_('create_run returns an id matching r<NNN>-<yyyymmdd>', $id =~ /\Ar[0-9]{3}-[0-9]{8}\z/);
ok_('run.id holds the id', slurp("$run/run.id") eq "$id\n");
ok_('question.txt holds the question verbatim', slurp("$run/question.txt") eq "HYPE 现在能不能买\n");
ok_('state.tsv opens with scope todo, market todo and fundamentals todo',
    slurp("$run/state.tsv") eq "scope\ttodo\nmarket\ttodo\nfundamentals\ttodo\n");
ok_('scope.tsv opens with the ticker row and a basis', slurp("$run/scope.tsv") =~ /\Aticker\tHYPE\t.+/);
open my $s, '<', "$run/seal" or die; chomp(my $seal = <$s>); close $s;
ok_('the seal is v2:<sha256>', $seal =~ /\Av2:[0-9a-f]{64}\z/);
ok_('seal_status is ok after init', Ledger::seal_status($run) eq 'ok');
ok_('a directory without a seal is none', Ledger::seal_status("$home/empty-dir") eq 'none');

# every sealed file: one changed byte is tamper, and rewriting plus resealing accepts it again
Ledger::facts_upsert($run, ['price_binance', 55, 'USD', 'Binance', '/api/v3/ticker/24hr', '2026-12-08T09:30:00Z', '2026-12-08T09:30:00Z', '']);
Ledger::series_store($run, 'closes', ['2026-12-07', 54.1], ['2026-12-08', 55]);
Ledger::reseal($run);
ok_('seal_status is ok after facts and series writes', Ledger::seal_status($run) eq 'ok');
for my $f ('run.id', 'question.txt', 'state.tsv', 'scope.tsv', 'facts.tsv', 'series/closes.tsv') {
    my $orig = slurp("$run/$f");
    flip_first_byte("$run/$f");
    ok_("one changed byte in $f is tamper", Ledger::seal_status($run) eq 'tamper');
    open my $w, '>', "$run/$f" or die; print {$w} $orig; close $w; # restore the original bytes
    ok_("restoring $f recovers the seal", Ledger::seal_status($run) eq 'ok');
}

# a table the seal never saw, and a table that disappears, are both tamper
open my $h, '>', "$run/claims.tsv" or die; print {$h} "c1\ttest\n"; close $h;
ok_('a newly added unknown table is tamper', Ledger::seal_status($run) eq 'tamper');
unlink "$run/claims.tsv";
ok_('removing it recovers the seal', Ledger::seal_status($run) eq 'ok');
unlink "$run/facts.tsv";
ok_('a deleted table is tamper too', Ledger::seal_status($run) eq 'tamper');
Ledger::facts_upsert($run, ['price_binance', 55, 'USD', 'Binance', '/api/v3/ticker/24hr', '2026-12-08T09:30:00Z', '2026-12-08T09:30:00Z', '']);
Ledger::reseal($run);
ok_('rewriting the table and resealing is ok again', Ledger::seal_status($run) eq 'ok');

# upsert by key: a repeated key replaces its row, a new one is appended
Ledger::facts_upsert($run, ['ret_1d', 1.21, '%', '测算', '-', '2026-12-08T09:30:00Z', '2026-12-08T09:30:00Z', 'inputs: closes']);
Ledger::facts_upsert($run, ['ret_1d', 2.5, '%', '测算', '-', '2026-12-08T09:31:00Z', '2026-12-08T09:31:00Z', 'inputs: closes'],
                     ['ret_7d', 3.5, '%', '测算', '-', '2026-12-08T09:31:00Z', '2026-12-08T09:31:00Z', 'inputs: closes']);
my @rows = Ledger::facts_rows($run);
my @keys = map { $_->[0] } @rows;
ok_('upsert replaces the row of an existing key in place', join(',', @keys) eq 'price_binance,ret_1d,ret_7d');
ok_('the replaced row holds the new value', (grep { $_->[0] eq 'ret_1d' } @rows)[0][1] == 2.5);
ok_('a written series is read back row for row',
    slurp("$run/series/closes.tsv") eq "2026-12-07\t54.1\n2026-12-08\t55\n");

# the run id is never reused, even when a run directory disappears
my $id2 = Ledger::create_run($home, "第二个问题", "HYPE");
ok_('a second run gets the next number', $id2 ne $id && $id2 =~ /\Ar[0-9]{3}-/);
my ($high)  = $id  =~ /\Ar([0-9]{3})-/;
my ($high2) = $id2 =~ /\Ar([0-9]{3})-/;
ok_('numbers only grow', $high2 > $high);
system('rm', '-rf', "$home/$id2") == 0 or die "rm: $!";
my $id3 = Ledger::create_run($home, "第三个问题", "HYPE");
ok_('a removed run directory does not give its number back', $id3 ne $id2);

exit($fail ? 1 : 0);
