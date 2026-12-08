#!/usr/bin/perl
# ledger.pl — the command-line front of Ledger.pm for the entry (init, seal check, state read, facts read).
# The stages use Ledger.pm directly. Exits non-zero when the ledger cannot be read; the caller maps that.
use strict;
use warnings;
use Ledger;

my $usage = <<'EOF';
usage: ledger.pl init <home> <question> <ticker>
       ledger.pl seal <run dir>
       ledger.pl state <run dir>
       ledger.pl facts <run dir>
EOF

my $sub = shift @ARGV or die $usage;

if ($sub eq 'init') {
    my ($home, $question, $ticker) = @ARGV;
    die $usage unless defined $home && defined $question && defined $ticker && $home ne '' && $ticker ne '';
    mkdir $home unless -d $home;
    die "ledger: home $home is not a directory\n" unless -d $home;
    print Ledger::create_run($home, $question, $ticker), "\n";
    exit 0;
}

if ($sub eq 'seal') {
    my ($run) = @ARGV;
    die $usage unless defined $run && -d $run;
    print Ledger::seal_status($run), "\n";
    exit 0;
}

if ($sub eq 'state' || $sub eq 'facts') {
    my ($run) = @ARGV;
    die $usage unless defined $run && -d $run;
    my $table = $sub eq 'state' ? 'state.tsv' : 'facts.tsv';
    for my $r (Ledger::read_tsv("$run/$table")) { print join("\t", @$r), "\n" }
    exit 0;
}

die $usage;
