package MarketMath;
# The market stage's numeric primitives, taken from docs/design/pipeline.md §4: price-ratio returns for the
# ret_* family, log returns with the population standard deviation for volatility, beta, correlation and the
# z-score, and the median of an even count is the mean of the middle two.
use strict;
use warnings;
use Exporter qw(import);
our @EXPORT_OK = qw(median mean pstd logret beta_corr max_of min_of);

sub median {
    my @s = sort { $a <=> $b } @_;
    my $m = scalar @s;
    return undef unless $m;
    return $m % 2 ? $s[($m - 1) / 2] : ($s[$m / 2 - 1] + $s[$m / 2]) / 2;
}

sub mean {
    my $t = 0;
    $t += $_ for @_;
    return $t / @_;
}

sub pstd { # population standard deviation (divide by n)
    my $m = mean(@_);
    my $t = 0;
    $t += ($_ - $m)**2 for @_;
    return sqrt($t / @_);
}

sub logret { # [close, ...] -> [log return, ...], one fewer element
    my ($c) = @_;
    return map { log($c->[$_] / $c->[ ($_) - 1 ]) } 1 .. $#{$c};
}

sub beta_corr { # ([x, ...], [y, ...]) -> (beta of x on y, correlation of x and y)
    my ($x, $y) = @_;
    my ($mx, $my) = (mean(@$x), mean(@$y));
    my $cov = mean(map { $x->[$_] * $y->[$_] } 0 .. $#$x) - $mx * $my;
    my $vx = mean(map { $_ * $_ } @$x) - $mx * $mx;
    my $vy = mean(map { $_ * $_ } @$y) - $my * $my;
    return ($cov / $vy, $cov / sqrt($vx * $vy));
}

sub max_of { my $m = $_[0]; for (@_) { $m = $_ if $_ > $m } return $m }
sub min_of { my $m = $_[0]; for (@_) { $m = $_ if $_ < $m } return $m }

1;
