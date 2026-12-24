#!/usr/bin/perl
# tests/perl/window_sum.t — calendar-window sums refuse thin coverage. Expected values are by hand: a flat
# 100 a day over 30 days sums to 3000; with one day absent 2900; alternating days would sum 1500.
# 365-day hand sums (with pre-window day 0 so first-observation span is 366 and 365 respectively):
# days 1..99 and 102..365 are 99 + 264 = 363 days -> 36300 (2 consecutive absent days inside 5% budget);
# in-window days 4..365 are 362 days -> 36200 (3-day start gap also inside 5%).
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
($s, $why) = window_sum(series(1 .. 99, 102 .. 365), 365);
ok_('two consecutive missing days inside a 365-day window (363/365 = 99.45%) still sum', defined $s && $s == 36300);
($s, $why) = window_sum(series(0, 4 .. 365), 365);
ok_('a 3-day start gap in a 365-day window (362/365 = 99.18%) still sums under the 95% budget', defined $s && $s == 36200);
($s, $why) = window_sum(series(1 .. 13, 17 .. 30), 30);
ok_('three missing days in a 30-day window (27/30 = 90%) are refused by the 95% floor', !defined $s && $why =~ /27.*95%/);
# weekly buckets at days 0,7,...,364 (52+1 = 53 points, span 364-0+1 = 365 days -> 53/365 = 14.5% coverage)
($s, $why) = window_sum(series(map { 7 * $_ } 0 .. 52), 365);
ok_('weekly aggregation buckets (~14% daily coverage) are still refused by the 95% floor', !defined $s && $why =~ /53.*95%/);
my @dup_days = (1 .. 14, 14, 15 .. 30);
($s, $why) = window_sum({ days => \@dup_days, vals => [(100) x scalar(@dup_days)], reason => '' }, 30);
ok_('duplicate UTC day timestamps are still refused', !defined $s && $why =~ /重复或倒序/);
exit($fail ? 1 : 0);
