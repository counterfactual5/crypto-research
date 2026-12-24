#!/usr/bin/perl
# thesis_calc.pl <run dir> add --text "<论点>" --claims <c…[,…]> [--facts <key[,…]>]
#               | thesis_calc.pl <run dir> drop --thesis <tNN> --reason "<原因>"
#               | thesis_calc.pl <run dir> list
#               | thesis_calc.pl <run dir> gate            (the entry maps thesis --done to this)
#               | thesis_calc.pl <run dir> signpost --thesis <tNN> --observe "<观测量>" --threshold "<阈值>" --at "<时点>"
#               | thesis_calc.pl <run dir> catalyst --date <YYYY-MM-DD> --source "<来源>" --text "<事件>" --impact <high|medium|low>
# Registers one judgment row (judgments.tsv, pipeline.md §1) or runs the thesis stage's gate. Every cited
# claim or fact must already exist; a refusal writes nothing. The gate: every active thesis needs a
# signpost (观测量、阈值、时点) and — while the verdict is ok — at least one 已确认 claim among its
# citations; without a catalyst the gate writes one 未登记催化 row; a dropped thesis (状态
# 已撤回（…）) stays in the table but counts for nothing. One write pass, one reseal per command.
# Exit: 0 ok | 1 refused | 2 usage | 3 gate not met.
use strict;
use warnings;
use Ledger qw(claims_rows facts_rows state_get state_set judgments_rows judgments_append judgments_set_state reseal utc_now
              numbers_in_prose fact_number orphan_text_numbers);

my $GATE_BEFORE_THESIS = '论点阶段还没完成：估值接在论点之后（next 会给出命令）';
my $GATE_VALUATION_DONE = '估值阶段已完成，账本不再改写；要改估值，另起一个新运行';

my $usage = <<'EOF';
usage: thesis_calc.pl <run dir> add --text "<论点>" --claims <c 编号,…> [--facts <事实 key,…>]
       thesis_calc.pl <run dir> drop --thesis <t 编号> --reason "<原因>"
       thesis_calc.pl <run dir> list
       thesis_calc.pl <run dir> gate
       thesis_calc.pl <run dir> signpost --thesis <t 编号> --observe "<观测量>" --threshold "<阈值>" --at "<时点>"
       thesis_calc.pl <run dir> catalyst --date <YYYY-MM-DD> --source "<来源>" --text "<事件>" --impact <high|medium|low>
EOF

my $run = shift @ARGV or die $usage;
die "thesis_calc: $run is not a run directory\n" unless -d $run;
my $action = shift @ARGV // die $usage;

sub usage_die { print STDERR "error: $_[0]" if @_; print STDERR $usage; exit 2 }
sub refuse { print STDERR "REFUSED: $_[0]\n"; exit 1 }
sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }
sub has_break { return $_[0] =~ /\t/ || $_[0] =~ /\n/ }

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

my %exists_claim = map { $_->[0] => 1 } claims_rows($run);
my %exists_fact  = map { $_->[0] => 1 } facts_rows($run);

# ---------------------------------------------------------------- add / drop / list

if ($action eq 'list') {
    usage_die() if @ARGV;
    for my $r (judgments_rows($run)) { print join("\t", @$r), "\n" }
    exit 0;
}

if ($action eq 'add') {
    my %o = opts_of(qw(--text --claims --facts));
    my ($text, $claims, $facts) = ($o{"--text"}, $o{"--claims"}, $o{"--facts"});
    usage_die("论点必须引用主张或事实：给 --claims、--facts 至少一个\n") if $claims eq '' && $facts eq '';
    refuse('论点文本为空或带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
    refuse('引用的主张清单带制表符/换行，拒绝登记') if has_break($claims) || has_break($facts);
    # commas split ids after trimming surrounding spaces, and the trimmed ids also build the number pool;
    # an empty piece after trim (separators only, doubled or trailing comma) is refused, never dropped
    my (@refs, %want_claim, %want_fact);
    for my $pair (['主张', $claims, \%exists_claim, \%want_claim], ['事实', $facts, \%exists_fact, \%want_fact]) {
        my ($word, $list, $known, $want) = @$pair;
        next if $list eq '';
        for my $item (split /,/, $list, -1) {
            $item =~ s/^\s+|\s+$//g;
            refuse("引用的${word}清单里有空项（只有逗号、连续的逗号或收尾的逗号），拒绝登记") if $item eq '';
            refuse("引用的${word}不存在：$item") unless $known->{$item};
            push @refs, $item;
            $want->{$item} = 1;
        }
    }
    # Quantitative claims in a thesis must trace to the claims it cites or the facts it cites via --facts;
    # numbers borrowed from refuted votes or thin air (r035 6.22%) are refused at the door.
    my @pool;
    for my $fr (facts_rows($run)) {
        next unless $want_fact{ $fr->[0] };
        push @pool, fact_number($fr->[1], $fr->[2]);
    }
    for my $cr (claims_rows($run)) {
        next unless $want_claim{ $cr->[0] };
        push @pool, numbers_in_prose($cr->[2] // '');
    }
    my @orph = orphan_text_numbers($text, \@pool);
    refuse('论点里的数字在引用的主张原文与 --facts 事实值里找不到：' . join('、', @orph)
        . '（改法：把承载该数字的事实加进 --facts 或改引含该数字的主张；单位要一致，百分数只认百分数；确属推算值时在该句内标 [推断]）') if @orph;
    my ($id) = judgments_append($run, ['thesis', '-', $text, '-', '-', '-', '-', '-', '-',
                                       join(';', @refs), '-', utc_now()]);
    reseal($run);
    print "$id\n";
    exit 0;
}

if ($action eq 'drop') {
    my %o = opts_of(qw(--thesis --reason));
    my ($thesis, $reason) = ($o{"--thesis"}, $o{"--reason"});
    usage_die("撤回要点名论点：给 --thesis <t 编号>\n") if $thesis eq '';
    refuse('撤回缺原因：给 --reason "<原因>"') if $reason eq '' || has_break($reason);
    my ($row) = grep { ($_->[0] // '') eq $thesis && ($_->[1] // '') eq 'thesis' } judgments_rows($run);
    refuse("撤回的论点不存在：$thesis") unless $row;
    judgments_set_state($run, $thesis, "已撤回（$reason）");
    reseal($run);
    print "$thesis 已撤回\n";
    exit 0;
}

# ---------------------------------------------------------------- signpost / catalyst

if ($action eq 'signpost') {
    my %o = opts_of(qw(--thesis --scenario --observe --threshold --at));
    my ($thesis, $scenario, $observe, $threshold, $at)
        = ($o{'--thesis'}, $o{'--scenario'}, $o{'--observe'}, $o{'--threshold'}, $o{'--at'});
    # --thesis and --scenario: given and only one given (the entry re-checks; both layers validate)
    usage_die("路标要点名归属：给 --thesis <t 编号> 或 --scenario <b 编号>，且只给一个\n")
        if ($thesis eq '') == ($scenario eq '');
    for my $pair (['--observe', $observe], ['--threshold', $threshold], ['--at', $at]) {
        refuse("路标的 $pair->[0]（观测量、阈值、时点）缺一不可，且不能带制表符/换行")
            if $pair->[1] eq '' || has_break($pair->[1]);
    }
    refuse('路标阈值必须含具体数字（不能写「低于预算阈值」这类无数字表述）') unless $threshold =~ /[0-9]/;
    refuse('路标时点不能写「下个季度/下个月/下周」这类无锚点相对时间；写具体日期（YYYY-MM-DD）或固定节奏（如 每月 5 日）')
        if $at =~ /\A\s*下个(?:季度|月|周|半年)\s*\z/ || $at =~ /\A\s*(?:待定|TBD|以后)\s*\z/i;
    if ($scenario ne '') {
        # a scenario signpost belongs to the valuation stage: it obeys the valuation stage's gates,
        # and the scenario it names must exist and must not have been superseded
        gate_fail($GATE_BEFORE_THESIS) unless (state_get($run, 'thesis') // '') eq 'done';
        gate_fail($GATE_VALUATION_DONE) if (state_get($run, 'valuation') // '') eq 'done';
        my ($row) = grep { ($_->[0] // '') eq $scenario && ($_->[1] // '') eq 'scenario'
                           && ($_->[11] // '') !~ /\A已被 / } judgments_rows($run);
        refuse("路标指向的情景不存在或已被取代：$scenario") unless $row;
        my ($id) = judgments_append($run, ['signpost', $scenario, '-', $observe, $threshold, $at,
                                           '-', '-', '-', $scenario, '-', utc_now()]);
        reseal($run);
        print "$id\n";
        exit 0;
    }
    my ($row) = grep { ($_->[0] // '') eq $thesis && ($_->[1] // '') eq 'thesis' } judgments_rows($run);
    refuse("路标引用的论点不存在：$thesis") unless $row;
    my ($id) = judgments_append($run, ['signpost', $thesis, '-', $observe, $threshold, $at,
                                       '-', '-', '-', $thesis, '-', utc_now()]);
    reseal($run);
    print "$id\n";
    exit 0;
}

if ($action eq 'catalyst') {
    my %o = opts_of(qw(--date --source --text --impact --progress --evidence --observe));
    my ($date, $source, $text, $impact, $progress, $evidence, $observe) = @o{qw(--date --source --text --impact --progress --evidence --observe)};
    refuse('催化缺日期或日期带制表符/换行，拒绝登记') if $date eq '' || has_break($date);
    refuse('催化缺来源或来源带制表符/换行，拒绝登记') if $source eq '' || has_break($source);
    refuse('催化缺事件文本或文本带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
    usage_die("impact 只能是 high、medium 或 low: $impact\n")
        unless $impact eq 'high' || $impact eq 'medium' || $impact eq 'low';
    usage_die("date 只能是 YYYY-MM-DD: $date\n") if $date !~ /\A[0-9]{4}-[0-9]{2}-[0-9]{2}\z/;
    $progress = 'unknown' if $progress eq '';
    usage_die('progress 只能是 unknown、proposed、approved、executed 或 impact')
        unless $progress =~ /\A(?:unknown|proposed|approved|executed|impact)\z/;
    refuse('催化下一观测点带制表符/换行') if has_break($observe);
    my %required = (approved => 'event_approval', executed => 'event_execution', impact => 'event_impact');
    my %known = map { $_->[0] => $_ } claims_rows($run);
    my $claim = $known{$evidence};
    refuse('催化证据必须是已登记的主张编号') if $evidence ne '' && !$claim;
    if (my $topic = $required{$progress}) {
        refuse("催化进度 $progress 须引用已确认的 $topic 主张") unless $claim && ($claim->[5] // '') eq '已确认'
            && (($claim->[1] // '') eq $topic || ($progress eq 'executed' && ($claim->[1] // '') eq 'buyback_execution'));
        refuse('催化事件文本须与该进度的已确认主张原文一致') unless ($claim->[2] // '') eq $text;
    }
    my ($id) = judgments_append($run, ['catalyst', '-', $text, $observe || '-', $progress, '-', $date, $source, $impact,
                                       $evidence || '-', '-', utc_now()]);
    reseal($run);
    print "$id\n";
    exit 0;
}

# ---------------------------------------------------------------- done: the stage's gate

if ($action eq 'gate') {
    usage_die() if @ARGV;
    my $tv = state_get($run, 'thesis_verify');
    my @rows = judgments_rows($run);
    # a withdrawn thesis (状态 已撤回（…）) stays in the table but the gate and the report ignore it
    my @active = grep { ($_->[1] // '') eq 'thesis' && ($_->[11] // '') !~ /\A已撤回（/ } @rows;
    my @problems;

    if (!defined $tv) {
        push @problems, '论点阶段还没核验：先执行 verify <运行编号>（next 会给出命令），把主张核验完再过闸门';
    }
    elsif ($tv =~ /\A(?:无已确认主张|核验未完成)/) {
        push @problems, "核验尚未完成（$tv）：在 research 轻档完成检索与投票后重跑 verify";
    }
    else {
        unless (@active) {
            push @problems, '一条有效论点都还没有：用 thesis <运行编号> add 登记论点';
        }
        my %has_sp;
        for my $r (@rows) { $has_sp{ $r->[2] } = 1 if ($r->[1] // '') eq 'signpost' }
        my @no_sp = grep { !$has_sp{ $_->[0] } } @active;
        push @problems, '这些论点还没有路标（观测量、阈值、时点三件套缺一不可）：' . join(', ', map { $_->[0] } @no_sp)
            if @no_sp;
        if ($tv eq 'ok' || $tv eq 'ok（非独立）') {
            # A claim confirmed only by self-check with an unchecked quote (self + unchecked) is not
            # effective support; independently attested claims (even with static-HTML unchecked quotes)
            # remain valid (r034 DefiLlama methodology case).
            my (@conf_rows) = grep { ( $_->[5] // '' ) eq '已确认' } claims_rows($run);
            my %su_claim = map { $_->[0] => 1 } grep {
                ($_->[8] // '') eq 'self' && ($_->[7] // '') eq 'unchecked'
            } @conf_rows;
            my %confirmed = map { $_->[0] => 1 } grep { !$su_claim{$_->[0]} } @conf_rows;
            my (@unsupported, @su_thesis);
            for my $t (@active) {
                my @cited = grep { /\Ac[0-9]{2}\z/ } split /;/, ( $t->[10] // '' );
                if (!grep { $confirmed{$_} } @cited) {
                    push @unsupported, $t->[0];
                    push @su_thesis, $t->[0] if grep { $su_claim{$_} } @cited;
                }
            }
            if (@unsupported && @su_thesis) {
                push @problems, '论点 ' . join(', ', @unsupported)
                    . ' 没有一条已确认的支撑（其中 ' . join(', ', @su_thesis)
                    . ' 只引用未核验或 self 自查且引句未核对（self + unchecked）的主张，须换用 attested 或引句核对 ok 的主张）';
            }
            elsif (@unsupported) {
                push @problems, '这些论点只引用未核验的主张，没有一条已确认的支撑：' . join(', ', @unsupported);
            }
        }
    }

    if (@problems) {
        print STDERR "GATE: $_\n" for @problems;
        exit 3;
    }

    # no catalyst at all: the gate writes one 未登记催化 row in their place
    unless (grep { ($_->[1] // '') eq 'catalyst' } @rows) {
        judgments_append($run, ['catalyst', '-', '未登记催化（不代表已检索）', '-', '-', '-', '-', '闸门', '-', '-', '-', utc_now()]);
    }
    state_set($run, 'thesis', 'done');
    reseal($run);
    print "论点完成\n";
    print "核验$tv\n" if $tv =~ /\A源不可用/;
    exit 0;
}

usage_die();
