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

sub window_sum { # -> (sum|undef, why, note_tail); daily series may omit isolated zero-activity days
    my ($p, $n) = @_;
    return (undef, $p->{reason}, '') unless defined $p->{vals};
    my $len = @{ $p->{vals} };
    my $days = $p->{days} or return (undef, '检索范围内未发现（totalDataChart 无点）', '');
    return (undef, '检索范围内未发现（totalDataChart 无点）', '') if $len == 0 || scalar(@$days) != $len;
    my $end_day = $days->[-1];
    my $span = $end_day - $days->[0] + 1; # calendar days from first observation to latest, inclusive
    return (undef, "历史不足（现有 $span 天，需要 $n 天）", '') if $span < $n || $span <= 0;
    my $win_start = $end_day - $n + 1;
    my $idx = 0;
    $idx++ while $idx < $len && $days->[$idx] < $win_start;
    return (undef, "历史不足（最近 $n 个自然日内无日点）", '') if $idx >= $len;
    return (undef, "历史不足（最近 $n 天窗口起点侧缺口超过 2 天，非连续日度序列）", '')
        if $days->[$idx] - $win_start > 2;
    for my $i ($idx + 1 .. $len - 1) {
        my $gap = $days->[$i] - $days->[$i - 1];
        return (undef, "历史不足（最近 $n 天窗口内 UTC 日点重复或倒序）", '') if $gap <= 0;
        return (undef, "历史不足（最近 $n 天窗口内相邻 UTC 日点间隔 ${gap} 天，超过 2 天，非连续日度序列）", '')
            if $gap > 2;
    }
    my $sum = 0;
    $sum += $p->{vals}[$_] for $idx .. $len - 1;
    my $cnt = $len - $idx;
    # the sum is annualised as if all n days were there, so absent days count as zero: cap them at 5%
    return (undef, "历史不足（最近 $n 天只有 $cnt 天有记录，覆盖不足 95%）", '') if $cnt * 100 < $n * 95;
    my $tail = $cnt == $n
        ? "末尾 $n 天之和"
        : "最近 $n 个自然日区间求和（$cnt/$n 天有记录，未补缺失日 0 值）";
    return ($sum, '', $tail);
}

1;
