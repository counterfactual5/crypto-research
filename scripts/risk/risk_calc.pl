#!/usr/bin/perl
# risk_calc.pl <run dir> add --category <c> --text "<text>" --source "<source>" --severity <high|medium|low> --thesis <t ids> [--facts <keys>] [--claims <c ids>]
#              | risk_calc.pl <run dir> cover --category <c> --state <检索范围内未发现|源不可用> --checked "<what was checked>"
#              | risk_calc.pl <run dir> list
#              | risk_calc.pl <run dir> gate            (the entry maps risk --done to this)
#              | risk_calc.pl <run dir> sources
# Registers a finding or a coverage row of one of the seven risk categories, prints the risk table with
# its coverage table, runs the stage's gate, or prints the sources table (docs/design/pipeline.md §3,
# the fifth command surface). Before the valuation stage is done every action exits 3 with the GATE
# line; after this stage is done every action that writes exits 3 too. Two rows are the script's own:
# correlation when beta_90d and corr_90d are both numbers, liquidity when volume_24h is one — they are
# written with every write the model makes — never by the model, and not by the gate. A refusal or a
# refused gate writes nothing. Exit: 0 ok | 1 refused | 2 usage | 3 gate not met.
use strict;
use warnings;
use Ledger qw(facts_rows judgments_rows risks_rows risks_write sources_rows state_get state_set reseal utc_now
              claims_rows numbers_in_prose fact_number orphan_text_numbers);

my $usage = <<'EOF';
usage: risk_calc.pl <run dir> add --category <contracts|regulatory|concentration|unlocks|liquidity|dependency|correlation>
                         --text "<text>" --source "<URL or document>" --severity <high|medium|low> --thesis <t ids> [--facts <keys>] [--claims <c ids>]
       risk_calc.pl <run dir> cover --category <c> --state <检索范围内未发现|源不可用> --checked "<what was checked>"
       risk_calc.pl <run dir> list
       risk_calc.pl <run dir> gate
       risk_calc.pl <run dir> sources
EOF

my $run = shift @ARGV or die $usage;
die "risk_calc: $run is not a run directory\n" unless -d $run;
my $action = shift @ARGV // die $usage;
my $run_id = ($run =~ m{([^/]+)\z})[0];

my $NOW = utc_now();

sub usage_die { print STDERR "error: $_[0]" if @_; print STDERR $usage; exit 2 }
sub refuse { print STDERR "REFUSED: $_[0]\n"; exit 1 }
sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }
sub has_break { return $_[0] =~ /\t/ || $_[0] =~ /\n/ }
sub num_of { # a string -> a number, undef when it is not one
    my ($v) = @_;
    return undef if !defined $v || $v eq '';
    return undef unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
    return $v + 0;
}
sub fmt { # <number> <unit>: display rounding shared with report display_num (unitless ratios 4 trimmed
    # decimals, USD >= 1000 integer and below 1000 two decimals); facts.tsv keeps full precision
    my ($x, $unit) = @_;
    return 'n.d.' unless defined $x;
    if ($unit eq 'USD') { return abs($x) >= 1000 ? sprintf('%.0f', $x) : sprintf('%.2f', $x) }
    my $s = sprintf('%.4f', $x);
    $s =~ s/0+\z// if $s =~ /\./;
    $s =~ s/\.\z//;
    $s = 0 if $s eq '-0';
    return $s;
}

sub opts_of { # <allowed names...>: the rest of @ARGV -> %opt (name -> value, '' when not given); an
    # unknown option, a repeated one or a dangling flag is a usage error
    my @allowed = @_;
    my %opt = map { $_ => '' } @allowed;
    my %seen;
    while (@ARGV) {
        my $a = shift @ARGV;
        my ($name, $from_eq) = ($a, 0);
        if ($a =~ /\A(--[A-Za-z-]+)=(.*)\z/s) { ($name, $a, $from_eq) = ($1, $2, 1) }
        usage_die("unknown option: $name\n") unless exists $opt{$name};
        usage_die("$name given more than once\n") if $seen{$name}++;
        usage_die("$name needs a value\n") if !$from_eq && !@ARGV;
        $opt{$name} = $from_eq ? $a : shift @ARGV;
    }
    return %opt;
}

my @CATS = qw(contracts regulatory concentration unlocks liquidity dependency correlation);
my %CAT = map { $_ => 1 } @CATS;
my %SEVERITY = map { $_ => 1 } qw(high medium low);
my %COVER_STATE = map { $_ => 1 } ('检索范围内未发现', '源不可用');
my %STATE_OF = (recorded => '有记录', not_found => '检索范围内未发现', unavailable => '源不可用', uncovered => '未覆盖');

my $GATE_BEFORE = '估值阶段还没完成：风险接在估值之后（next 会给出命令）';
my $GATE_DONE = '风险阶段已完成，账本不再改写；要改风险，另起一个新运行';

sub valuation_done_p { return (state_get($run, 'valuation') // '') eq 'done' }
sub risk_done_p { return (state_get($run, 'risk') // '') eq 'done' }

sub stage_gates_write { # every risk action runs behind the first gate, every one that writes behind the second
    gate_fail($GATE_BEFORE) unless valuation_done_p();
    gate_fail($GATE_DONE) if risk_done_p();
}

sub fact_of { # <fact key> -> the row, undef when the ledger has no such key
    my ($key) = @_;
    for my $r (facts_rows($run)) { return $r if defined $r->[0] && $r->[0] eq $key }
    return undef;
}
sub numeric_fact { # <fact key> -> its number, undef when the key is absent or its value is not a number
    my ($key) = @_;
    my $r = fact_of($key);
    return undef unless $r;
    return num_of($r->[1]);
}

sub script_rows { # the rows the ledger's facts support right now (docs/design/pipeline.md §1): correlation
    # needs beta_90d and corr_90d as numbers, liquidity volume_24h. A script row claims only what its
    # facts say: the liquidity one covers the turnover and says what was not looked at
    my @rows;
    my ($beta, $corr) = (numeric_fact('beta_90d'), numeric_fact('corr_90d'));
    if (defined $beta && defined $corr) {
        push @rows, ['correlation', $STATE_OF{recorded},
                     '脚本入账：beta_90d=' . fmt($beta, '-') . '、corr_90d=' . fmt($corr, '-') . '（近 90 天对 BTC 的日收益）',
                     'facts:beta_90d,corr_90d', '-', '-', $NOW];
    }
    my $vol = numeric_fact('volume_24h');
    if (defined $vol) {
        push @rows, ['liquidity', $STATE_OF{recorded},
                     '脚本入账：只覆盖了成交额（volume_24h=' . fmt($vol, 'USD') . ' 美元）；盘口深度与零成交时段没有查',
                     'facts:volume_24h', '-', '-', $NOW];
    }
    return @rows;
}

sub is_script_row { my ($r) = @_; return ($r->[1] // '') eq $STATE_OF{recorded} && ($r->[3] // '') =~ /\Afacts:/ }

sub with_script_rows { # [rows...] -> the same rows without their script rows, then the script rows the
    # facts support now: a category whose condition no longer holds loses its row, the rest get the
    # latest one. Findings and coverage rows are never touched here
    my (@rows) = grep { !is_script_row($_) } @_;
    push @rows, script_rows();
    return @rows;
}

sub covered_by { # <run dir rows> <category> -> recorded | not_found | unavailable | uncovered, from risks.tsv alone
    my ($rows, $cat) = @_;
    my %state;
    $state{ $_->[1] // '' } = 1 for grep { ($_->[0] // '') eq $cat } @$rows;
    return $STATE_OF{recorded} if $state{ $STATE_OF{recorded} };
    return $STATE_OF{not_found} if $state{ $STATE_OF{not_found} };
    return $STATE_OF{unavailable} if $state{ $STATE_OF{unavailable} };
    return $STATE_OF{uncovered};
}

sub coverage_map { # [rows...] -> (category -> state) for the seven categories: the model's rows as they
    # are, a script row only while the facts still support it (one the facts stopped supporting no
    # longer covers anything)
    my (@rows) = @_;
    my %supported = map { ($_->[0] => 1) } script_rows();
    my @model = grep { !is_script_row($_) } @rows;
    return map { my $s = covered_by(\@model, $_);
                 ($s eq $STATE_OF{uncovered} && $supported{$_}) ? ($_ => $STATE_OF{recorded}) : ($_ => $s) } @CATS;
}

# ---------------------------------------------------------------- add

if ($action eq 'add') {
    stage_gates_write();
    my %o = opts_of(qw(--category --text --source --severity --thesis --facts --claims));
    my ($cat, $text, $source, $sev, $theses) = @o{qw(--category --text --source --severity --thesis)};
    usage_die("--category 只能是 contracts、regulatory、concentration、unlocks、liquidity、dependency 或 correlation: "
              . "$cat\n") unless $CAT{$cat};
    refuse("发现缺严重度（--severity high、medium 或 low），拒绝登记\n") if $sev eq '';
    usage_die("--severity 只能是 high、medium 或 low: $sev\n") unless $SEVERITY{$sev};
    refuse('发现缺文本，或文本带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
    refuse('发现缺来源，或来源带制表符/换行，拒绝登记') if $source eq '' || has_break($source);
    refuse("发现要点名所影响的论点：--thesis <t 编号,…>\n") if $theses eq '';
    my @ids;
    for my $id (split /,/, $theses, -1) {
        $id =~ s/^\s+|\s+$//g;
        push @ids, $id;
    }
    refuse("论点清单里有空项：$theses\n") if grep { $_ eq '' } @ids;
    my %thesis = map { ($_->[0] => $_) } grep { ($_->[1] // '') eq 'thesis' } judgments_rows($run);
    for my $id (@ids) {
        my $t = $thesis{$id};
        refuse("论点不存在或已撤回：$id（--thesis 点名没被撤回的 t 编号）\n")
            unless $t && ($t->[11] // '') !~ /\A已撤回/;
    }
    # numbers in the text rest on what this finding cites, not on whatever the ledger happens to hold
    my %fact  = map { ($_->[0] => $_) } facts_rows($run);
    my %claim = map { ($_->[0] => $_) } claims_rows($run);
    my @pool;
    for my $key (split /,/, $o{'--facts'}, -1) {
        $key =~ s/^\s+|\s+$//g;
        refuse('引用的事实清单里有空项（连续的逗号或收尾的逗号）') if $key eq '';
        my $f = $fact{$key} or refuse("引用的事实不存在：$key");
        push @pool, fact_number($f->[1], $f->[2]);
    }
    for my $id (split /,/, $o{'--claims'}, -1) {
        $id =~ s/^\s+|\s+$//g;
        refuse('引用的主张清单里有空项（连续的逗号或收尾的逗号）') if $id eq '';
        my $c = $claim{$id} or refuse("引用的主张不存在：$id");
        push @pool, numbers_in_prose($c->[2]);
    }
    my @orph = orphan_text_numbers($text, \@pool);
    refuse('风险文本中的数字在 --facts 事实值与 --claims 主张原文里找不到：' . join('、', @orph)
        . '（改法：用 --facts <事实 key> 或 --claims <c 编号> 点名承载它的行，单位要一致；确属分析师估计时在该句内标 [推断]）') if @orph;
    my @rows = with_script_rows(risks_rows($run));
    push @rows, [$cat, $STATE_OF{recorded}, $text, $source, $sev, join(',', @ids), $NOW];
    risks_write($run, @rows);
    reseal($run);
    print "已登记 $cat\n";
    exit 0;
}

# ---------------------------------------------------------------- cover

if ($action eq 'cover') {
    stage_gates_write();
    my %o = opts_of(qw(--category --state --checked));
    my ($cat, $state, $checked) = @o{qw(--category --state --checked)};
    usage_die("--category 只能是 contracts、regulatory、concentration、unlocks、liquidity、dependency 或 correlation: "
              . "$cat\n") unless $CAT{$cat};
    usage_die("--state 只能是 检索范围内未发现 或 源不可用（有记录 只由发现行与脚本行承担）: $state\n")
        unless $COVER_STATE{$state};
    refuse('覆盖行缺 --checked（实际查过的来源），或它带制表符/换行，拒绝登记') if $checked eq '' || has_break($checked);
    my ($supported) = grep { $_->[0] eq $cat } script_rows();
    refuse("$cat 按账本里的事实已由脚本入一行（脚本行优先），不再登记覆盖行\n") if $supported;
    # the latest coverage row of a category is the one that counts: an earlier one is replaced
    my @kept = grep { !( ($_->[0] // '') eq $cat && ($_->[1] // '') ne $STATE_OF{recorded} ) } risks_rows($run);
    my @rows = (with_script_rows(@kept), [$cat, $state, "查过：$checked", '-', '-', '-', $NOW]);
    risks_write($run, @rows);
    reseal($run);
    print "已登记 $cat\n";
    exit 0;
}

# ---------------------------------------------------------------- list

if ($action eq 'list') {
    usage_die() if @ARGV;
    gate_fail($GATE_BEFORE) unless valuation_done_p(); # reading stays allowed after the stage is done
    print join("\t", @$_), "\n" for risks_rows($run);
    my %cov = coverage_map(risks_rows($run));
    print "$_\t$cov{$_}\n" for @CATS;
    exit 0;
}

# ---------------------------------------------------------------- gate

if ($action eq 'gate') {
    usage_die() if @ARGV;
    stage_gates_write();
    # the gate writes nothing but the state: every path to a pass had model writes before it, and each
    # of them has already put the script rows of the ledger's facts into risks.tsv
    my %cov = coverage_map(risks_rows($run));
    my @missing = grep { $cov{$_} eq $STATE_OF{uncovered} } @CATS;
    if (@missing) {
        my @lines = ("这些类别既没有发现、也没有覆盖行——闸门不代写：" . join(',', @missing),
                     "先用 risk $run_id add 登记发现；查过没查到的，逐类用 "
                     . "risk $run_id cover --category <类别> --state <检索范围内未发现|源不可用> "
                     . "--checked \"<实际查过的来源>\" 登记：");
        for my $c (@missing) {
            push @lines, "risk $run_id cover --category $c --state <检索范围内未发现|源不可用> --checked \"<实际查过的来源>\"";
        }
        gate_fail(join("\n", @lines));
    }
    state_set($run, 'risk', 'done');
    reseal($run);
    my %n;
    $n{ $cov{$_} }++ for @CATS;
    print "风险完成\n";
    print '覆盖: 有记录 ' . ($n{ $STATE_OF{recorded} } // 0) . ' 类，检索范围内未发现 ' . ($n{ $STATE_OF{not_found} } // 0)
        . ' 类，源不可用 ' . ($n{ $STATE_OF{unavailable} } // 0) . " 类\n";
    exit 0;
}

# ---------------------------------------------------------------- sources

if ($action eq 'sources') {
    usage_die() if @ARGV;
    gate_fail($GATE_BEFORE) unless valuation_done_p(); # reading stays allowed after the stage is done
    print join("\t", @$_), "\n" for sources_rows($run);
    exit 0;
}

usage_die();
