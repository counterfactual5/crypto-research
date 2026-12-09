#!/usr/bin/perl
# tests/perl/ledger_report.t — the report-stage contract in Ledger.pm: narrative_set writes one row per
# chapter (1-7) into narrative.tsv, the last write of a chapter replaces that chapter's row in place and
# leaves the others alone, a chapter outside 1-7, an empty text or one with a tab or newline dies without
# writing; an execution card lands as a judgments.tsv row with the thirteen columns (the id prepended to
# the twelve the caller gave), its ids run x01 upwards per kind, a hand-written x09 makes the next append
# x10, past 99 of a kind the append dies without writing, the other kinds' numbering is untouched by
# execution cards, judgments_set_state marks the superseded card's row, and the seal verifies after all
# the writes. Expected values are hand-copied from the column table and the execution-card row shape of
# docs/design/pipeline.md §1. Offline: a temp home, no fetches.
use strict;
use warnings;
use File::Temp qw(tempdir);
use lib "$ENV{CR_ROOT}/scripts/ledger";
use Ledger;

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub slurp { my ($p) = @_; open my $h, '<', $p or return undef; local $/; my $t = <$h>; close $h; return $t }
sub dies { my ($code) = @_; my $died = 0; { local $@; eval { $code->() }; $died = 1 if $@; } return $died }

my $home = tempdir(CLEANUP => 1);
my $id = Ledger::create_run($home, "报告账本单测", "HYPE");
my $run = "$home/$id";
my $TS = '2026-12-09T01:02:03Z';

# ---- narrative_set: one row per chapter, the last write of a chapter replaces it in place
Ledger::narrative_set($run, 1, "第一章的原文", $TS);
Ledger::narrative_set($run, 2, "第二章的原文", $TS);
my @rows = Ledger::narrative_rows($run);
ok_('two chapters make two rows', scalar @rows == 2);
ok_('each row is 章、文字、登记时间 with the registered cells', join('|', @{ $rows[0] }) eq "1|第一章的原文|$TS"
    && join('|', @{ $rows[1] }) eq "2|第二章的原文|$TS");

Ledger::narrative_set($run, 1, "第一章的改写", $TS);
my @again = Ledger::narrative_rows($run);
ok_('rewriting a chapter keeps one row per chapter', scalar @again == 2);
ok_('the rewritten chapter carries the last text', join('|', @{ $again[0] }) eq "1|第一章的改写|$TS");
ok_('the other chapter is untouched', join('|', @{ $again[1] }) eq "2|第二章的原文|$TS");

# ---- narrative_set's own guards die and write nothing
my $before_narr = slurp("$run/narrative.tsv");
ok_('chapter 0 dies', dies(sub { Ledger::narrative_set($run, 0, "没有第 0 章", $TS) }));
ok_('chapter 8 dies (the script renders it)', dies(sub { Ledger::narrative_set($run, 8, "第 8 章", $TS) }));
ok_('an empty text dies', dies(sub { Ledger::narrative_set($run, 3, "", $TS) }));
ok_('a tab in the text dies', dies(sub { Ledger::narrative_set($run, 3, "a\tb", $TS) }));
ok_('a newline in the text dies', dies(sub { Ledger::narrative_set($run, 3, "a\nb", $TS) }));
ok_('the dying narrative_set wrote nothing', slurp("$run/narrative.tsv") eq $before_narr);

# ---- an execution card: the thirteen columns, the id prepended to the twelve given
Ledger::judgments_append($run,
    ['thesis', '-', '论点一', '-', '-', '-', '-', '-', '-', 'c01', '-', $TS],
    ['signpost', 't01', '-', '费用', '低于 1 亿', '月初', '-', '-', '-', 't01', '-', $TS]);
Ledger::judgments_append($run,
    ['execution', 't01', '入场 50-52；证伪位 45；再评估 e01', '50-52', '45', '-', '-', '-', '-', 'low_55d;s01;e01', '-', $TS]);
my @j = Ledger::judgments_rows($run);
my ($card) = grep { ($_->[0] // '') eq 'x01' } @j;
ok_('the first execution card gets x01', defined $card);
ok_('the card row is the thirteen columns as registered', defined $card
    && join('|', @{ $card }) eq "x01|execution|t01|入场 50-52；证伪位 45；再评估 e01|50-52|45|-|-|-|-|low_55d;s01;e01|-|$TS");

# ---- the other kinds keep their own numbering, execution cards do not disturb it
Ledger::judgments_append($run, ['execution', 't01', '入场 51-53；证伪位 47；再评估 e01', '51-53', '47', '-', '-', '-', '-', 's01;e01', '-', $TS]);
Ledger::judgments_append($run, ['thesis', '-', '论点二', '-', '-', '-', '-', '-', '-', 'c01', '-', $TS]);
my @ids = map { $_->[0] } Ledger::judgments_rows($run);
ok_('a second card is x02 and the new thesis is t02, each kind counting its own', join(',', @ids)
    eq 't01,s01,x01,x02,t02');
ok_('the execution prefix never leaks into the thesis ids', scalar(grep { /\At\d\d\z/ } @ids) == 2
    && scalar(grep { /\Ax\d\d\z/ } @ids) == 2);

# ---- a hand-written high id: the next append continues after it
Ledger::write_atomic($run . '/judgments.tsv',
    join('', map { join("\t", @$_) . "\n" } grep { ($_->[0] // '') !~ /\Ax\d\d\z/ } Ledger::judgments_rows($run))
    . "x09\texecution\tt01\t入场 9；证伪位 9；再评估 e01\t9\t9\t-\t-\t-\t-\tk\t-\t$TS\n");
Ledger::reseal($run);
my @after09 = Ledger::judgments_append($run, ['execution', 't01', '入场 10；证伪位 10；再评估 e01', '10', '10', '-', '-', '-', '-', 'k', '-', $TS]);
ok_('an append after a hand-written x09 gets x10', join(',', @after09) eq 'x10');

# ---- the superseding caller: judgments_set_state marks the old card's row, the row stays
Ledger::judgments_set_state($run, 'x09', '已被 x10 取代');
my ($old) = grep { ($_->[0] // '') eq 'x09' } Ledger::judgments_rows($run);
my ($new) = grep { ($_->[0] // '') eq 'x10' } Ledger::judgments_rows($run);
ok_('the superseded card\'s row stays in the table with its state set', defined $old
    && ($old->[11] // '') eq '已被 x10 取代');
ok_('the new card\'s state is untouched', defined $new && ($new->[11] // '') eq '-');

# ---- past 99 of a kind the append dies and writes nothing
my @full = map { sprintf("x%02d\texecution\tt01\t入场 %d；证伪位 1；再评估 e01\t%d\t1\t-\t-\t-\t-\tk\t-\t%s", $_, $_, $_, $TS) } 1 .. 99;
Ledger::write_atomic($run . '/judgments.tsv', join('', map { "$_\n" } @full));
Ledger::reseal($run);
my $before_x = slurp("$run/judgments.tsv");
ok_('appending past 99 execution cards dies instead of a three-digit id',
    dies(sub { Ledger::judgments_append($run, ['execution', 't01', '入场 100；证伪位 1；再评估 e01', '100', '1', '-', '-', '-', '-', 'k', '-', $TS]) }));
ok_('the dying execution append wrote nothing', slurp("$run/judgments.tsv") eq $before_x);

# ---- the seal verifies after every write above
Ledger::reseal($run);
ok_('the seal verifies after the narrative and execution writes', Ledger::seal_status($run) eq 'ok');

exit($fail ? 1 : 0);
