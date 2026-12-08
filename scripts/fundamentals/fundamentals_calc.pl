#!/usr/bin/perl
# fundamentals_calc.pl <run dir> [--llama <slug> --basis <basis>] — the script part of the fundamentals
# stage: registers the DefiLlama slug (validated by the current-TVL request), books tvl, fees and revenue
# from the summary charts, and derives non_circulating from the supply rows the market stage booked.
# fundamentals_calc.pl <run dir> --done — the completion gate: writes 检索范围内未发现 for every topic
# without a claim, checks that every item of docs/design/pipeline.md §5 is covered, marks the stage done.
# One write pass, one reseal per command. Exit: 0 ok | 3 gate not met.
use strict;
use warnings;
use JSON::PP ();
use Ledger qw(table_get table_upsert state_get state_set facts_rows claims_rows claims_append write_atomic reseal utc_now utc_from_epoch);
use Fetch qw(fetch fetch_json);

my $usage = "usage: fundamentals_calc.pl <run dir> [--llama <slug> --basis <basis>]\n"
          . "       fundamentals_calc.pl <run dir> --done\n";
my $run = shift @ARGV or die $usage;
die "fundamentals_calc: $run is not a run directory\n" unless -d $run;

my $NOW = utc_now();

sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }

sub num_of { # a JSON scalar -> a number, undef when it is not one
    my ($v) = @_;
    return undef if !defined $v || ref $v || $v eq '';
    return undef unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
    return $v + 0;
}

sub fact_row { # <key> -> the first facts row with that key, undef when absent
    my ($key) = @_;
    for my $r (facts_rows($run)) { return $r if defined $r->[0] && $r->[0] eq $key }
    return undef;
}

# ---------------------------------------------------------------- options

my ($opt_llama, $opt_basis, $opt_done) = ('', '', 0);
while (@ARGV) {
    my $a = shift @ARGV;
    if    ($a eq '--llama')  { $opt_llama = shift @ARGV // die $usage }
    elsif ($a =~ /\A--llama=(.+)\z/) { $opt_llama = $1 }
    elsif ($a eq '--basis')  { $opt_basis = shift @ARGV // die $usage }
    elsif ($a =~ /\A--basis=(.+)\z/) { $opt_basis = $1 }
    elsif ($a eq '--done')   { $opt_done = 1 }
    else { die $usage }
}
die $usage if $opt_done && ($opt_llama ne '' || $opt_basis ne '');
die "fundamentals_calc: --llama needs --basis\n" if $opt_llama ne '' && $opt_basis eq '';

# ---------------------------------------------------------------- the completion gate

if ($opt_done) {
    my $st = state_get($run, 'fundamentals');
    gate_fail('基本面脚本部分还没做：先执行 fundamentals <运行编号>（next 会给出命令），再 --done')
        unless defined $st && ($st eq 'script' || $st eq 'done');

    # every item of pipeline §5 is a value or an n.d. with a reason
    my @need = qw(circ_supply total_supply max_supply tvl fees_30d fees_1y revenue_30d revenue_1y non_circulating);
    my @missing;
    for my $k (@need) {
        my $r = fact_row($k);
        push @missing, $k if !$r || ($r->[1] eq 'n.d.' && $r->[7] eq '');
    }
    gate_fail('基本面未完成：这些项没有值、也没有带理由的 n.d.：' . join(', ', @missing)) if @missing;

    # a topic without any claim gets one 检索范围内未发现 row written by the gate
    my %topics = map { $_->[1] => 1 } claims_rows($run);
    my @appends;
    for my $t (qw(inflation unlocks value_capture)) {
        push @appends, [$t, '检索范围内未发现', '闸门', '-', '检索范围内未发现'] unless $topics{$t};
    }
    claims_append($run, @appends) if @appends;

    # name the items of this stage whose reason is 源不可用
    my @down;
    for my $k (@need) {
        my $r = fact_row($k);
        push @down, $k if $r && $r->[7] =~ /源不可用/;
    }
    state_set($run, 'fundamentals', 'done');
    reseal($run);
    print "基本面完成\n";
    printf "源不可用: %s\n", join(', ', @down) if @down;
    exit 0;
}

# ---------------------------------------------------------------- the script part

my $slug = $opt_llama ne '' ? $opt_llama : (table_get($run, 'scope.tsv', 'llama_slug') // '');
if ($slug eq '') {
    gate_fail('基本面未开始：scope.tsv 还没有协议标识 llama_slug，用 fundamentals <运行编号> '
            . '--llama <协议标识> --basis "<依据>" 给出');
}

# the current TVL request validates the slug: 404 (any 4xx) or a non-number body means the slug is wrong
my $tvl_url = "https://api.llama.fi/tvl/$slug";
my $f_tvl = fetch($run, 'llama_tvl', $tvl_url);
my $tvl_value;
if ($f_tvl->{class} eq 'ok') {
    my $body = $f_tvl->{body};
    $body =~ s/\A\s+//;
    $body =~ s/\s+\z//;
    if (defined num_of($body)) { $tvl_value = num_of($body) }
    elsif ($opt_llama ne '') {
        gate_fail("协议标识 $slug 的 TVL 响应不是数字（检索范围内未发现），不登记协议标识、不入账；换一个 --llama <协议标识> 重试");
    }
}
elsif ($f_tvl->{class} eq 'not_found' && $opt_llama ne '') {
    gate_fail("协议标识 $slug 没有对应的 TVL（" . $f_tvl->{reason} . "），不登记协议标识、不入账；换一个 --llama <协议标识> 重试");
}

table_upsert($run, 'scope.tsv', ['llama_slug', $slug, $opt_basis]) if $opt_llama ne '';

# ---------------------------------------------------------------- the summary charts

my @rows;

if (defined $tvl_value) {
    push @rows, ['tvl', $tvl_value, 'USD', 'DefiLlama', "/tvl/$slug", $NOW, $NOW,
                 'inputs: ' . $tvl_url . '（响应是裸数字，没有时间戳）'];
}
else {
    # without --llama the registered slug is trusted: a failed request books the row, not a refusal
    my $reason = $f_tvl->{reason};
    # a 2xx body that is not a number carries no reason of its own: the row still says why it is n.d.
    $reason = '检索范围内未发现（TVL 响应不是数字）' if $reason eq '';
    push @rows, ['tvl', 'n.d.', 'USD', 'DefiLlama', "/tvl/$slug", $NOW, $NOW, $reason];
}

for my $pair (['fees', 'llama_fees', 'dailyFees', '协议费用（毛费用）'],
              ['revenue', 'llama_revenue', 'dailyRevenue', '协议收入']) {
    my ($name, $raw, $dt, $koujing) = @$pair;
    my $f = fetch_json($run, $raw, "https://api.llama.fi/summary/fees/$slug?dataType=$dt");
    my $ep = "/summary/fees/$slug?dataType=$dt";
    my ($vals, $last_ep, $reason) = (undef, undef, '');
    if ($f->{class} ne 'ok') {
        $reason = $f->{reason};
    }
    else {
        my $doc = $f->{doc};
        my $chart = ref($doc) eq 'HASH' ? $doc->{totalDataChart} : undef;
        if (!$chart || ref($chart) ne 'ARRAY' || !@$chart) {
            $reason = '检索范围内未发现（响应无 totalDataChart）';
        }
        else {
            my @v;
            my $bad;
            for my $p (@$chart) {
                if (ref($p) ne 'ARRAY' || @$p < 2
                    || !defined num_of($p->[0]) || !defined num_of($p->[1])) { $bad = 1; last }
                push @v, num_of($p->[1]);
                $last_ep = num_of($p->[0]);
            }
            if ($bad) { $reason = '检索范围内未发现（totalDataChart 的点不是 [unix 秒, 数值]）' }
            else { $vals = \@v }
        }
    }
    my $asof = defined $last_ep ? utc_from_epoch($last_ep) : $NOW;
    for my $w (['30d', 30], ['1y', 365]) {
        my ($suf, $need) = @$w;
        if (!defined $vals) {
            push @rows, [$name . '_' . $suf, 'n.d.', 'USD', 'DefiLlama', $ep, $asof, $NOW, $reason];
        }
        elsif (@$vals >= $need) {
            my $sum = 0;
            $sum += $_ for @$vals[-$need .. -1];
            push @rows, [$name . '_' . $suf, $sum, 'USD', 'DefiLlama', $ep, $asof, $NOW,
                         "inputs: $ep 的 totalDataChart 末尾 $need 天之和；口径：$koujing"];
        }
        else {
            push @rows, [$name . '_' . $suf, 'n.d.', 'USD', 'DefiLlama', $ep, $asof, $NOW,
                         '历史不足（现有 ' . scalar(@$vals) . " 天，需要 $need 天）"];
        }
    }
}

# ---------------------------------------------------------------- non_circulating from the market rows

{
    my $c = fact_row('circ_supply');
    my $t = fact_row('total_supply');
    my $cv = $c ? num_of($c->[1]) : undef;
    my $tv = $t ? num_of($t->[1]) : undef;
    if (defined $cv && defined $tv) {
        push @rows, ['non_circulating', $tv - $cv, '枚', '测算', '-', $NOW, $NOW,
                     'inputs: circ_supply=' . $c->[1] . '（流通量，截至 ' . $c->[5] . '）'
                     . ',total_supply=' . $t->[1] . '（总量，截至 ' . $t->[5] . '）'];
    }
    else {
        my ($k, $reason);
        if    (!$c)                    { ($k, $reason) = ('circ_supply', '检索范围内未发现（facts.tsv 没有 circ_supply 行）') }
        elsif ($c->[1] eq 'n.d.')      { ($k, $reason) = ('circ_supply', $c->[7]) }
        elsif (!defined num_of($c->[1])) { ($k, $reason) = ('circ_supply', '检索范围内未发现（facts.tsv 的 circ_supply 不是数字）') }
        elsif (!$t)                    { ($k, $reason) = ('total_supply', '检索范围内未发现（facts.tsv 没有 total_supply 行）') }
        elsif ($t->[1] eq 'n.d.')      { ($k, $reason) = ('total_supply', $t->[7]) }
        else                           { ($k, $reason) = ('total_supply', '检索范围内未发现（facts.tsv 的 total_supply 不是数字）') }
        push @rows, ['non_circulating', 'n.d.', '枚', '测算', '-', $NOW, $NOW,
                     "inputs: $k 不可用（$reason）"];
    }
}

# ---------------------------------------------------------------- write once, reseal once

table_upsert($run, 'facts.tsv', @rows);
state_set($run, 'fundamentals', 'script');
# the claims table belongs to this stage: seed it empty (never truncate a table that has rows) so the
# gate and the claim command append to a sealed table from the first claim on
write_atomic("$run/claims.tsv", '') unless -f "$run/claims.tsv";
reseal($run);

print "基本面取数完成\n";
for my $r (@rows) {
    next unless $r->[1] eq 'n.d.' && $r->[7] =~ /源不可用/;
    print "n.d. $r->[0]: $r->[7]\n";
}
exit 0;
