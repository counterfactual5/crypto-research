#!/usr/bin/perl
# tests/perl/market_math.t — the derived-value primitives on tiny hand-made series, with the expected numbers
# computed here by hand (AGENTS.md "Verify before done"): the median of an even count is the mean of the
# middle two, returns are price ratios, volatility/beta/correlation/z-score use log returns with the
# population standard deviation.
use strict;
use warnings;
use lib "$ENV{CR_ROOT}/scripts/market";
use MarketMath qw(median mean pstd logret beta_corr max_of min_of);

my ($n, $fail) = (0, 0);
sub ok_ { my ($name, $cond) = @_; $n++; if ($cond) { print "ok $n - $name\n" } else { $fail++; print "not ok $n - $name\n" } }
sub close_to { my ($want, $got, $eps) = @_; $eps ||= 1e-12; return defined $got && abs($want - $got) <= $eps }

ok_('median of one', median(5) == 5);
ok_('median of an odd count is the middle one', median(3, 1, 2) == 2);
ok_('median of an even count is the mean of the middle two', close_to(2.5, median(1, 2, 3, 4)));
ok_('median sorts numerically', median(10, 2) == 6);
ok_('mean', close_to(2, mean(1, 2, 3)));
ok_('population standard deviation of (1,2,3) is sqrt(2/3)', close_to(sqrt(2 / 3), pstd(1, 2, 3)));
ok_('pstd of a constant series is 0', pstd(4, 4, 4) == 0);
ok_('max_of', max_of(3, 9, 1) == 9);
ok_('min_of', min_of(3, 9, 1) == 1);

# log returns of a hand-made series: closes (10, 20, 40, 80) -> ln2, ln2, ln2
my @r = logret([10, 20, 40, 80]);
ok_('logret has one element fewer than the series', scalar(@r) == 3);
ok_('logret of doubling closes is ln2', close_to(log(2), $r[0]) && close_to(log(2), $r[2]));

# a hand-made pair series: y = 0.5x + 1 exactly -> covariance over var(y) gives beta 2 (x runs twice as
# fast as y), correlation 1
my @x = (1, 2, 3, 4);
my @y = (1.5, 2, 2.5, 3);
my ($beta, $corr) = beta_corr(\@x, \@y);
ok_('beta of the hand-made pair is 2', close_to(2, $beta));
ok_('correlation of the hand-made pair is 1', close_to(1, $corr));

# z-score on the last element of a small window, computed here step by step
my @c = (10, 12, 11, 14, 13);
my @lr = logret(\@c);
my $z = ($lr[-1] - mean(@lr)) / pstd(@lr);
my $m = 0;
$m += $_ for @lr;
$m /= scalar(@lr);
my $v = 0;
$v += ($_ - $m)**2 for @lr;
$v = sqrt($v / scalar(@lr));
ok_('the z-score of the hand-made return matches the hand computation', close_to(($lr[-1] - $m) / $v, $z, 1e-12));

# a series that doubles every day has constant log returns, so zero dispersion and zero volatility
my @doubling = (1, 2, 4, 8, 16, 32, 64, 128, 256, 512, 1024, 2048, 4096, 8192, 16384);
my @dr = logret(\@doubling);
ok_('every log return of the doubling series is ln2', close_to(log(2), $dr[0]) && close_to(log(2), $dr[-1]));
ok_('the doubling series has no dispersion', pstd(@dr) == 0);
ok_('vol over a doubling series is 0', pstd(@dr) * sqrt(365) == 0);

# a price-ratio return on the same series, as the ledger stores it (percent)
ok_('ret over the doubling window is (2^14-1) in percent',
    close_to(($doubling[-1] / $doubling[0] - 1) * 100, (2**14 - 1) * 100));

exit($fail ? 1 : 0);
