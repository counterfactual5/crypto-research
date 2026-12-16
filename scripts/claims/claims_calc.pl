#!/usr/bin/perl
# claims_calc.pl <run dir> add --topic <t> --text <x> --source <s> [--date <d>] [--note <n>]
#                  | claims_calc.pl <run dir> list
# Appends one claim row (id, topic, text, source, date, 未核验) through the ledger and reseals once;
# list prints the table. The entry validates the arguments; these guards repeat the contract for
# direct callers. Exit: 0 ok | 1 refused | 2 usage.
use strict;
use warnings;
use Ledger qw(claims_rows claims_append reseal);

my $usage = <<'EOF';
usage: claims_calc.pl <run dir> add --topic <inflation|unlocks|value_capture|buyback_execution|event_approval|event_execution|event_impact> --text "<主张>" --source "<来源>" [--date <YYYY-MM 或 YYYY-MM-DD>] [--note "<备注>"]
       claims_calc.pl <run dir> list
EOF

my $run = shift @ARGV or die $usage;
die "claims_calc: $run is not a run directory\n" unless -d $run;
my $action = shift @ARGV // die $usage;

sub usage_die { print STDERR "error: $_[0]" if @_; print STDERR $usage; exit 2 }
sub refuse { print STDERR "REFUSED: $_[0]\n"; exit 1 }
sub has_break { # a tab or a newline cannot enter a TSV cell
    return $_[0] =~ /\t/ || $_[0] =~ /\n/;
}

if ($action eq 'list') {
    usage_die() if @ARGV;
    for my $r (claims_rows($run)) { print join("\t", @$r), "\n" }
    exit 0;
}

usage_die() unless $action eq 'add';
my ($topic, $text, $source, $date, $note) = ('', '', '', '', '');
while (@ARGV) {
    my $a = shift @ARGV;
    if    ($a eq '--topic')  { $topic  = shift @ARGV // usage_die() }
    elsif ($a eq '--text')   { $text   = shift @ARGV // usage_die() }
    elsif ($a eq '--source') { $source = shift @ARGV // usage_die() }
    elsif ($a eq '--date')   { $date   = shift @ARGV // usage_die() }
    elsif ($a eq '--note')   { $note   = shift @ARGV // usage_die() }
    else { usage_die() }
}

usage_die("unknown claim topic: $topic\n")
    unless $topic =~ /\A(?:inflation|unlocks|value_capture|buyback_execution|event_approval|event_execution|event_impact)\z/;
refuse('主张文本为空或带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
refuse('主张缺来源或来源带制表符/换行，拒绝登记') if $source eq '' || has_break($source);
refuse('备注带制表符或换行，拒绝登记') if has_break($note);
# 检索范围内未发现 means no unlock schedule was found — inventing a month would be worse than "-"
refuse('解锁主张缺月份：加 --date <YYYY-MM 或 YYYY-MM-DD>')
    if $topic eq 'unlocks' && $date eq '' && $text ne '检索范围内未发现';
usage_die("date is neither YYYY-MM nor YYYY-MM-DD: $date\n")
    if $date ne '' && $date !~ /\A[0-9]{4}-[0-9]{2}(-[0-9]{2})?\z/;

my $text_cell = $text;
$text_cell .= "（备注：$note）" if $note ne '';
my ($id) = claims_append($run, [$topic, $text_cell, $source, $date ne '' ? $date : '-', '未核验']);
reseal($run);
print "$id\n";
exit 0;
