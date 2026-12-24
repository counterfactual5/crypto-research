package DefiLlama;
# The DefiLlama fetch+parse that more than one stage needs: the current-TVL request that validates a
# slug, and the summary charts' totalDataChart (one [unix seconds, value] point a day). Knows no stage
# and writes no ledger — the callers book the rows; the raw bodies land under <run>/raw under the names
# the caller gives, so the subject's and a peer's responses never overwrite each other.
use strict;
use warnings;
use Exporter qw(import);
use Ledger qw(utc_from_epoch);
use Fetch qw(fetch fetch_json retry_down);
our @EXPORT_OK = qw(tvl_probe chart_points window_sum);

sub num_of { # a JSON scalar -> a number, undef when it is not one
    my ($v) = @_;
    return undef if !defined $v || ref $v || $v eq '';
    return undef unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
    return $v + 0;
}

sub tvl_probe { # <run dir> <slug> <raw name> -> {class => ok|down|not_found, value, endpoint, url, reason}
    # class ok with an undefined value means a 2xx body that is not a number: the reason is empty and
    # the caller words it (the fundamentals stage keeps its own sentence there)
    my ($run, $slug, $name) = @_;
    my $url = "https://api.llama.fi/tvl/$slug";
    my $endpoint = "/tvl/$slug";
    my $f = retry_down(sub { fetch($run, $name, $url) });
    if ($f->{class} ne 'ok') {
        return { class => $f->{class}, value => undef, endpoint => $endpoint, url => $url, reason => $f->{reason} };
    }
    my $body = $f->{body};
    $body =~ s/\A\s+//;
    $body =~ s/\s+\z//;
    return { class => 'ok', value => num_of($body), endpoint => $endpoint, url => $url, reason => '' };
}

sub chart_points { # <run dir> <slug> <dataType> <raw name> -> {class, vals, as_of, endpoint, url, reason}
    # vals holds the daily values of totalDataChart in file order; as_of is the last point's moment.
    # The reasons are the ones the fundamentals stage has always printed — this module is that parser.
    my ($run, $slug, $dt, $name) = @_;
    my $url = "https://api.llama.fi/summary/fees/$slug?dataType=$dt";
    my $endpoint = "/summary/fees/$slug?dataType=$dt";
    my $f = retry_down(sub { fetch_json($run, $name, $url) });
    if ($f->{class} ne 'ok') {
        return { class => $f->{class}, vals => undef, as_of => undef, endpoint => $endpoint, url => $url, reason => $f->{reason} };
    }
    my $doc = $f->{doc};
    my $chart = ref($doc) eq 'HASH' ? $doc->{totalDataChart} : undef;
    if (!$chart || ref($chart) ne 'ARRAY' || !@$chart) {
        return { class => 'not_found', vals => undef, as_of => undef, endpoint => $endpoint, url => $url,
                 reason => '检索范围内未发现（响应无 totalDataChart）' };
    }
    my (@v, @days, $last_ep, $bad);
    for my $p (@$chart) {
        if (ref($p) ne 'ARRAY' || @$p < 2
            || !defined num_of($p->[0]) || !defined num_of($p->[1])) { $bad = 1; last }
        push @v, num_of($p->[1]);
        $last_ep = num_of($p->[0]);
        push @days, int($last_ep / 86_400);
    }
    if ($bad) {
        return { class => 'not_found', vals => undef, as_of => undef, endpoint => $endpoint, url => $url,
                 reason => '检索范围内未发现（totalDataChart 的点不是 [unix 秒, 数值]）' };
    }
    return { class => 'ok', vals => \@v, days => \@days, as_of => utc_from_epoch($last_ep), endpoint => $endpoint, url => $url, reason => '' };
}

sub window_sum { # a window is consecutive UTC days, not just N points
    my ($p, $n) = @_;
    return (undef, $p->{reason}) unless defined $p->{vals};
    my $len = @{ $p->{vals} };
    return (undef, "历史不足（现有 $len 天，需要 $n 天）") if $len < $n;
    my $sum = 0;
    for my $i ($len - $n .. $len - 1) {
        return (undef, "历史不足（最近 $n 天的 UTC 日点不连续或重复）")
            if $i > $len - $n && $p->{days}[$i] != $p->{days}[$i - 1] + 1;
        $sum += $p->{vals}[$i];
    }
    return ($sum, '');
}

1;
