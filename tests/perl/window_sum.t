#!/usr/bin/perl
# tests/perl/window_sum.t — calendar-window sums refuse thin coverage. Expected values are by hand: a flat
# 100 a day over 30 days sums to 3000; with one day absent 2900; alternating days would sum 1500.
use strict;
use warnings;
use lib "$ENV{CR_ROOT}/scripts/ledger";
use lib "$ENV{CR_ROOT}/scripts/fetch";
use DefiLlama qw(window_sum);

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub series { my (@days) = @_; return { days => \@days, vals => [(100) x @days], reason => '' } }

my ($s) = window_sum(series(1 .. 30), 30);
ok_('a full 30 day window sums', defined $s && $s == 3000);
($s) = window_sum(series(1 .. 14, 16 .. 30), 30);
ok_('29 of 30 days is inside the 95% floor', defined $s && $s == 2900);
my $why;
($s, $why) = window_sum(series(1 .. 9, 11 .. 19, 21 .. 30), 30);
ok_('28 of 30 days is refused', !defined $s && $why =~ /28.*95%/);
($s, $why) = window_sum(series(map { 2 * $_ } 0 .. 24), 30);
ok_('every other day is refused', !defined $s && $why =~ /95%/);
exit($fail ? 1 : 0);
