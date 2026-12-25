#!/usr/bin/perl
# report_calc.pl <run dir> narr set --chapter <1-7> --text "<text>"
#              | report_calc.pl <run dir> narr list
#              | report_calc.pl <run dir> exe set --thesis <tNN> --entry "<n | n-n>" --entry-facts <keys>
#                                --stop <n> --stop-facts <keys or sNN,…> --recheck <eNN or sNN>
#              | report_calc.pl <run dir> render           (the entry maps report <运行编号> to this)
#              | report_calc.pl <run dir> check            (the entry maps report --check to this)
#              | report_calc.pl <run dir> gate             (the entry maps report --done to this)
#              | report_calc.pl <run dir> brief            (the entry maps brief <运行编号> to this)
# Registers a chapter's narrative text (with {{facts:…}}/{{claims:…}}/{{judgments:…}} placeholders) or the
# execution card, renders REPORT.md from the ledger alone, or runs the report gate (docs/design/pipeline.md
# §3, the sixth command surface). Before the risk stage is done every action exits 3 with the GATE line;
# after the report stage is done every action that writes exits 3 too — render, check and brief stay readable.
# REPORT.md and BRIEF.md are not sealed tables: writing them does not reseal. A refusal or a refused gate
# writes nothing into the ledger. Exit: 0 ok | 1 refused | 2 usage | 3 gate not met.
use strict;
use warnings;
use Ledger qw(peers_rows facts_rows claims_rows judgments_rows narrative_rows narrative_set judgments_append
              judgments_set_state sources_rows risks_rows state_get state_set read_tsv write_atomic
              reseal utc_now checkable_sentences);

my $usage = <<'EOF';
usage: report_calc.pl <run dir> narr set --chapter <1-7> --text "<text>"
       report_calc.pl <run dir> narr list
       report_calc.pl <run dir> exe set --thesis <t 编号> --entry "<价格区间>" --entry-facts <事实 key,…>
                                       --stop <止损价> --stop-facts <事实 key 或 s 编号,…> --recheck <e 或 s 编号>
       report_calc.pl <run dir> render | check | gate | brief
EOF

my $run = shift @ARGV or die $usage;
die "report_calc: $run is not a run directory\n" unless -d $run;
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

my $GATE_BEFORE = '风险阶段还没完成：报告接在风险之后（next 会给出命令）';
my $GATE_DONE = '报告阶段已完成，账本不再改写；要改报告，另起一个新运行';
my $CLOSE_LINE = '研究记录，不构成投资建议';
my @CATS = qw(contracts regulatory concentration unlocks liquidity dependency correlation);
my %HEAD = (1 => '投资摘要', 2 => '资产与商业模式', 3 => '代币经济学', 4 => '行情与市场结构',
            5 => '估值与目标价', 6 => '情景与路标', 7 => '风险扫描', 8 => '执行卡',
            9 => '覆盖范围与局限', 10 => '来源');
my @DERIVED_KEYS = qw(price btc_price ret_1d ret_7d ret_30d ret_90d btc_ret_1d btc_ret_7d btc_ret_30d
                      btc_ret_90d excess_30d excess_90d dd_from_ath pos_90d high_20d low_20d high_55d
                      low_55d high_200d low_200d vol_30d beta_90d corr_90d z_1d);
my %UNIT_WORD = ('USD' => '美元', '%' => '%', '倍' => '倍', '枚' => '枚', '点' => '点');
my %FG_BAND = ('Extreme Fear' => '极度恐惧', Fear => '恐惧', Neutral => '中性', Greed => '贪婪', 'Extreme Greed' => '极度贪婪');
# the display names of the rows a chapter table carries; a key without one here prints as the key is
my %HEAD_LABEL = (price => '现价', tvl => 'TVL', market_cap => '流通市值', fdv => '完全稀释估值',
                  volume_24h => '24 小时成交额', circ_supply => '流通量', total_supply => '总量',
                  max_supply => '上限', non_circulating => '非流通量', tp_target => '目标价',
                  tp_divergence => '分歧', upside_base => '目标空间', tp_bear => '悲观',
                  tp_base => '中性', tp_bull => '乐观', single_peer_ref_price => '单家参照折算价（非估值目标价）');
# the ledger units the number check knows; each ledger unit maps to the unit words a text may write,
# with the scale each word stands for
my %CHECK_UNIT = ('USD' => [['美元', 1], ['万美元', 1e4], ['亿美元', 1e8]],
                  '枚'  => [['枚', 1], ['万枚', 1e4], ['亿枚', 1e8]],
                  '%'  => [['%', 1]],
                  '倍'  => [['倍', 1]]);
my $NON_INDEP_LINE = '核验未独立（驱动者自查）：主张未经两个不同派发 id 的核验者反驳；不得仅写核验 ok。';

my $VERIFY_SCOPE_LINE = '核验口径：引句核对只证明引句出现在来源页上，不证明它支持主张的结论；attested 指两个不同派发编号投过票，编号由投票方自报，脚本不能证明核验者彼此独立。';

sub risk_done_p { return (state_get($run, 'risk') // '') eq 'done' }
sub report_done_p { return (state_get($run, 'report') // '') eq 'done' }

sub stage_gates_write { # every report action that writes runs behind these two
    gate_fail($GATE_BEFORE) unless risk_done_p();
    gate_fail($GATE_DONE) if report_done_p();
}
sub stage_gates_read { # before the risk stage is done not even a read is allowed
    gate_fail($GATE_BEFORE) unless risk_done_p();
}

# ---------------------------------------------------------------- the ledger, indexed once

my $QUESTION = do {
    my $q = '';
    if (open my $h, '<', "$run/question.txt") { $q = <$h> // ''; close $h; chomp $q }
    $q;
};
my %FACT = map { ($_->[0] // '') => $_ } facts_rows($run);
my %CLAIM = map { ($_->[0] // '') => $_ } claims_rows($run);
my %JUDG = map { ($_->[0] // '') => $_ } judgments_rows($run);
my %NARR = map { ($_->[0] // '') => $_->[1] } narrative_rows($run);
my (%SRC1, %SRC2, @SRC_ORDER);
for my $r (sources_rows($run)) {
    push @SRC_ORDER, $r->[0];
    $SRC1{ ($r->[2] // '') . "\t" . ($r->[3] // '') } = $r->[0] if ($r->[1] // '') eq '一手';
    $SRC2{ $r->[3] // '' } = $r->[0] if ($r->[1] // '') eq '二手';
}
sub superseded_p { my ($r) = @_; return ($r->[11] // '') =~ /\A已被 .* 取代/ }
sub current_of_type { # <type word>: the rows of that kind nothing superseded, in table order
    my ($type) = @_;
    return grep { ($_->[1] // '') eq $type && !superseded_p($_) } judgments_rows($run);
}

# ---------------------------------------------------------------- what a placeholder renders to

sub display_num { # <value string> <ledger unit> -> display-rounded value; ledger stays full precision
    my ($v, $u) = @_;
    my $n = num_of($v);
    return $v unless defined $n;
    if ($u eq '倍' || $u eq '%' || $u eq '点') { return sprintf('%.2f', $n) }
    if ($u eq 'USD') { return abs($n) >= 1000 ? sprintf('%.0f', $n) : sprintf('%.2f', $n) }
    if ($u eq '枚') { return ($n == int($n)) ? sprintf('%.0f', $n) : sprintf('%.2f', $n) }
    # unitless ratios / z-scores: 4 display decimals, trailing zeros trimmed, ledger keeps full precision
    my $s = sprintf('%.4f', $n);
    $s =~ s/0+\z// if $s =~ /\./;
    $s =~ s/\.\z//;
    $s = 0 if $s eq '-0';
    return $s;
}

sub num_unit { # <value string> <unit> -> display value and its Chinese unit word, '-' carries no word
    my ($v, $u) = @_;
    my $w = $UNIT_WORD{ $u };
    my $shown = display_num($v, $u);
    return $shown unless defined $w && $w ne '';
    return $w eq '%' ? "$shown%" : "$shown $w";
}

sub nd_disp { # <$why raw note> -> n.d.（…） flattening redundant 源不可用（…） / 检索范围内未发现（…） wrapper (缺： -> 缺 )
    my ($why) = @_;
    $why = '' unless defined $why;
    return 'n.d.（源不可用）' if $why eq '';
    for my $cat ('源不可用', '检索范围内未发现') {
        if ($why =~ /\A\Q$cat\E（(.*)）\z/s) {
            my $inner = $1;
            $inner =~ s/\A缺：/缺 /;
            return 'n.d.（' . $cat . '：' . $inner . '）';
        }
    }
    return 'n.d.（' . $why . '）'; # notes without those two outer wrappers stay verbatim
}

sub fact_cell { # a facts.tsv row -> what {{facts:key}} renders to
    my ($r) = @_;
    my ($v, $u, $s, $e, $note) = @{$r}[1, 2, 3, 4, 7];
    return nd_disp($note) if $v eq 'n.d.';
    $v = $FG_BAND{$v} // $v if ($u // '') eq '档';
    my $base = num_unit($v, $u);
    return "$base [测算]" if $s eq '测算';
    my $ep = $e // '';
    $ep =~ s/\?.*\z//; # the source row carries the endpoint without its query string
    my $id = $SRC1{ ($s // '') . "\t$ep" };
    return defined $id ? "$base [披露][$id]" : "$base [披露]";
}

sub claim_cell { # a claim id -> short label cNN（状态[；标注]）[披露|媒体][nNN], never the full claim text
    my ($id) = @_;
    my $r = $CLAIM{$id} or return '';
    my ($src, $st, $flag) = @{$r}[3, 5, 9];
    $flag //= '-';
    my $tag = ($st eq '已确认' && $flag eq '-') ? '[披露]' : '[媒体]';
    my $sid = $SRC2{ $src // '' };
    my $ref = defined $sid ? "[$sid]" : '';
    my $paren = ($flag eq '-' || $flag eq '') ? "（$st）" : "（$st；$flag）";
    return "$id$paren$tag$ref";
}

sub adopted_ruling_id {
    my $r = $FACT{tp_selected_method} or return;
    my ($id) = ($r->[7] // '') =~ /；跟: (r[0-9]{2})（裁定）\z/;
    return $id;
}

sub judg_cell { # a judgment id -> what {{judgments:id}} renders to
    my ($id) = @_;
    my $r = $JUDG{$id} or return '';
    my $type = $r->[1] // '';
    return ($r->[4] // '') . ' → ' . ($r->[5] // '') . '（' . ($r->[6] // '') . '）' if $type eq 'signpost';
    if ($type eq 'ruling' && (adopted_ruling_id() // '') ne $id) { return '该裁定未被当前估值采用' }
    if ($type eq 'scenario') {
        my ($rev, $mult) = split /,/, ($r->[5] // ''), 2;
        return ($r->[3] // '') . "（收入 $rev、倍数 $mult）";
    }
    return $r->[3];
}

sub placeholder_render { # <text with placeholders> -> the text with every placeholder replaced
    my ($text) = @_;
    $text =~ s/\{\{(facts|claims|judgments):([^{}]+)\}\}/
        $1 eq 'facts' ? fact_cell($FACT{ $2 } || ['', 'n.d.', '-', '-', '-', '-', '-', '-'])
        : $1 eq 'claims' ? claim_cell($2) : judg_cell($2)/ge;
    return $text;
}

sub placeholder_mask { # <text with placeholders> -> the text with every placeholder replaced by a marker,
    # so the checks see only the numbers the model wrote itself
    my ($text) = @_;
    $text =~ s/\{\{[A-Za-z]+:[^{}]+\}\}/\x01/g;
    return $text;
}

sub validate_placeholders { # <text> -> refuses when the shape is not one of the three, or a reference
    # names nothing (or something superseded)
    my ($text) = @_;
    my $rest = $text;
    my @ph;
    while ($rest =~ s/\{\{([A-Za-z]+):([^{}]+)\}\}//) { push @ph, [$1, $2] }
    refuse('占位引用的写法不对（只有 {{facts:键}}、{{claims:c 编号}}、{{judgments:编号}} 三种），拒绝登记')
        if $rest =~ /\{\{|\}\}/;
    for my $ph (@ph) {
        my ($ns, $ref) = @$ph;
        if ($ns eq 'facts') {
            refuse("占位引用指向不存在的事实键：$ref，拒绝登记") unless $FACT{$ref};
        }
        elsif ($ns eq 'claims') {
            refuse("占位引用指向不存在的主张编号：$ref，拒绝登记") unless $ref =~ /\Ac[0-9]{2}\z/ && $CLAIM{$ref};
        }
        elsif ($ns eq 'judgments') {
            refuse("占位引用指向不存在的判断编号：$ref，拒绝登记") unless $ref =~ /\A[tesabrvx][0-9]{2}\z/ && $JUDG{$ref};
            refuse("占位引用指向已被取代的行：$ref，拒绝登记") if superseded_p($JUDG{$ref});
            refuse("裁定 $ref 未被当前估值采用，拒绝登记") if ($JUDG{$ref}[1] // '') eq 'ruling'
                && (adopted_ruling_id() // '') ne $ref;
        }
        else {
            refuse("占位引用的写法不在三种之内：{{$ns:$ref}}，拒绝登记");
        }
    }
    return;
}

# ---------------------------------------------------------------- rendering

sub kv_table { # <header words> <rows of cells> -> the lines of a pipe table
    my ($header, @rows) = @_;
    my @lines = ('| ' . join(' | ', @$header) . ' |', '|' . join('|', map {'---'} @$header) . '|');
    push @lines, '| ' . join(' | ', @$_) . ' |' for @rows;
    return @lines;
}

sub brief_money { # USD number -> 亿 / 万 / 美元
    my ($n) = @_;
    return '—' unless defined $n;
    my $a = abs($n);
    return sprintf('%.2f 亿', $n / 1e8) if $a >= 1e8;
    return sprintf('%.2f 万', $n / 1e4) if $a >= 1e4;
    return sprintf('%.2f 美元', $n);
}

sub brief_mult { # multiple -> one-decimal 倍
    my ($n) = @_;
    return '—' unless defined $n;
    return sprintf('%.1f 倍', $n);
}

sub brief_num { # <fact key> -> display without [测算]/[披露]
    my ($k) = @_;
    my $r = $FACT{$k};
    return '—' unless $r;
    return 'n.d.' if ($r->[1] // '') eq 'n.d.';
    my $u = $r->[2] // '';
    my $n = num_of($r->[1]);
    return brief_money($n) if $u eq 'USD' && defined $n;
    return brief_mult($n) if $u eq '倍' && defined $n;
    return num_unit($r->[1], $u);
}

sub peer_display_name { # peers.tsv CoinGecko id -> short uppercase label for tables
    my ($cg) = @_;
    $cg //= '';
    return '—' if $cg eq '';
    my $s = $cg;
    $s =~ s/-protocol\z//i;
    $s =~ s/_/ /g;
    return uc($s);
}

sub peer_excluded_reason { # <$pid> -> verbatim exclude reason from facts row peer_excluded_<pid>, or ''
    my ($pid) = @_;
    my $r = $FACT{"peer_excluded_$pid"};
    return '' unless $r && ($r->[1] // '') eq '1';
    my $note = $r->[7] // '';
    return $1 if $note =~ /exclude_reason=(.+)\z/s;
    return $note;
}

sub peer_leg_stale { # <$pid> <$leg> -> 1 when this leg's booked multiple was flagged stale by valuation
    my ($pid, $leg) = @_;
    return 0 unless $leg eq 'fees' || $leg eq 'revenue' || $leg eq 'holders_revenue';
    my $r = $FACT{"${pid}_mult_$leg"};
    return ($r && ($r->[7] // '') =~ /序列陈旧，未进中位/) ? 1 : 0;
}

sub peer_aggregate_mult { # <fees|revenue|holders_revenue|tvl> -> ($value, $n) of sum(mcap)/sum(denominator) over valid peers
    # Each peer with valid mcap and multiple m has leg denominator mcap/m (annual flow or TVL). Dividing
    # summed mcap by summed denominators over the SAME peer set gives the group aggregate multiple for
    # that leg without touching window-specific flow keys. A mcap-weighted mean of multiples (old formula)
    # instead weights by mcap twice and pushed 市值加权 above peers just because one giant had a huge P/S.
    # Peers excluded via peer exclude and stale legs of this leg stay out, matching peer_medians.
    my ($leg) = @_;
    my ($mcsum, $dsum, $n) = (0, 0, 0);
    for my $p (peers_rows($run)) {
        my $pid = $p->[0];
        next if peer_excluded_reason($pid) ne '';
        next if peer_leg_stale($pid, $leg);
        my $mc = num_of(($FACT{"${pid}_market_cap"} // [])->[1]);
        my $m  = num_of(($FACT{"${pid}_mult_$leg"} // [])->[1]);
        next unless defined $mc && $mc > 0 && defined $m && $m > 0;
        $mcsum += $mc;
        $dsum += $mc / $m;
        $n++;
    }
    return (undef, $n) unless $mcsum > 0 && $dsum > 0;
    return ($mcsum / $dsum, $n);
}

sub peer_exclusion_code { # <$pid> -> reason_code from peer_excluded_<pid> note when recorded, else ''
    my ($pid) = @_;
    my $r = $FACT{"peer_excluded_$pid"};
    return '' unless $r && ($r->[1] // '') eq '1';
    my $note = $r->[7] // '';
    return $1 if $note =~ /\Areason_code=([^;]+);/;
    return '';
}

sub peer_exclusion_bullets { # script bullets naming excluded peers (with reasons) and stale legs
    my (@ex, @st);
    for my $p (peers_rows($run)) {
        my $pid = $p->[0];
        my $why = peer_excluded_reason($pid);
        if ($why ne '') {
            my $code = peer_exclusion_code($pid);
            if ($code eq 'other') {
                push @ex, "$pid（理由码 other·兜底待人工复核：$why）";
            }
            elsif ($code ne '') {
                push @ex, "$pid（理由码 $code：$why）";
            }
            else {
                push @ex, "$pid（$why）"; # legacy marker rows without reason_code keep their format
            }
        }
        next if $why ne '';
        for my $leg (qw(fees revenue holders_revenue)) {
            next unless peer_leg_stale($pid, $leg);
            my %lbl = (fees => '费用', revenue => '收入', holders_revenue => '持币人收入');
            push @st, "$pid $lbl{$leg}腿";
        }
    }
    my @out;
    push @out, '- 同业未入样（口径排除）：' . join('、', @ex) . '（不进入同业中位、市值加权与第一法倍数样本，单家倍数仅作展示）。' if @ex;
    push @out, '- 未入样（序列陈旧）：' . join('、', @st) . '腿（as_of 距主体同窗过旧，该腿不计入中位与市值加权，已在对应单元格标注「陈旧未入样」）。' if @st;
    return @out;
}

sub leg_peer_n { # <fees|revenue|holders_revenue|tvl> -> peers behind peer_median_mult_<leg> (its note's peer list; else non-n.d. non-stale rows)
    my ($leg) = @_;
    my $r = $FACT{"peer_median_mult_$leg"} or return undef;
    my $note = $r->[7] // '';
    if ($note =~ /同业\s*(\d+)\s*个（([^）]*)）/) {
        my @ids = grep { length } split /\s*,\s*/, $2;
        return scalar @ids;
    }
    my ($inp) = $note =~ /inputs:\s*([^；]+)/;
    if (defined $inp) {
        my @ids = grep { /\A(p[0-9]{2})_mult_\Q$leg\E\z/ } split /\s*,\s*/, $inp;
        return scalar @ids if @ids;
    }
    my $n = 0;
    for my $p (peers_rows($run)) {
        my $f = $FACT{"$p->[0]_mult_$leg"} or next;
        next if ($f->[1] // '') eq 'n.d.';
        next if ($f->[7] // '') =~ /序列陈旧，未进中位/;
        $n++;
    }
    return $n;
}

sub brief_leg_median { # median multiple with its own leg's peer count (fees may have 3 peers, revenue only 2)
    my ($leg) = @_;
    my $cell = brief_num("peer_median_mult_$leg");
    return $cell if $cell eq 'n.d.' || $cell eq '—';
    my $n = leg_peer_n($leg);
    return defined $n ? "$cell（n=$n）" : $cell;
}

sub basis_text { # <peers.tsv row (id, cg_id, slug, basis)> -> single-line basis text (verbatim apart from collapsed whitespace)
    my ($p) = @_;
    my $b = $p->[3] // '';
    $b =~ s/[\r\n\t]+/ /g;
    $b =~ s/^\s+|\s+$//g;
    return $b ne '' ? $b : '未填写';
}

sub peer_basis_bullets { # one line per peer quoting peers.tsv basis: caliber confidence lives there, not in a re-invented field
    my @out;
    for my $p (peers_rows($run)) {
        push @out, '- ' . ($p->[0] // '') . ' ' . peer_display_name($p->[1]) . ' basis：' . basis_text($p);
    }
    return @out;
}

sub peer_comps_table { # subject + peers + median (with leg sample counts) + aggregate multiples
    my $subj = scope_value('ticker') // scope_value('coingecko_id') // '主体';
    $subj = peer_display_name($subj);
    my @peers = peers_rows($run);
    my @rows = ([
        $subj,
        brief_num('market_cap'),
        brief_num('mult_fees'),
        brief_num('mult_revenue'),
        brief_num('mult_holders_revenue'),
        brief_num('mult_tvl'),
    ]);
    for my $p (@peers) {
        my ($pid, $cg) = ($p->[0], $p->[1]);
        my $excl = peer_excluded_reason($pid);
        my $cell_for = sub {
            my ($leg) = @_;
            my $s = brief_num("${pid}_mult_$leg");
            return $s if $s eq '—' || $s eq 'n.d.';
            return "$s（未入样）" if $excl ne '';
            return "$s（陈旧未入样）" if peer_leg_stale($pid, $leg);
            return $s;
        };
        push @rows, [
            peer_display_name($cg),
            brief_num("${pid}_market_cap"),
            $cell_for->('fees'),
            $cell_for->('revenue'),
            $cell_for->('holders_revenue'),
            $cell_for->('tvl'),
        ];
    }
    if (@peers) {
        push @rows, [
            '同业中位',
            '—',
            brief_leg_median('fees'),
            brief_leg_median('revenue'),
            brief_leg_median('holders_revenue'),
            brief_leg_median('tvl'),
        ];
        my ($wf, $nf) = peer_aggregate_mult('fees');
        my ($wr, $nr) = peer_aggregate_mult('revenue');
        my ($wh, $nh) = peer_aggregate_mult('holders_revenue');
        my ($wt, $nt) = peer_aggregate_mult('tvl');
        my $agg = sub { my ($v, $n) = @_; defined $v ? brief_mult($v) . "（n=$n）" : 'n.d.' };
        push @rows, [
            '市值加权',
            '—',
            $agg->($wf, $nf),
            $agg->($wr, $nr),
            $agg->($wh, $nh),
            $agg->($wt, $nt),
        ];
    }
    return kv_table(['资产', '市值', '费用倍数', '收入倍数', '持币人收入倍数', 'TVL倍数'], @rows);
}

sub peer_noninclusion_bullets { # per-peer reasons a peer is absent from window fees samples (main + short windows)
    my @peers = peers_rows($run);
    return () unless @peers;
    my $def = default_window();
    my $dsuf = $def eq '365d' ? '1y' : $def;
    my @wins = (["主窗 $def", 'peer_median_mult_fees', $dsuf]);
    push @wins, ["30d", 'compare_30d_peer_median_mult_fees', '30d'] unless $def eq '30d';
    push @wins, ["90d", 'compare_90d_peer_median_mult_fees', '90d'] unless $def eq '90d';
    my (%sample_of, %stale_of);
    for my $w (@wins) {
        my $r = $FACT{ $w->[1] } or next;
        my $note = $r->[7] // '';
        my %s;
        if (($r->[1] // '') ne 'n.d.' && $note =~ /同业 \d+ 个（([^）]+)）/) {
            $s{$_} = 1 for grep { /\Ap[0-9]+\z/ } split /,/, $1;
        }
        $sample_of{ $w->[1] } = \%s;
        my %st;
        if ($note =~ /剔除陈旧:\s*([^）]+)/) {
            for my $tok (split /,/, $1) {
                $tok =~ s/^\s+|\s+$//g;
                $st{$tok} = 1 if $tok ne '';
            }
        }
        $stale_of{ $w->[1] } = \%st;
    }
    return () unless exists $sample_of{ $wins[0]->[1] };
    my @out;
    for my $p (@peers) {
        my $pid = $p->[0] // '';
        next if peer_excluded_reason($pid) ne '';
        my @miss;
        for my $w (@wins) {
            next unless exists $sample_of{ $w->[1] };
            my $s = $sample_of{ $w->[1] };
            next if $s->{$pid};
            my $wl = $w->[0];
            my $fd = $FACT{"${pid}_fees_$w->[2]"};
            if ($stale_of{ $w->[1] }{$pid}) {
                my $d = ($fd && ($fd->[5] // '') ne '') ? substr($fd->[5], 0, 10) : '-';
                push @miss, "$wl 费用序列陈旧未入样（as_of $d）";
            }
            elsif (!$fd || ($fd->[1] // '') eq 'n.d.') {
                my $why = $fd ? ($fd->[7] // 'n.d.') : '未取数';
                $why =~ s/[\r\n]+/ /g;
                push @miss, "$wl 费用未入样（$why）";
            }
            else {
                push @miss, "$wl 费用未入样（未被计入该窗中位样本，见对应倍数 note）";
            }
        }
        push @out, "- 同业未入样原因（$pid，分窗核对）：" . join('；', @miss) if @miss;
    }
    return @out;
}

sub peer_comps_brief_section { # BRIEF ## 同业对照
    my @peers = peers_rows($run);
    my @out = ('## 同业对照', '');
    if (@peers) {
        my $names = join('、', map { peer_display_name($_->[1]) } @peers);
        my $n = scalar @peers;
        # no hardcoded 「同赛道可比」: shortlist peers can differ in fee caliber (lease fees vs burn vs staking yield)
        push @out,
            "- 对照集：$names（$n 家，按短名单登记，非市值榜）。",
            "- 口径：市值 ÷ 近一年费用 / 收入 / 持币人收入 / TVL（主窗）。",
            "- 主结论第一法用同业中位；市值加权是该腿有效同业「市值合计 ÷ 分母合计」的整体倍数（非各倍数的加权平均）；括号 n 为该格实际入样同业数，未入样与陈旧腿不计入。";
        push @out, "- 样本偏少（登记 $n 家）：以个股倍数与实际入样 n 为准，聚合行只作摘要。" if $n < 5;
    }
    else {
        push @out, '- （尚未登记同业；下表仅主体自身倍数）';
    }
    my @basis = peer_basis_bullets();
    my @exb = peer_exclusion_bullets();
    push @out, '', peer_comps_table();
    push @out, '', @basis if @basis;
    push @out, @exb if @exb;
    push @out, peer_noninclusion_bullets();
    my $spw = peer_spread_warning();
    push @out, "- $spw" if $spw ne '';
    push @out, exclusion_counterfactual_bullets();
    return @out;
}

sub ann_rev_disp { # annual revenue USD -> 万 / 亿美元/年 (always carries /年 so it is not read as a window sum)
    my ($v) = @_;
    return 'n.d.' unless defined $v;
    my $a = abs($v);
    return sprintf('%.2f 亿美元/年', $v / 1e8) if $a >= 1e8;
    return sprintf('%.2f 万美元/年', $v / 1e4) if $a >= 1e4;
    return sprintf('%.2f 美元/年', $v);
}

sub scenario_sensitivity_section { # BRIEF: TP sensitivity table, not static prose dump
    my @out = ('## 情景敏感度', '');
    my @sc = current_of_type('scenario');
    unless (@sc) {
        push @out, '- （未登记悲观/中性/乐观情景）';
        return @out;
    }
    my $def = default_window();
    my %suf = ('30d' => '30d', '90d' => '90d', '365d' => '1y');
    my %days_of = ('30d' => 30, '90d' => 90, '365d' => 365);
    my $rev_key = 'revenue_' . ($suf{$def} // '1y');
    my $base_win = num_of(($FACT{$rev_key} // [])->[1]);
    # valuation annualizes short-window revenue as flow × 365 / days; the scenario scaling base must
    # use that annualized number, never the raw 30d/90d window sum (which understated it by days/365).
    my $base_rev = defined $base_win ? $base_win * 365 / ($days_of{$def} // 365) : undef;
    my $base_disp = ann_rev_disp($base_rev);
    # Make the multiplication base explicit next to the prose assumption: scaling tp_target by a ratio
    # scales default-window annual revenue (revenue_1y on 365d), not the latest 30d run-rate.
    push @out, '- 对主目标价做收入×倍数杠杆试算；「隐含年化收入」= 缩放基数（默认窗 ' . $def . ' 年化收入 '
        . $base_disp . '）× 该档收入比例，用来核对文字假设与实际缩放是否一致。到点用路标核对，不是时间序列预测。';
    my $price = num_of(($FACT{price} // [])->[1]);
    my %lab = (bear => '悲观', base => '中性', bull => '乐观');
    my %tpk = (bear => 'tp_bear', base => 'tp_base', bull => 'tp_bull');
    my %by;
    for my $r (@sc) {
        my $text = $r->[3] // '';
        my ($tag) = $text =~ /\A(bear|base|bull)/;
        next unless $tag;
        my $asum = $text;
        # fullwidth colon is UTF-8 EF BC 9A — do not put it in a [] class (splits into bytes)
        $asum =~ s/\A(?:bear|base|bull)(?::|\xEF\xBC\x9A)\s*//;
        my ($rr) = split /,/, ($r->[5] // '');
        $by{$tag} = [ $asum, num_of($rr) ];
    }
    my @rows;
    for my $tag (qw(bear base bull)) {
        next unless exists $by{$tag} || $FACT{ $tpk{$tag} };
        my $asum = $by{$tag} ? $by{$tag}[0] : '—';
        my $rr = $by{$tag} ? $by{$tag}[1] : undef;
        my $imp_rev = (defined $base_rev && defined $rr) ? ann_rev_disp($base_rev * $rr) : 'n.d.';
        # do not byte-substr Chinese — that splits UTF-8; keep the full assumption cell
        my $fk = $tpk{$tag};
        my $tp_s = brief_num($fk);
        my $tn = num_of(($FACT{$fk} // [])->[1]);
        my $up = '—';
        $up = sprintf('%+.1f%%', ($tn / $price - 1) * 100)
            if defined $tn && defined $price && $price > 0;
        push @rows, [ $lab{$tag}, $asum, $imp_rev, $tp_s, $up ];
    }
    push @out, '', kv_table(['档', '经营假设', '隐含年化收入', '隐含目标价', '较现价'], @rows) if @rows;
    return @out;
}

sub mult_row_label { # facts key for a multiple -> human label (REPORT ch5)
    my ($k) = @_;
    return $k unless defined $k;
    if ($k =~ /\Apeer_median_mult_(.+)\z/) {
        my %leg = (fees => '费用', revenue => '收入', tvl => 'TVL',
                   fees_fdv => '费用(FDV)', revenue_fdv => '收入(FDV)', tvl_fdv => 'TVL(FDV)',
                   holders_revenue => '持币人收入', holders_revenue_fdv => '持币人收入(FDV)');
        return '同业中位 · ' . ($leg{$1} // $1);
    }
    if ($k =~ /\A(p[0-9]{2})_mult_(.+)\z/) {
        my ($pid, $leg) = ($1, $2);
        my ($peer) = grep { ($_->[0] // '') eq $pid } peers_rows($run);
        my $name = $peer ? peer_display_name($peer->[1]) : $pid;
        my %leg = (fees => '费用', revenue => '收入', tvl => 'TVL',
                   fees_fdv => '费用(FDV)', revenue_fdv => '收入(FDV)', tvl_fdv => 'TVL(FDV)',
                   holders_revenue => '持币人收入', holders_revenue_fdv => '持币人收入(FDV)');
        return "$name · " . ($leg{$leg} // $leg);
    }
    if ($k =~ /\Amult_(.+)\z/) {
        my $subj = peer_display_name(scope_value('ticker') // scope_value('coingecko_id') // '主体');
        my %leg = (fees => '费用', revenue => '收入', tvl => 'TVL',
                   fees_fdv => '费用(FDV)', revenue_fdv => '收入(FDV)', tvl_fdv => 'TVL(FDV)',
                   holders_revenue => '持币人收入', holders_revenue_fdv => '持币人收入(FDV)');
        return "$subj · " . ($leg{$1} // $1);
    }
    return $k;
}

sub fg_cell { # <key> [with band]: the reading cell of the sentiment table. A row the ledger does not hold
    # (a run made before the reading existed) reads 未入账, an n.d. row carries its reason
    my ($k, $with_band) = @_;
    my $r = $FACT{$k};
    return 'n.d.（未入账）' unless $r;
    return nd_disp($r->[7]) if $r->[1] eq 'n.d.';
    my $v = display_num($r->[1], $r->[2] // '点');
    if ($with_band) {
        my $c = $FACT{fear_greed_class};
        $v .= '（' . ($FG_BAND{ $c->[1] } // $c->[1]) . '）' if $c && $c->[1] ne 'n.d.';
    }
    return $v;
}
sub fg_day { # <key> -> the UTC day of that reading, '-' when it has none
    my ($k) = @_;
    my $r = $FACT{$k};
    return $r && $r->[1] ne 'n.d.' && ($r->[5] // '') =~ /\A(\d{4}-\d{2}-\d{2})/ ? $1 : '-';
}
sub sentiment_lines { # the chapter 4 block: the market's reading, and what it is not. The index is the whole
    # crypto market's and is built from price, volume and the like, so it neither describes the asset nor
    # stands apart from the table above it
    return ('市场情绪：全市场的恐惧与贪婪指数（Alternative.me 口径，0 极度恐惧到 100 极度贪婪），不是本资产的情绪；'
          . '它的输入含价格与成交，与上表不相互独立；只供观察，不进估值与评级。',
            '', kv_table(['项', '读数', '截至日'],
                ['最新读数', fg_cell('fear_greed', 1), fg_day('fear_greed')],
                ['7 天前', fg_cell('fear_greed_7d_ago'), fg_day('fear_greed_7d_ago')],
                ['较 7 天前的变化', fg_cell('fear_greed_chg_7d'), '-'],
                ['近 30 天均值', fg_cell('fear_greed_avg_30d'), '-']));
}

sub scope_value { # <key> -> the value of that scope.tsv row, undef when absent
    my ($key) = @_;
    for my $r (read_tsv("$run/scope.tsv")) { return $r->[1] if ($r->[0] // '') eq $key }
    return undef;
}

sub coverage_states { # -> (category -> 有记录 | 检索范围内未发现 | 源不可用 | 未覆盖): a finding row
    # counts as 有记录, a coverage row carries its state, and a script row only while the facts still
    # support it — the same reading the risk stage's coverage table uses
    my ($beta, $corr, $vol) = (num_of(($FACT{beta_90d} // [])->[1]),
                               num_of(($FACT{corr_90d} // [])->[1]),
                               num_of(($FACT{volume_24h} // [])->[1]));
    my %scriptable;
    $scriptable{correlation} = 1 if defined $beta && defined $corr;
    $scriptable{liquidity} = 1 if defined $vol;
    my %has;
    for my $r (risks_rows($run)) {
        next unless grep { $_ eq ($r->[0] // '') } @CATS;
        $has{ $r->[0] }{ $r->[1] // '' } = 1;
    }
    my %out;
    for my $c (@CATS) {
        $out{$c} = $has{$c}{'有记录'} ? '有记录'
            : $has{$c}{'检索范围内未发现'} ? '检索范围内未发现'
            : $has{$c}{'源不可用'} ? '源不可用'
            : $scriptable{$c} ? '有记录' : '未覆盖';
    }
    return %out;
}

sub coverage_note { # <category> <state>: the 说明 cell of the chapter 9 coverage table. Chapter 7 carries
    # every finding with its source, severity and theses; here a category says how many rows it has, a
    # coverage row says what was checked, and an uncovered category says why nothing is there.
    my ($cat, $state) = @_;
    my @rows = grep { ($_->[0] // '') eq $cat } risks_rows($run);
    my $n = grep { ($_->[1] // '') eq '有记录' } @rows;
    return "$n 条记录，见第 7 章" if $n;
    my ($cover) = grep { ($_->[1] // '') ne '有记录' } @rows;
    return $cover->[2] if $cover && ($cover->[2] // '') ne '';
    my %script_key = (correlation => 'beta_90d、corr_90d', liquidity => 'volume_24h');
    if (my $keys = $script_key{$cat}) {
        return $state eq '有记录' ? "行情脚本已算（$keys），未登记为发现或覆盖"
                                  : "行情脚本可算（$keys），本运行未入账";
    }
    return '未登记发现，也未登记覆盖';
}

sub chapter_lines { # the lines of chapters 1 to 9, the blocks of the report before its sources
    my @blocks;
    push @blocks, [ "# $QUESTION" ];

    for my $n (1 .. 7) {
        my @lines = ('## ' . $n . '. ' . $HEAD{$n});
        my $text = $NARR{$n};
        if (defined $text && $text ne '') { push @lines, '', placeholder_render($text) }
        if ($n == 1) {
            my @rows;
            my ($rating) = reverse current_of_type('rating');
            push @rows, ['估值评级（不等于入场信号）', $rating->[3]] if $rating;
            # band legend lives here, not inside the rating judgment text (BRIEF stays short)
            push @rows, ['评级口径', '买入 >15% · 增持 5-15% · 中性 -5-5% · 减持 <-5%（较现价的目标空间）']
                if $rating && ($rating->[3] // '') !~ /\A无法评级/;
            for my $k (qw(price tp_target upside_base tp_bear tp_base tp_bull)) {
                my $r = $FACT{$k};
                push @rows, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            my $as_of = scope_value('as_of');
            push @rows, ['数据截至', $as_of] if defined $as_of;
            push @lines, '', kv_table(['项目', '值'], @rows) if @rows;
            # same multi-horizon block as BRIEF ## 结论 — script-rendered, not model prose
            push @lines, '', multi_horizon_lines();
        }
        elsif ($n == 2) {
            my @rows;
            for my $k (qw(ticker name coingecko_id currency as_of llama_slug)) {
                my $v = scope_value($k);
                push @rows, [$k, $v] if defined $v;
            }
            push @lines, '', kv_table(['键', '值'], @rows) if @rows;
            my @scale;
            for my $k (qw(tvl market_cap fdv volume_24h)) {
                my $r = $FACT{$k};
                push @scale, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            push @lines, '', kv_table(['项目', '值'], @scale) if @scale;
            my @flow;
            for my $w (['30d', '30 天'], ['90d', '90 天'], ['1y', '365 天']) {
                push @flow, [$w->[1], map { $FACT{$_} ? fact_cell($FACT{$_}) : 'n.d.（未入账）' }
                             map { "${_}_$w->[0]" } qw(fees revenue holders_revenue)];
            }
            push @lines, '', kv_table(['窗口', '用户费用', '协议收入', '持币人收入（数据源口径）'], @flow),
                '', '持币人收入不是回购成交，提议或预算不等于买入。';
            my @buybacks = map { claim_cell($_->[0]) }
                grep { ($_->[1] // '') eq 'buyback_execution' && ($_->[5] // '') eq '已确认' } claims_rows($run);
            push @lines, '', @buybacks ? ('已核验的回购执行凭证：', map { "- $_" } @buybacks) : ('实际回购未核实。');
        }
        elsif ($n == 3) {
            my @rows;
            for my $k (qw(circ_supply total_supply max_supply non_circulating)) {
                my $r = $FACT{$k};
                push @rows, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            push @lines, '', kv_table(['项目', '值'], @rows) if @rows;
            my @claims = map { [ ($_->[1] // ''), ($_->[2] // ''), ($_->[5] // ''), ($_->[9] // '-') ] } claims_rows($run);
            push @lines, '', kv_table(['主题', '主张', '核验状态', '标注'], @claims) if @claims;
        }
        elsif ($n == 4) {
            push @lines, '', '价格与相对强弱用于观察结构和入场时机；它们不代表情绪或仓位。';
            my @rows;
            for my $k (@DERIVED_KEYS) {
                my $r = $FACT{$k} or next;
                my $unit = $UNIT_WORD{ $r->[2] } // $r->[2];
                if ($r->[1] eq 'n.d.') { push @rows, [$k, nd_disp($r->[7]), $unit, '-'] }
                else { push @rows, [$k, display_num($r->[1], $r->[2] // ''), $unit, '[测算]'] }
            }
            push @lines, '', kv_table(['项', '值', '单位', '出处'], @rows) if @rows;
            push @lines, '', sentiment_lines();
        }
        elsif ($n == 5) {
            my $days = $FACT{valuation_window_days} ? $FACT{valuation_window_days}[1] : '';
            if (my $suffix = {30 => '30d', 90 => '90d', 365 => '1y'}->{$days}) {
                my $basis = $days == 365 ? '近 365 天实绩' : "近 $days 天之和 × 365 / $days（年化）";
                push @lines, '', "估值历史口径：$basis；目标期限：未来 12 个月。第一法用费用、收入和 TVL（截面）；第二法用 holder_share 折算的持有人经济流与同业持币人收入倍数。";
                my @inputs;
                my %dates;
                for my $who (['主体', ''], map { ["$_->[0]（$_->[1]）", "$_->[0]_"] } peers_rows($run)) {
                    my @as_of;
                    for my $type (qw(fees revenue tvl)) {
                        my $key = $who->[1] . ($type eq 'tvl' ? $type : "${type}_$suffix");
                        my $r = $FACT{$key};
                        my $date = $r && $r->[1] ne 'n.d.' ? ($r->[5] // '-') : '-';
                        push @as_of, $date;
                        $dates{$type}{substr($date, 0, 10)} = 1 if $type ne 'tvl' && $date ne '-';
                    }
                    push @inputs, [$who->[0], @as_of];
                }
                push @lines, '', kv_table(['资产', '费用窗截至', '收入窗截至', 'TVL 截面'], @inputs);
                for my $type (qw(fees revenue)) {
                    my $d = $dates{$type} || {};
                    if (keys(%$d) > 1) {
                        push @lines, '提示：主体与同业的经营数据截止日不齐，不能声称是同日可比。';
                        last;
                    }
                }
                my $which = $FACT{tp_selected_method};
                if ($which && $which->[1] =~ /\A[12]\z/) { push @lines, "目标价采用第 $which->[1] 法。" }
                for my $pair ([30, 'compare_30d', '近 30 天年化对照'],
                              [90, 'compare_90d', '近 90 天年化对照'],
                              [365, 'compare_365d', '近 365 天实绩对照']) {
                    next if $days == $pair->[0];
                    my @side;
                    for my $m (1, 2) {
                        my $r = $FACT{"$pair->[1]_tp_method$m"};
                        push @side, ["第 $m 法", fact_cell($r)] if $r && $r->[1] ne 'n.d.';
                    }
                    push @lines, '', "$pair->[2]（不参与主目标价或评级）：",
                        kv_table(['方法', '单独对照'], @side) if @side;
                }
            }
            my @rows;
            for my $k (qw(tp_method1 tp_method1_fdv tp_method2 tp_target tp_divergence upside_base single_peer_ref_price)) {
                my $r = $FACT{$k};
                push @rows, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            push @lines, '', kv_table(['项目', '值'], @rows) if @rows;
            if ($FACT{single_peer_ref_price} && defined num_of($FACT{single_peer_ref_price}[1])) {
                push @lines, '- 单家参照折算价（非估值目标价）说明：仅 1 家有效同业时按其中位倍数折算的参考价；正式目标价与评级仍按规则 n.d. / 无法评级。';
            }
            my $adopted = adopted_ruling_id();
            my @rulings = map { [ $_->[0], $_->[3] ] }
                grep { defined $adopted && $_->[0] eq $adopted } current_of_type('ruling');
            push @lines, '', kv_table(['裁定', '分析判断（不是计算口径）'], @rulings) if @rulings;
            {
                # objective side-by-side numbers beside analyst ruling prose so prose cannot invert which is higher
                my $m1c = plain_fact_disp('tp_method1', 'money');
                my $m2c = plain_fact_disp('tp_method2', 'money');
                my $m1n = num_of(($FACT{tp_method1} // [])->[1]);
                my $m2n = num_of(($FACT{tp_method2} // [])->[1]);
                my $rel = (!defined $m1n || !defined $m2n) ? '有一法无结果，不作两法高低比较'
                    : (abs($m1n - $m2n) < 1e-12 ? '两法结果相同'
                    : ($m2n > $m1n ? '第 2 法高于第 1 法' : '第 1 法高于第 2 法'));
                push @lines, '- 两法数值核对（脚本按账本，供核对裁定文字方向）：第 1 法 ' . $m1c . '，第 2 法 ' . $m2c . "；$rel。";
            }
            # named comps first (readable), then the full multiple register with human labels
            if (peers_rows($run)) {
                my @exb = peer_exclusion_bullets();
                push @lines, '', '同业对照（主窗市值口径）：', peer_comps_table(),
                    '', '各家口径与可比依据（peers.tsv basis 原文）：', peer_basis_bullets();
                push @lines, @exb if @exb;
            }
            my $spw = peer_spread_warning();
            push @lines, "- $spw" if $spw ne '';
            my $hsw = holder_share_tier_warning();
            push @lines, "- $hsw" if $hsw ne '';
            {
                my $hstr = $FACT{valuation_holder_share_tier};
                if ($hstr && ($hstr->[1] // '') eq 'ok' && ($hstr->[7] // '') ne '') {
                    push @lines, '- ' . $hstr->[7];
                }
            }
            my @cf = exclusion_counterfactual_table_rows();
            if (@cf) {
                push @lines, '', '排除前后对照（假设 peer exclude 未生效，仅披露排除裁量影响，不作正式目标价）：',
                    kv_table(['项目', '正式（排除后）', '假设不排除'], @cf);
            }
            my @mults;
            for my $r (facts_rows($run)) {
                my $k = $r->[0] // '';
                next unless $k =~ /\A(?:mult_|p[0-9]{2}_mult_|peer_median_mult_)/;
                push @mults, [ mult_row_label($k), fact_cell($r), $r->[7] // '-' ];
            }
            push @lines, '', kv_table(['项目', '值', '输入与样本'], @mults) if @mults;
        }
        elsif ($n == 6) {
            # sensitivity table first (same numbers as BRIEF); scenario text + signposts follow
            my @sens = scenario_sensitivity_section();
            shift @sens; # drop the ## heading — chapter already titled
            push @lines, '', @sens;
            my @scen;
            for my $r (current_of_type('scenario')) {
                push @scen, judg_cell($r->[0]);
                for my $s (current_of_type('signpost')) {
                    push @scen, judg_cell($s->[0]) if ($s->[2] // '') eq $r->[0];
                }
            }
            push @lines, '', @scen if @scen;
            my %progress = (unknown => '进度未核实', proposed => '提议', approved => '通过', executed => '执行', impact => '已有可观测影响');
            my @events;
            for my $e (current_of_type('catalyst')) {
                next if ($e->[8] // '') eq '闸门';
                my $ref = $e->[10] // '-';
                push @events, [$e->[7], $e->[3], $progress{$e->[5] // ''} // '进度未核实', $e->[8],
                               $CLAIM{$ref} ? claim_cell($ref) : '未引用核验主张', $e->[4] // '-'];
            }
            if (@events) {
                push @lines, '', kv_table(['日期', '催化', '进度', '事件来源', '进度证据', '下一观测点'], @events);
            } else { push @lines, '', '催化：未登记（不代表已检索或没有事件）。' }

        }
        elsif ($n == 7) {
            my @rows = map { [ @{$_}[0 .. 5] ] } risks_rows($run);
            push @lines, '', kv_table(['类别', '状态', '说明', '来源', '严重度', '所影响的论点'], @rows) if @rows;
        }
        push @blocks, \@lines;
    }

    my @lines8 = ('## 8. 执行卡');
    my ($card) = reverse current_of_type('execution');
    if ($card) {
        push @lines8, '', $card->[3];
        my @segs = split /;/, ($card->[10] // ''), -1;
        my @fail = grep { /\As[0-9]{2}\z/ } split /,/, ($segs[1] // ''), -1;
        my ($recheck) = ($segs[2] // '') =~ /\A([a-z][0-9]{2})\z/;
        push @lines8, '', kv_table(['字段', '内容'],
            ['论点', judg_cell($card->[2])],
            ['入场区', $card->[4]],
            ['证伪位', $card->[5]],
            ['失效条件', @fail ? join('；', map { judg_cell($_) } @fail) : '-'],
            ['再评估', defined $recheck ? judg_cell($recheck) : '-'],
            ['依据', $card->[10]]);
    }
    else {
        push @lines8, '', '（尚未登记执行卡）';
    }
    push @blocks, \@lines8;

    my @lines9 = ('## 9. 覆盖范围与局限');
    my $tv = state_get($run, 'thesis_verify');
    $tv = '未核验' unless defined $tv && $tv ne '';
    my @waiting = map { $_->[0] } grep { ($_->[1] // '') eq 'assumption' && ($_->[11] // '') eq '待证据' } judgments_rows($run);
    my $nd = grep { ($_->[1] // '') eq 'n.d.' } facts_rows($run);
    my %cov = coverage_states();
    my @uncov = grep { $cov{$_} eq '未覆盖' } @CATS;
    push @lines9, '', '覆盖范围：核验 ' . $tv . '；待证据假设 ' . (@waiting ? join(',', @waiting) : '无')
        . '；n.d. 或源不可用的事实 ' . ($nd + 0) . ' 项；既无发现也无覆盖的类别 ' . (@uncov ? join(',', @uncov) : '无');
    # non-independent verification (源不可用 or ok（非独立）) must sit next to the coverage line
    push @lines9, $NON_INDEP_LINE if $tv =~ /\A源不可用/ || $tv eq 'ok（非独立）';
    push @lines9, $VERIFY_SCOPE_LINE if $tv =~ /\Aok/;
    push @lines9, '', emotion_coverage_sentence();
    my @stages = map { [ ($_->[0] // ''), ($_->[1] // '') ] } read_tsv("$run/state.tsv");
    push @lines9, '', kv_table(['阶段', '状态'], @stages);
    push @lines9, '', kv_table(['类别', '状态', '说明'],
        map { [ $_, $cov{$_}, coverage_note($_, $cov{$_}) ] } @CATS);
    push @blocks, \@lines9;

    return @blocks;
}

sub render_report { # the whole report from the ledger alone; no clock, so two renders match byte for byte
    my @blocks = chapter_lines();
    my $body = join("\n\n", map { join("\n", @$_) } @blocks);
    my %cited;
    $cited{"n$1"} = 1 while $body =~ /\[n([0-9]{2})\]/g;
    my @lines10 = ('## 10. 来源');
    for my $r (sources_rows($run)) {
        next unless $cited{ $r->[0] };
        push @lines10, "[$r->[0]] 〔" . ($r->[1] // '') . '〕' . ($r->[2] // '') . ' · ' . ($r->[3] // '')
            . ' · 发布日 ' . ($r->[4] // '') . '；检索于 ' . ($r->[5] // '') . ' · ' . ($r->[6] // '');
    }
    push @blocks, \@lines10;
    push @blocks, [$CLOSE_LINE];
    return join("\n\n", map { join("\n", @$_) } @blocks) . "\n";
}

# ---------------------------------------------------------------- the gate's checks

sub chapter_body { # <content> <n> -> the lines of chapter <n> of a rendered report (until the next ## line)
    my ($content, $n) = @_;
    my @out;
    my $on = 0;
    my $head = '## ' . $n . '. ';
    for my $l (split /\n/, $content) {
        if (index($l, $head) == 0) { $on = 1; next }
        next unless $on;
        last if $l =~ /\A## /;
        push @out, $l;
    }
    return @out;
}

sub sentences_of { # <text>: the sentences, split where a full stop ends one. The delimiters are
    # matched as whole sequences, not as a byte class: the file is read as bytes and a class of
    # multibyte marks would split inside a character
    my ($text) = @_;
    my @out;
    my $cur = '';
    my @parts = split /(。|！|？)/, $text, -1;
    while (@parts) {
        $cur .= shift @parts;
        if (@parts) { $cur .= shift @parts; push @out, $cur; $cur = '' }
    }
    push @out, $cur if $cur =~ /\S/;
    return @out;
}

sub ledger_has_number { # <written number> <unit word>: yes when the ledger holds a number that, rounded
    # to the written precision, equals the written one under that word (and its 万/亿 scales)
    my ($written, $word) = @_;
    my ($decimals) = $written =~ /\.([0-9]+)\z/ ? length($1) : 0;
    my $target = $written + 0;
    for my $r (facts_rows($run)) {
        my $v = num_of($r->[1]);
        next unless defined $v;
        my $entries = $CHECK_UNIT{ $r->[2] // '' } or next;
        for my $entry (@$entries) {
            my ($w, $scale) = @$entry;
            next unless $w eq $word;
            my $rounded = sprintf('%.*f', $decimals, $v / $scale) + 0;
            return 1 if abs($rounded - $target) <= 1e-9;
        }
    }
    return 0;
}

sub sentence_around { # <masked text> <offset> -> the sentence holding that offset, markers stripped.
    # The marks are matched as whole sequences (see sentences_of)
    my ($masked, $pos) = @_;
    my $prefix = substr($masked, 0, $pos);
    $prefix =~ s/.*(?:。|！|？)//s;
    my $rest = substr($masked, $pos);
    my ($tail) = $rest =~ /\A(.*?(?:。|！|？))/s;
    my $s = $prefix . (defined $tail ? $tail : $rest);
    $s =~ s/\x01//g;
    $s =~ s/\s+\z//;
    return $s if length($s) <= 40;
    $s = substr($s, 0, 40);
    # the file is read as bytes: a cut that lands inside a multi-byte character drops that half
    $s =~ s/(?:[\xC0-\xDF]|[\xE0-\xEF][\x80-\xBF]?|[\xF0-\xF7][\x80-\xBF]{0,2})\z//;
    return $s . '…';
}

sub check_judgment_numbers { # the numbers of the chapters' own text must be the ledger's (gate item 3)
    my @out;
    for my $n (1 .. 7) {
        my $text = $NARR{$n};
        next unless defined $text && $text ne '';
        for my $sentence (checkable_sentences($text)) {
            my $masked = placeholder_mask($sentence);
            while ($masked =~ /(-?[0-9]+(?:\.[0-9]+)?)\s*(亿美元|万美元|亿枚|万枚|美元|枚|%|倍)/g) {
                my ($num, $word) = ($1, $2);
                next if ledger_has_number($num, $word);
                push @out, "第 $n 章：「" . sentence_around($masked, $-[0]) . "」里的 $num $word 对不上账本"
                    . '——改法：换成 {{facts:<键>}} 这样的占位引用，或删掉；或在该句内标 [推断]';
            }
        }
    }
    return @out;
}

sub check_causal { # while |z_1d| < 2 (or it is n.d.) chapter 4 may not explain a move (gate item 6)
    my $text = $NARR{4};
    return () unless defined $text && $text ne '';
    return () if $text =~ /\[推断\]/;
    my $z = num_of(($FACT{z_1d} // [])->[1]);
    return () if defined $z && abs($z) >= 2;
    my $masked = placeholder_mask($text);
    my @out;
    for my $sent (sentences_of($masked)) {
        next unless $sent =~ /(因为|由于|导致)/;
        next unless $sent =~ /-?[0-9]+(?:\.[0-9]+)?\s*(美元|%)/;
        my $clean = $sent;
        $clean =~ s/\x01//g;
        push @out, "第 4 章在常态离散内替涨跌编了原因：「$clean」——改法：删掉因果句，或把这一段标为 [推断]";
    }
    return @out;
}

sub check_entry_against_target { # gate item: the card's entry zone must not top out above the target price
    my ($card) = reverse current_of_type('execution');
    return () unless $card;
    my $tp = $FACT{tp_target};
    return () unless $tp && ($tp->[1] // '') ne 'n.d.';
    my $target = num_of($tp->[1]);
    return () unless defined $target;
    my $e = $card->[4] // '';
    my ($lo, $hi) = $e =~ /\A(-?[0-9]+(?:\.[0-9]+)?)(?:-(-?[0-9]+(?:\.[0-9]+)?))?\z/;
    return () unless defined $lo;
    $hi = $lo unless defined $hi;
    my $top = num_of($lo) > num_of($hi) ? $lo : $hi;
    return () unless num_of($top) > $target;
    return ("执行卡入场区上沿 $top 高于目标价 $tp->[1]：不在自己给的目标价之上入场；"
            . "改 execution $run_id set --entry 或先改估值");
}

sub check_band { # every scenario a signpost, the rating word on its own band (gate item 5)
    my @out;
    my %has_sign;
    for my $r (judgments_rows($run)) {
        $has_sign{ $r->[2] } = 1 if ($r->[1] // '') eq 'signpost' && !superseded_p($r);
    }
    for my $r (current_of_type('scenario')) {
        push @out, "情景 $r->[0] 没有路标" unless $has_sign{ $r->[0] };
    }
    if ($FACT{valuation_window_days}) {
        my $target = $FACT{tp_target} ? num_of($FACT{tp_target}[1]) : undef;
        my $which = $FACT{tp_selected_method} ? $FACT{tp_selected_method}[1] : '';
        if (defined $target || $which =~ /\A[12]\z/) {
            my $key = "tp_method$which";
            my $expected = $which =~ /\A[12]\z/ && $FACT{$key} ? num_of($FACT{$key}[1]) : undef;
            push @out, '目标价与所采用方法不一致' unless defined $target && defined $expected && $target == $expected;
        }
        my ($ruling) = reverse current_of_type('ruling');
        if (my $adopted = adopted_ruling_id()) {
            push @out, '目标价与裁定选用方法不一致' unless $ruling && $ruling->[0] eq $adopted && $ruling->[5] eq $which;
        }
    }
    my ($rating) = reverse current_of_type('rating');
    if ($rating) {
        my $text = $rating->[3] // '';
        if ($text !~ /\A无法评级/) {
            if ($text =~ /\A(买入|增持|中性|减持)（目标空间 (-?[0-9]+(?:\.[0-9]+)?)%）/) {
                my ($word, $space) = ($1, $2 + 0);
                my $up = $FACT{upside_base} ? num_of($FACT{upside_base}[1]) : undef;
                push @out, '评级目标空间与账本 upside_base 不一致'
                    if $FACT{valuation_window_days} && (!defined $up || $up != $space);
                my $band = $space > 15 ? '买入' : $space >= 5 ? '增持' : $space >= -5 ? '中性' : '减持';
                push @out, "评级与评级带不一致（$rating->[0] 写 $word，目标空间 $space% 落在 $band 带）"
                    unless $word eq $band;
            }
            else {
                push @out, "评级与评级带不一致（$rating->[0] 的内容读不出档位与目标空间：$text）";
            }
        }
    }
    return @out;
}

sub check_stacked_units { # placeholders already carry Chinese units; a second unit word after the tag fails
    my ($content) = @_;
    my @out;
    push @out, '渲染结果出现叠写单位「倍 […] 倍」：占位已含单位，删掉手写的「倍」'
        if $content =~ /倍 \[[^\]]*\] 倍/;
    push @out, '渲染结果出现叠写单位「美元 […] 美元」：占位已含单位，删掉手写的「美元」'
        if $content =~ /美元 \[[^\]]*\] 美元/;
    push @out, '渲染结果出现叠写单位「枚 […] 枚」：占位已含单位，删掉手写的「枚」'
        if $content =~ /枚 \[[^\]]*\] 枚/;
    return @out;
}

sub emotion_coverage_sentence { # the one ch9 emotion/position line, shared with BRIEF
    my $fg = $FACT{fear_greed};
    if ($fg && $fg->[1] ne 'n.d.') {
        my $c = $FACT{fear_greed_class};
        my $band = $c && $c->[1] ne 'n.d.' ? '，' . ($FG_BAND{ $c->[1] } // $c->[1]) : '';
        my $shown = display_num($fg->[1], $fg->[2] // '点');
        return '情绪与仓位：情绪只取全市场的恐惧与贪婪指数（最新读数 ' . $shown . $band . '，截至 '
            . fg_day('fear_greed') . '；Alternative.me 口径，不是本资产的情绪）；资金费率与未平仓量未取，仓位未覆盖。';
    }
    my $why = $fg ? nd_disp($fg->[7]) : '未入账';
    return '情绪与仓位：未覆盖（恐惧与贪婪指数' . $why . '）；未取资金费率、未平仓量；不以价格强弱替代。';
}

# multi-horizon sensitivity: BRIEF ## 结论 and ch1 share one script block so a single unmarked 365d
# headline cannot pass as "the" target. Compare windows read compare_* keys already on the ledger;
# missing windows stay n.d. — no second valuation engine at render time.
sub default_window { # booked valuation window, else the pipeline default 365d
    my $d = $FACT{valuation_window_days} ? $FACT{valuation_window_days}[1] : undef;
    if (defined $d && $d =~ /\A(?:30|90|365)\z/) {
        return $d == 365 ? '365d' : "${d}d";
    }
    my $s = state_get($run, 'valuation_window');
    return $s if defined $s && $s =~ /\A(?:30|90|365)d\z/;
    return '365d';
}

sub window_basis_phrase { # <30d|90d|365d> -> one Chinese phrase for the default-window line
    my ($w) = @_;
    return '近一年实绩相对法' if $w eq '365d';
    return '近 30 天之和年化相对法' if $w eq '30d';
    return '近 90 天之和年化相对法' if $w eq '90d';
    return $w;
}

sub forced_short_reason { # -> note text when valuation_window_note is 被迫短窗, else ''
    my $r = $FACT{valuation_window_note};
    return '' unless $r && ($r->[1] // '') eq '被迫短窗';
    my $note = $r->[7] // '';
    return $note ne '' ? $note : '被迫短窗';
}

sub structure_peer_flow_n { # effective peer n for the 365d structure row
    my $def = default_window();
    if ($def eq '365d') {
        my $r = $FACT{valuation_peer_flow_n};
        return defined $r ? num_of($r->[1]) : undef;
    }
    my $r = $FACT{compare_365d_valuation_peer_flow_n};
    return defined $r ? num_of($r->[1]) : undef;
}

sub active_peer_flow_n { # effective peer n for fee/revenue multiples in the active valuation window
    my $r = $FACT{valuation_peer_flow_n};
    return defined $r ? num_of($r->[1]) : undef;
}

sub verify_dispute_bullets { # BRIEF 必须知道 lines when attested claims carry contested research votes
    my @out;
    my $st = state_get($run, 'thesis_verify_disputes');
    if (defined $st && $st ne '' && $st ne '-') {
        push @out, "核验争议：$st";
        return @out;
    }
    my @hits;
    for my $r (claims_rows($run)) {
        next unless ($r->[5] // '') eq '已确认';
        my $note = $r->[9] // '';
        next unless $note =~ /核验有争议票/;
        my $id = $r->[0] // '';
        my $snip = $r->[2] // '';
        $snip = length($snip) > 24 ? substr($snip, 0, 24) . '…' : $snip;
        push @hits, "$id（$snip）";
    }
    push @out, '核验争议：' . join('；', @hits) if @hits;
    return @out;
}

sub band_short_of { # upside % -> short band word only (no legend)
    my ($up) = @_;
    return '无法评级' unless defined $up;
    return $up > 15 ? '买入' : $up >= 5 ? '增持' : $up >= -5 ? '中性' : '减持';
}

sub selected_method_num { # 1 or 2 only from a numeric tp_selected_method with a numeric tp_target; else undef
    my $r = $FACT{tp_selected_method} or return undef;
    my $tp = $FACT{tp_target} or return undef;
    return undef unless defined num_of($tp->[1]);
    return ($r->[1] // '') =~ /\A[12]\z/ ? ($r->[1] + 0) : undef;
}

sub plain_money { # valued fact row or number string -> display USD without provenance tags
    my ($v) = @_;
    my $n = ref($v) eq 'ARRAY' ? num_of($v->[1]) : num_of($v);
    return undef unless defined $n;
    return num_unit(sprintf('%.10g', $n), 'USD');
}

sub plain_pct { # valued fact row or number -> display % without provenance tags
    my ($v) = @_;
    my $n = ref($v) eq 'ARRAY' ? num_of($v->[1]) : num_of($v);
    return undef unless defined $n;
    return display_num(sprintf('%.10g', $n), '%') . '%';
}

sub rating_short_label { # current rating row -> 买入|…|无法评级|-
    my ($rating) = reverse current_of_type('rating');
    return '-' unless $rating;
    my $t = $rating->[3] // '';
    return '无法评级' if $t =~ /\A无法评级/;
    return $1 if $t =~ /\A(买入|增持|中性|减持)/;
    my $up = $FACT{upside_base} ? num_of($FACT{upside_base}[1]) : undef;
    return band_short_of($up);
}

sub compare_prefix_tp { # <compare_30d|compare_90d|compare_365d> -> (tp_num|undef, nd_reason|undef)
    my ($prefix) = @_;
    my $m = selected_method_num() // 1;
    my $any;
    for my $try ($m, ($m == 1 ? (2) : (1))) {
        my $r = $FACT{"${prefix}_tp_method$try"} or next;
        $any = 1;
        return (undef, $r->[7] // '源不可用') if ($r->[1] // '') eq 'n.d.';
        my $n = num_of($r->[1]);
        return ($n, undef) if defined $n;
    }
    return (undef, "账本无 ${prefix}_tp_method*") unless $any;
    return (undef, "账本无可用的 ${prefix}_tp_method");
}

sub horizon_row_cells { # <30d|90d|365d> -> (tp_cell, upside_cell, band_cell)
    my ($window) = @_;
    my $def = default_window();
    my $price = $FACT{price} ? num_of($FACT{price}[1]) : undef;
    # structure row with peer n < 2 is not solid 实绩 — show n.d.（单同业情景）even if a TP was booked
    if ($window eq '365d') {
        my $n = structure_peer_flow_n();
        if (defined $n && $n < 2) {
            my $nd = "n.d.（单同业情景，n=$n）";
            return ($nd, $nd, 'n.d.');
        }
    }
    if ($window eq $def) {
        my $tp_r = $FACT{tp_target};
        my $up_r = $FACT{upside_base};
        my $tp_cell = !$tp_r ? 'n.d.（未入账）'
            : ($tp_r->[1] eq 'n.d.' ? nd_disp($tp_r->[7]) : (plain_money($tp_r) // 'n.d.（未入账）'));
        my $up_cell = !$up_r ? 'n.d.（未入账）'
            : ($up_r->[1] eq 'n.d.' ? nd_disp($up_r->[7]) : (plain_pct($up_r) // 'n.d.（未入账）'));
        my $band = rating_short_label();
        $band = 'n.d.' if $band eq '-' && (!$up_r || $up_r->[1] eq 'n.d.');
        return ($tp_cell, $up_cell, $band);
    }
    my $prefix = "compare_$window";
    my $has = grep { index($_, "$prefix\_") == 0 } keys %FACT;
    unless ($has) {
        my $nd = "n.d.（账本无 $prefix\_*）";
        return ($nd, $nd, 'n.d.');
    }
    my ($tpn, $why) = compare_prefix_tp($prefix);
    if (!defined $tpn) {
        my $nd = nd_disp($why);
        return ($nd, $nd, 'n.d.');
    }
    my $tp_cell = plain_money($tpn) // 'n.d.（源不可用）';
    if (!defined $price || $price == 0) {
        return ($tp_cell, 'n.d.（缺：price）', 'n.d.');
    }
    my $up = sprintf('%.4f', ($tpn - $price) / $price * 100);
    return ($tp_cell, plain_pct($up), band_short_of($up + 0));
}

sub multi_horizon_table { # 30/90/365 side-by-side rows; shared by BRIEF and ch1 (业绩窗口, not holding period)
    # each [...] flattens horizon_row_cells' three cells into a five-column row
    return kv_table(['对照项', '业绩窗口', '目标价', '较现价', '评级'],
        ['短期', '30d 年化', horizon_row_cells('30d')],
        ['中期', '90d 年化', horizon_row_cells('90d')],
        ['结构', '365d 实绩', horizon_row_cells('365d')]);
}

sub main_conclusion_fields { # (band, tp_display, up_display) for the default window
    my $band = rating_short_label();
    my $tp = $FACT{tp_target}
        ? (($FACT{tp_target}[1] eq 'n.d.')
            ? nd_disp($FACT{tp_target}[7])
            : (plain_money($FACT{tp_target}) // '-'))
        : '-';
    my $up = $FACT{upside_base}
        ? (($FACT{upside_base}[1] eq 'n.d.')
            ? nd_disp($FACT{upside_base}[7])
            : (plain_pct($FACT{upside_base}) // '-'))
        : '-';
    return ($band, $tp, $up);
}

sub unsuitable_compare_windows { # list of 30d|90d whose compare TP note says 不宜解读
    my @out;
    for my $w (qw(30d 90d)) {
        for my $m (1, 2) {
            my $r = $FACT{"compare_${w}_tp_method$m"} or next;
            next unless ($r->[1] // '') eq 'n.d.';
            next unless ($r->[7] // '') =~ /不宜解读/;
            push @out, $w;
            last;
        }
    }
    return @out;
}

sub unsuitable_compare_bullets { # 必须知道 lines when short-window relative TPs were suppressed
    my @ws = unsuitable_compare_windows();
    return () unless @ws;
    return ('对照窗 ' . join('、', @ws)
        . ' 不宜解读：短窗同业倍数相对结构窗偏离过大，该期限目标价不展示；主结论仍跟默认窗。');
}

sub multi_horizon_lines { # ch1 block after the rating table: default labeled + side-by-side + one-liner
    my $def = default_window();
    my $basis = window_basis_phrase($def);
    my ($band, $tp, $up) = main_conclusion_fields();
    my $forced = forced_short_reason();
    my $def_line = "默认窗口：$def（$basis）";
    $def_line .= "；$forced" if $forced ne '';
    my $main = "主结论（默认窗 $def）：$band · 目标价 $tp · 空间 $up";
    $main .= " · $forced" if $forced ne '';
    return (
        $def_line,
        $main,
        '',
        multi_horizon_table(),
        '',
        "主结论跟默认窗 $def；表内其它窗口只作对照（窗口为业绩统计口径，非持有期），不作主结论。",
    );
}

sub brief_title { # one-line title: ticker when scoped, else the question
    my $ticker = scope_value('ticker');
    return "# $ticker" if defined $ticker && $ticker ne '';
    my $q = $QUESTION ne '' ? $QUESTION : $run_id;
    return "# $q";
}

sub plain_fact_disp { # <fact key> <money|pct> -> plain_money / plain_pct display, or 'n.d.（reason）' when n.d.
    my ($k, $kind) = @_;
    my $r = $FACT{$k} or return 'n.d.';
    if (($r->[1] // '') eq 'n.d.') {
        return nd_disp($r->[7]);
    }
    return ($kind eq 'money' ? plain_money($r) : plain_pct($r)) // 'n.d.';
}

sub brief_why_rows { # the <=3 non-withdrawn thesis rows printed under BRIEF ## 为何如此
    my @rows = grep { ($_->[1] // '') eq 'thesis' && ($_->[11] // '') !~ /\A已撤回（/ } judgments_rows($run);
    return @rows > 3 ? @rows[0 .. 2] : @rows;
}

sub thesis_unverified_claims { # claim ids cited by brief_why_rows still marked 未核验 (deduped, ordered)
    my %seen;
    my @out;
    for my $t (brief_why_rows()) {
        for my $tok (split /[\s,，;；]+/, ($t->[10] // '')) {
            next unless $tok =~ /\Ac[0-9]{2}\z/ && $CLAIM{$tok};
            next if $seen{$tok}++;
            push @out, $tok if ($CLAIM{$tok}->[5] // '') eq '未核验';
        }
    }
    return @out;
}

sub thesis_self_unchecked_claims { # claim ids cited by brief_why_rows marked 已确认 but only self + unchecked
    my %seen;
    my @out;
    for my $t (brief_why_rows()) {
        for my $tok (split /[\s,，;；]+/, ($t->[10] // '')) {
            next unless $tok =~ /\Ac[0-9]{2}\z/ && $CLAIM{$tok};
            next if $seen{$tok}++;
            push @out, $tok if ($CLAIM{$tok}->[5] // '') eq '已确认'
                && ($CLAIM{$tok}->[7] // '') eq 'unchecked' && ($CLAIM{$tok}->[8] // '') eq 'self';
        }
    }
    return @out;
}

sub primary_deviation_warning { # -> mandatory BRIEF line for valuation_primary_deviation warn/nd, or ''
    my $r = $FACT{valuation_primary_deviation};
    return '' unless $r;
    my $v = $r->[1] // '';
    my $note = $r->[7] // '';
    return "同业倍数偏离过大（短窗主窗与 365d 结构窗偏离过大，365d 锚有效同业 n<2）：$note"
        . ' —— 以上为同业倍数偏离过大警示，结论不宜作强结论' if $v eq 'warn';
    return "同业倍数偏离结构窗过大：$note" if $v eq 'n.d.';
    return '';
}

sub peer_spread_warning { # -> mandatory spread warning text when valuation_peer_spread is warn, else ''
    my $r = $FACT{valuation_peer_spread};
    return '' unless $r && ($r->[1] // '') eq 'warn';
    return $r->[7] // '';
}

sub holder_share_tier_warning { # -> holder_share tier soft-band deviation note when warn, else ''
    my $r = $FACT{valuation_holder_share_tier};
    return '' unless $r && ($r->[1] // '') eq 'warn';
    return $r->[7] // '';
}

sub counter_active { # -> 1 when no_exclude_* holds a real counterfactual (a peer is excluded), else 0
    my $r = $FACT{no_exclude_tp_method1};
    return ($r && ($r->[1] // '') ne '-') ? 1 : 0;
}

sub counter_disp { # <$fact key> -> plain value+unit without source tag, identical format on both sides
    my ($k) = @_;
    my $r = $FACT{$k};
    return 'n.d.' unless $r;
    return 'n.d.' if ($r->[1] // '') eq 'n.d.';
    return '—' if ($r->[1] // '') eq '-';
    return num_unit($r->[1], $r->[2] // '-');
}

sub exclusion_counterfactual_bullets { # -> the two BRIEF 排除前后对照 lines (with '- '), or empty list
    return () unless counter_active();
    return (
        '- 排除前后对照·目标价（假设 peer exclude 未生效，仅披露排除裁量影响，不作正式目标价）：'
            . '第 1 法 正式 ' . counter_disp('tp_method1') . ' / 不排除 ' . counter_disp('no_exclude_tp_method1')
            . '；第 2 法 正式 ' . counter_disp('tp_method2') . ' / 不排除 ' . counter_disp('no_exclude_tp_method2') . '。',
        '- 排除前后对照·同业中位（正式 / 不排除）：费用 ' . counter_disp('peer_median_mult_fees') . ' / ' . counter_disp('no_exclude_peer_median_mult_fees')
            . '；收入 ' . counter_disp('peer_median_mult_revenue') . ' / ' . counter_disp('no_exclude_peer_median_mult_revenue')
            . '；持币人收入 ' . counter_disp('peer_median_mult_holders_revenue') . ' / ' . counter_disp('no_exclude_peer_median_mult_holders_revenue') . '。',
    );
}

sub exclusion_counterfactual_table_rows { # -> REPORT ch5 rows [label, formal fact_cell, counter fact_cell]
    return () unless counter_active();
    my $cell = sub {
        my ($k) = @_;
        my $r = $FACT{$k};
        return $r ? fact_cell($r) : 'n.d.';
    };
    return (
        ['同业费用中位倍数', $cell->('peer_median_mult_fees'), $cell->('no_exclude_peer_median_mult_fees')],
        ['同业收入中位倍数', $cell->('peer_median_mult_revenue'), $cell->('no_exclude_peer_median_mult_revenue')],
        ['同业持币人收入中位倍数', $cell->('peer_median_mult_holders_revenue'), $cell->('no_exclude_peer_median_mult_holders_revenue')],
        ['第 1 法目标价', $cell->('tp_method1'), $cell->('no_exclude_tp_method1')],
        ['第 2 法目标价', $cell->('tp_method2'), $cell->('no_exclude_tp_method2')],
    );
}

sub single_peer_line { # BRIEF's yardstick when one peer is all there is: multiples, never a converted price
    return '' unless $FACT{single_peer_ref_price} && defined num_of($FACT{single_peer_ref_price}[1]);
    my $mult = sub { my $r = $FACT{ $_[0] }; my $v = $r ? num_of($r->[1]) : undef;
                     return defined $v ? brief_mult($v) : 'n.d.' };
    return '- 单一同业对照（不是估值，仅 1 家有效同业，正式目标价仍 n.d.）：'
        . join('；', map { ($_->[0] . '倍数 本资产 ' . $mult->("mult_$_->[1]") . ' / 同业 '
                           . $mult->("peer_median_mult_$_->[1]")) } ['费用', 'fees'], ['收入', 'revenue'])
        . '；折算金额见 REPORT 第 5 章';
}

sub render_brief { # BRIEF.md: fixed headings only — delivery artifact, not process log
    my $as_of = scope_value('as_of') // '-';
    my $def = default_window();
    my $basis = window_basis_phrase($def);
    my ($band, $tp, $up) = main_conclusion_fields();
    my $tv = state_get($run, 'thesis_verify');
    $tv = '未核验' unless defined $tv && $tv ne '';
    my ($nd_total, $nd_src, $nd_derived, $nd_main_src, $nd_peer_src) = (0, 0, 0, 0, 0);
    for my $f (facts_rows($run)) {
        next unless ($f->[1] // '') eq 'n.d.';
        $nd_total++;
        if (($f->[3] // '') eq '测算') { $nd_derived++ }
        else {
            $nd_src++;
            if (($f->[0] // '') =~ /\Ap[0-9]{2}_/) { $nd_peer_src++ } else { $nd_main_src++ }
        }
    }
    my @why = map { $_->[3] // '' } brief_why_rows();
    my @sign;
    for my $t (grep { ($_->[1] // '') eq 'thesis' && ($_->[11] // '') !~ /\A已撤回（/ } judgments_rows($run)) {
        for my $s (current_of_type('signpost')) {
            next unless ($s->[2] // '') eq ($t->[0] // '');
            # unified 观测 → 阈值（时点）; columns are the ledger's 观测量/阈值/时点
            push @sign, ($s->[4] // '') . ' → ' . ($s->[5] // '') . '（' . ($s->[6] // '') . '）';
        }
    }
    my $forced = forced_short_reason();
    my $price_disp = plain_fact_disp('price', 'money');
    my $tp1_disp = plain_fact_disp('tp_method1', 'money');
    my $tp2_disp = plain_fact_disp('tp_method2', 'money');
    my $div_disp = plain_fact_disp('tp_divergence', 'pct');
    my $sel_num = selected_method_num();
    my $main_line = "- 主结论（默认窗 $def，$basis）：$band · 现价 $price_disp · 目标价 $tp · 空间 $up · 截至 $as_of";
    $main_line .= " · $forced" if $forced ne '';
    my $method2_line = defined $sel_num
        ? "- 第 1 法目标价 $tp1_disp · 第 2 法目标价 $tp2_disp · 两法分歧 $div_disp · 目标价采用第 $sel_num 法"
        : "- 第 1 法目标价 $tp1_disp · 第 2 法目标价 $tp2_disp · 两法分歧 $div_disp · 正式目标价 n.d.（未采用第 1 法或第 2 法）";
    my $sp_line = single_peer_line();
    my $pdw = primary_deviation_warning();
    my $spw = peer_spread_warning();
    my @must = ('核验：' . $tv);
    push @must, $NON_INDEP_LINE if $tv =~ /\A源不可用/ || $tv eq 'ok（非独立）';
    push @must, verify_dispute_bullets();
    my @unv_claims = thesis_unverified_claims();
    # Never print a bare "核验：ok" header when the thesis cites unconfirmed claims: it misleads at a glance.
    if ($tv eq 'ok' && @unv_claims) {
        $must[0] = "核验：ok（仅已确认主张通过反驳核验；下方「为何如此」另有 "
            . scalar(@unv_claims) . ' 条未独立核验引用，见披露）';
    }
    push @must, '「为何如此」引用主张中 ' . scalar(@unv_claims) . ' 条未独立核验：'
        . join('、', @unv_claims) . '（未过反驳核验，明细见 REPORT 第 3 章）' if @unv_claims;
    my @su_claims = thesis_self_unchecked_claims();
    push @must, '「为何如此」引用主张中有 ' . scalar(@su_claims) . ' 条为 self 且引句未核对（unchecked）的主张：'
        . join('、', @su_claims) . '（不充当论点「已确认」支撑，明细见 REPORT 第 3 章）' if @su_claims;
    push @must, $pdw if $pdw ne '';
    push @must, $spw if $spw ne '';
    my $hsw = holder_share_tier_warning();
    push @must, $hsw if $hsw ne '';
    push @must, $forced if $forced ne '';
    push @must, unsuitable_compare_bullets();
    {
        my $pn = active_peer_flow_n();
        push @must, "同业费用/收入有效样本不足（n=$pn）：两法均无结果，无法评级" if defined $pn && $pn < 2;
    }
    # No「窗口敏感」bullet: the multi-horizon table already shows divergence; repeating it is noise.
    {
        my $sn = structure_peer_flow_n();
        push @must, "结构窗单同业情景（365d 有效同业 n=$sn）：不作实绩并列" if defined $sn && $sn < 2;
    }
    my $nd_line = '缺数或源不可用的事实 ' . $nd_total . ' 项';
    $nd_line .= "（其中直接取数 $nd_src 项、派生测算 $nd_derived 项）" if $nd_derived > 0 && $nd_src > 0;
    $nd_line .= "；主体直接取数缺 $nd_main_src 项、同业直接取数缺 $nd_peer_src 项（派生测算缺数含同业倍数、情景与零 TVL 除零保护项）" if $nd_src > 0;
    push @must, $nd_line;
    push @must, emotion_coverage_sentence();
    # 证伪条件 = what would withdraw the main rating — not “continue watching the risk thesis”
    my $tp_is_num = defined num_of(($FACT{tp_target} // [])->[1]);
    my ($falsify_intro, @falsify_rows);
    if (!$tp_is_num || $band eq '无法评级') {
        $falsify_intro = '- 当前主结论为「无法评级」（正式目标价 n.d.，不是价格目标）；触及下列解除条件后须重跑估值重新评级，维持「无法评级」不再成立：';
        my @unblock;
        my $pn = active_peer_flow_n();
        push @unblock, "补充口径可比且序列新鲜的同业使主窗有效同业 n≥2（当前 n=$pn）" if defined $pn && $pn < 2;
        if ($FACT{circ_supply} && ($FACT{circ_supply}[1] // '') eq 'n.d.') {
            push @unblock, '重跑 market 补齐流通量 circ_supply';
        }
        @unblock = ('核对主窗样本与核心假设数据来源，排除陈旧或缺失项') unless @unblock;
        push @falsify_rows, '- 解除「无法评级」的估值条件：' . join('；', @unblock) . '（重跑 valuation）。';
        push @falsify_rows, '- 基本面重估触发（不直接推翻「无法评级」）：触及后重跑论点与估值并更新主结论';
        push @falsify_rows, (@sign ? (map { "- $_" } @sign) : ('- （无论点路标）'));
    }
    else {
        $falsify_intro = "- 以下门槛若触及，当前主结论（$band）不再成立：";
        push @falsify_rows, (@sign ? (map { "- $_" } @sign) : ('- （无论点路标）'));
    }
    my @lines = (
        brief_title(),
        '',
        '## 结论',
        $main_line,
        $method2_line,
        ($sp_line ? $sp_line : ()),
        '', # a pipe table glued to a list item is swallowed by markdown renderers
        multi_horizon_table(),
        '',
        "- 主结论跟默认窗 $def；表内其它窗口只作对照（窗口为业绩统计口径，非持有期），不作主结论。",
        ($pdw ne '' ? "- $pdw" : ()),
        ($spw ne '' ? "- $spw" : ()),
        ($hsw ne '' ? "- $hsw" : ()),
        '',
        peer_comps_brief_section(),
        '',
        '## 为何如此',
        (@why ? map { "- $_" } @why : ('- （无未撤回论点）')),
        '',
        scenario_sensitivity_section(),
        '',
        '## 证伪条件',
        $falsify_intro,
        @falsify_rows,
        '',
        '## 必须知道',
        (map { "- $_" } grep { defined $_ && $_ ne '' } @must),
        '',
        "详读：`$run/REPORT.md`",
    );
    return join("\n", @lines) . "\n";
}

sub brief_gate_checks { # <brief content> -> failing items; format is normative (script-enforced)
    my ($content) = @_;
    my @out;
    push @out, 'BRIEF 缺标题行（# …）' unless $content =~ /\A# /;
    for my $h ('## 结论', '## 同业对照', '## 为何如此', '## 情景敏感度', '## 证伪条件', '## 必须知道') {
        push @out, "BRIEF 缺「$h」" unless index($content, $h) >= 0;
    }
    push @out, 'BRIEF 结论缺「主结论（默认窗」' unless index($content, '主结论（默认窗') >= 0;
    push @out, 'BRIEF 结论缺窗口对照表（业绩窗口/短期）'
        unless index($content, '| 业绩窗口 |') >= 0 && index($content, '| 短期 |') >= 0;
    push @out, 'BRIEF 结论的窗口对照表须单独成块（表前空一行，否则列表会把表吞掉）'
        unless $content =~ /\n\n\| 对照项 \| 业绩窗口 \|/;
    push @out, 'BRIEF 不得再用旧「期限」表头（表头写「业绩窗口」，避免读成持有期）'
        if index($content, '| 期限 |') >= 0;
    push @out, 'BRIEF 同业对照缺倍数表（资产/市值/费用倍数）'
        unless index($content, '| 资产 |') >= 0 && index($content, '费用倍数') >= 0;
    my @peers_bg = peers_rows($run);
    push @out, 'BRIEF 同业对照缺市值加权对照行'
        if @peers_bg && index($content, '市值加权') < 0;
    push @out, 'BRIEF 同业对照的市值加权每格须带样本数 n=...（无有效同业样本时为 n.d.）'
        if @peers_bg
        && $content !~ /^\| 市值加权 \| — \| (?:[^|\n]*（n=\d+）|n\.d\.) \| (?:[^|\n]*（n=\d+）|n\.d\.) \| (?:[^|\n]*（n=\d+）|n\.d\.) \| (?:[^|\n]*（n=\d+）|n\.d\.) \|$/m;
    push @out, 'BRIEF 主结论行缺现价'
        if $content !~ /^- 主结论（默认窗[^\n]*· 现价 [^\n]+· 目标价 /m;
    my $sel_for_gate = selected_method_num();
    if (defined $sel_for_gate) {
        push @out, 'BRIEF 结论缺第 1/2 法目标价 / 两法分歧 / 采用第几法行'
            if $content !~ /^- 第 1 法目标价 .* · 第 2 法目标价 .* · 两法分歧 .* · 目标价采用第 [12] 法$/m;
    }
    else {
        push @out, 'BRIEF 目标价 n.d. 时缺第 1/2 法目标价与正式目标价 n.d. 对照行'
            if $content !~ /^- 第 1 法目标价 .* · 第 2 法目标价 .* · 两法分歧 .* · 正式目标价 n\.d\./m;
        push @out, 'BRIEF 目标价 n.d. 时不得声称目标价采用第 1 或第 2 法'
            if $content =~ /目标价采用第 [12] 法/;
    }
    push @out, 'BRIEF 不得写「同赛道可比」（同业口径差异以 basis 原文呈现）'
        if index($content, '同赛道可比') >= 0;
    for my $p (@peers_bg) {
        push @out, 'BRIEF 缺同业 ' . $p->[0] . ' 的 basis 原文'
            if index($content, basis_text($p)) < 0 || index($content, '- ' . $p->[0] . ' ') < 0;
    }
    if (@peers_bg) {
        my ($med_row) = $content =~ /^(\| 同业中位 \|[^\n]*)$/m;
        if ($med_row) {
            my @cells = split /\|/, $med_row;
            my $idx = 2;
            for my $leg (qw(fees revenue holders_revenue tvl)) {
                $idx++;
                my $cell = $cells[$idx] // '';
                next if $cell =~ /n\.d\.|—/;
                my $n = leg_peer_n($leg);
                push @out, "BRIEF 同业中位行 $leg 腿缺分腿样本数"
                    if defined $n && index($cell, "（n=$n）") < 0;
            }
        }
        elsif ($FACT{peer_median_mult_fees}) {
            push @out, 'BRIEF 有同业倍数时缺「同业中位」行';
        }
    }
    push @out, 'BRIEF 情景敏感度缺隐含目标价表'
        unless index($content, '隐含目标价') >= 0 || index($content, '未登记悲观') >= 0;
    push @out, 'BRIEF 情景敏感度表缺「隐含年化收入」列（核对文字假设与缩放基数）'
        if index($content, '隐含目标价') >= 0
        && index($content, '| 档 | 经营假设 | 隐含年化收入 | 隐含目标价 | 较现价 |') < 0;
    push @out, 'BRIEF 证伪条件须写明撤回主结论'
        unless index($content, '当前主结论') >= 0 && index($content, '不再成立') >= 0;
    push @out, 'BRIEF 缺「详读：」指向 REPORT.md' unless $content =~ /详读：.*REPORT\.md/;
    push @out, 'BRIEF 不得嵌入评级口径全文' if index($content, '评级口径') >= 0;
    push @out, 'BRIEF 不得写入执行卡叙事' if $content =~ /入场区|证伪位|执行卡/;
    for my $p (peers_rows($run)) {
        my $pid = $p->[0];
        my $why = peer_excluded_reason($pid);
        next if $why eq '';
        push @out, "BRIEF 漏了同业口径排除（未入样）的原因披露：$pid"
            if index($content, '未入样') < 0 || index($content, $why) < 0;
        my $rcode = peer_exclusion_code($pid);
        push @out, "BRIEF 漏了同业口径排除的理由码：$pid（$rcode）"
            if $rcode ne '' && index($content, $rcode) < 0;
        my $disp = peer_display_name($p->[1]);
        my $n_need = 0;
        for my $leg (qw(fees revenue holders_revenue tvl)) {
            my $v = brief_num("${pid}_mult_$leg");
            $n_need++ if $v ne '—' && $v ne 'n.d.';
        }
        if ($content =~ /^(\| \Q$disp\E \|[^\n]*)$/m) {
            my $cnt = () = $1 =~ /（未入样）/g;
            push @out, "BRIEF 同业对照 $pid 未给每格标「（未入样）」" if $cnt < $n_need;
        }
        else {
            push @out, "BRIEF 同业对照缺同业 $pid 的行";
        }
    }
    if (defined $FACT{valuation_primary_deviation} && ($FACT{valuation_primary_deviation}->[1] // '') eq 'warn') {
        push @out, 'BRIEF 漏了短窗主窗偏离过大的「不宜作强结论」强制披露'
            if index($content, '不宜作强结论') < 0;
        my ($must_sec) = $content =~ /## 必须知道\n(.*?)(?:\n## |\z)/s;
        push @out, 'BRIEF 必须知道缺短窗主窗偏离过大的「不宜作强结论」披露'
            if !defined $must_sec || index($must_sec, '不宜作强结论') < 0;
    }
    if (defined $FACT{valuation_peer_spread} && ($FACT{valuation_peer_spread}->[1] // '') eq 'warn') {
        my ($conc_sec) = $content =~ /## 结论\n(.*?)(?:\n## |\z)/s;
        my ($comp_sec) = $content =~ /## 同业对照\n(.*?)(?:\n## |\z)/s;
        my ($must_sec) = $content =~ /## 必须知道\n(.*?)(?:\n## |\z)/s;
        push @out, 'BRIEF 结论漏了同业倍数跨度 >10× 提示'
            if !defined $conc_sec || index($conc_sec, '倍数跨度') < 0;
        push @out, 'BRIEF 同业对照漏了同业倍数跨度 >10× 提示'
            if !defined $comp_sec || index($comp_sec, '倍数跨度') < 0;
        push @out, 'BRIEF 必须知道缺同业倍数跨度 >10× 提示'
            if !defined $must_sec || index($must_sec, '倍数跨度') < 0;
    }
    {
        my $hsw = holder_share_tier_warning();
        if ($hsw ne '') {
            my ($conc_sec) = $content =~ /## 结论\n(.*?)(?:\n## |\z)/s;
            my ($must_sec) = $content =~ /## 必须知道\n(.*?)(?:\n## |\z)/s;
            push @out, 'BRIEF 结论漏了 holder_share 档位区间偏离提示'
                if !defined $conc_sec || index($conc_sec, 'holder_share 档位区间偏离') < 0;
            push @out, 'BRIEF 必须知道缺 holder_share 档位区间偏离提示'
                if !defined $must_sec || index($must_sec, 'holder_share 档位区间偏离') < 0;
        }
    }
    if ($FACT{no_exclude_tp_method1} && ($FACT{no_exclude_tp_method1}->[1] // '') ne '-') {
        my ($comp_sec) = $content =~ /## 同业对照\n(.*?)(?:\n## |\z)/s;
        push @out, 'BRIEF 同业对照漏了排除前后对照披露'
            if !defined $comp_sec || index($comp_sec, '排除前后对照') < 0;
    }
    push @out, 'BRIEF 不得再用旧节名「翻盘条件」' if index($content, '## 翻盘条件') >= 0;
    my $tv = state_get($run, 'thesis_verify') // '';
    if (($tv =~ /\A源不可用/ || $tv eq 'ok（非独立）')
        && index($content, '核验未独立（驱动者自查）') < 0) {
        push @out, 'BRIEF 未披露核验未独立（驱动者自查）';
    }
    if (forced_short_reason() ne '' && index($content, '被迫短窗') < 0) {
        push @out, 'BRIEF 未点名被迫短窗（365d 同业不足才允许短窗主结论）';
    }
    {
        my @disp = verify_dispute_bullets();
        if (@disp && index($content, '核验争议') < 0) {
            push @out, 'BRIEF 未披露核验争议票';
        }
    }
    {
        my @unv = thesis_unverified_claims();
        if (@unv && index($content, '未独立核验：' . join('、', @unv)) < 0) {
            push @out, 'BRIEF 未披露「为何如此」论点引用了未核验主张';
        }
    }
    {
        my $sn = structure_peer_flow_n();
        if (defined $sn && $sn < 2
            && index($content, '单同业情景') < 0) {
            push @out, 'BRIEF 结构窗未标单同业情景（365d 有效同业 n<2）';
        }
    }
    if (unsuitable_compare_windows() && index($content, '不宜解读') < 0) {
        push @out, 'BRIEF 未点名对照窗不宜解读（短窗同业倍数相对 365d 偏离过大）';
    }
    {
        my $pn = active_peer_flow_n();
        if (defined $pn && $pn < 2 && index($content, '同业费用/收入有效样本不足') < 0) {
            push @out, 'BRIEF 未披露同业费用/收入有效样本不足（n<2，两法均无结果）';
        }
    }
    if (single_peer_line() ne '' && index($content, single_peer_line()) < 0) {
        push @out, 'BRIEF 漏了单一同业对照行';
    }
    {
        my @su = thesis_self_unchecked_claims();
        if (@su && index($content, 'self 且引句未核对') < 0) {
            push @out, 'BRIEF 未披露「为何如此」论点引用了 self 且引句未核对的主张';
        }
    }
    return @out;
}

sub check_nd_supply_upper_bound { # max_supply=n.d. means not fetched, never proof of no supply cap
    my $r = $FACT{max_supply} or return ();
    return () unless ($r->[1] // '') eq 'n.d.';
    my @out;
    for my $n (1 .. 7) {
        my $t = $NARR{$n} // '';
        next unless index($t, '{{facts:max_supply}}') >= 0;
        for my $s (sentences_of($t)) {
            next unless index($s, '{{facts:max_supply}}') >= 0;
            next unless $s =~ /没有.*上限|无固定.*上限|不设上限|未设上限|无上限/;
            next if $s =~ /不能|不等于|无法据此|并非|不足以/;
            push @out, "第 $n 章用 max_supply=n.d.（未取到上限数值）断言没有/无固定供应上限：n.d. 是缺数不是无上限证据——改法：删掉无上限断言（可写明不能据此断定无上限），或改引已确认的代币经济主张 {{claims:cXX}}";
        }
    }
    return @out;
}

sub gate_checks { # <content> <is_check> -> the failing gate items (without the GATE: prefix)
    my ($content, $is_check) = @_;
    my @out;
    # 1 the ten headings, and chapter 1 carries the core logic
    my %have = map { $_ => 1 } split /\n/, $content;
    for my $n (1 .. 10) {
        push @out, "报告缺第 $n 章" unless $have{ '## ' . $n . '. ' . $HEAD{$n} };
    }
    my $n1 = $NARR{1};
    push @out, '第 1 章没有文字：核心逻辑用 narrative ' . $run_id . ' set --chapter 1 --text "<文字>" 写进去'
        unless defined $n1 && $n1 ne '';
    # 2 the coverage block
    my @ch9 = chapter_body($content, 9);
    my $cov_line = grep { /^覆盖范围：/ } @ch9;
    my $cov_table = grep { $_ eq '| 类别 | 状态 | 说明 |' } @ch9;
    push @out, '第 9 章缺覆盖范围块（「覆盖范围：」那一行或七类覆盖表）' unless $cov_line && $cov_table;
    # 3 the numbers of the judgment text
    push @out, check_judgment_numbers();
    push @out, check_nd_supply_upper_bound();
    # 4 [n] against the sources table, both ways
    my %known = map { $_ => 1 } @SRC_ORDER;
    my %cited;
    my $body9 = join("\n", map { chapter_body($content, $_) } 1 .. 9);
    $cited{"n$1"} = 1 while $body9 =~ /\[n([0-9]{2})\]/g;
    for my $id (sort keys %cited) {
        push @out, "悬空引用：[$id] 不在来源表里" unless $known{$id};
    }
    my %ch10;
    my $ch10_body = join("\n", chapter_body($content, 10));
    $ch10{"n$1"} = 1 while $ch10_body =~ /\[n([0-9]{2})\]/g;
    my @extra = grep { !$cited{$_} } sort keys %ch10;
    my @missing = grep { !$ch10{$_} } sort keys %cited;
    if (@extra || @missing) {
        my $line = '第 10 章与正文引用的来源不一致：';
        $line .= '多出 ' . join(',', @extra) if @extra;
        $line .= '，' if @extra && @missing;
        $line .= '缺 ' . join(',', @missing) if @missing;
        push @out, $line;
    }
    # 5 scenarios with signposts, the rating on its band, the card against the target price
    push @out, check_band();
    push @out, check_entry_against_target();
    # 6 the causal sentences of chapter 4 while the move is ordinary
    push @out, check_causal();
    # 7 the closing line
    my @nonblank = grep { /\S/ } split /\n/, $content;
    push @out, '报告末尾缺「' . $CLOSE_LINE . '」' unless @nonblank && $nonblank[-1] eq $CLOSE_LINE;
    # stacked units: placeholders already include the Chinese unit word
    push @out, check_stacked_units($content);
    # --check only: the file must be what the ledger renders, line for line
    if ($is_check) {
        my @rendered = split /\n/, render_report();
        my @file = split /\n/, $content;
        my $max = @rendered > @file ? $#rendered : $#file;
        for my $i (0 .. $max) {
            my ($a, $b) = ($rendered[$i] // '', $file[$i] // '');
            if ($a ne $b) {
                push @out, '报告与账本重新渲染的结果不一致（第 ' . ($i + 1) . ' 行）：文件被手改过——重跑 report ' . $run_id;
                last;
            }
        }
    }
    return @out;
}

# ---------------------------------------------------------------- narr set | narr list

if ($action eq 'narr') {
    my $sub = shift @ARGV;
    usage_die() unless defined $sub && ($sub eq 'set' || $sub eq 'list');
    if ($sub eq 'list') {
        usage_die() if @ARGV;
        stage_gates_read();
        print join("\t", @$_), "\n" for narrative_rows($run);
        exit 0;
    }
    stage_gates_write();
    my %o = opts_of(qw(--chapter --text));
    my ($ch, $text) = @o{'--chapter', '--text'};
    usage_die("--chapter 只能是 1 到 7（第 8 到 10 章由脚本渲染）: $ch\n") unless $ch =~ /\A[1-7]\z/;
    refuse('章文字为空或带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
    validate_placeholders($text);
    narrative_set($run, $ch, $text, $NOW);
    reseal($run);
    print "已写入第 $ch 章\n";
    exit 0;
}

# ---------------------------------------------------------------- exe set

if ($action eq 'exe') {
    usage_die() unless ($ARGV[0] // '') eq 'set';
    shift @ARGV;
    stage_gates_write();
    my %o = opts_of(qw(--thesis --entry --entry-facts --stop --stop-facts --recheck));
    my ($th, $entry, $ef, $stop, $sf, $re) = @o{'--thesis', '--entry', '--entry-facts', '--stop', '--stop-facts', '--recheck'};
    usage_die("执行卡要给 --thesis、--entry、--entry-facts、--stop、--stop-facts 与 --recheck\n")
        if grep { !length } ($th, $entry, $ef, $stop, $sf, $re);
    usage_die("--entry 只能是 数 或 数-数: $entry\n") unless $entry =~ /\A-?[0-9]+(\.[0-9]+)?(--?[0-9]+(\.[0-9]+)?)?\z/;
    usage_die("--stop 只能是数: $stop\n") unless defined num_of($stop);
    usage_die("--thesis 只能是 t 加两位数字: $th\n") unless $th =~ /\At[0-9]{2}\z/;
    my $t = $JUDG{$th};
    refuse("执行卡的 --thesis 点名不存在或已撤回的论点：$th，拒绝登记")
        unless $t && ($t->[1] // '') eq 'thesis' && ($t->[11] // '') !~ /\A已撤回/;
    my @entry_items = split /,/, $ef, -1;
    my @stop_items = split /,/, $sf, -1;
    refuse('执行卡的依据清单里有空项，拒绝登记') if grep { $_ eq '' } (@entry_items, @stop_items);
    # the entry rests on facts alone; a signpost id may stand in the stop list only (pipeline.md §3)
    for my $item (@entry_items) {
        refuse("执行卡的入场依据只能是事实键（路标编号只能出现在 --stop-facts）：$item，拒绝登记")
            if $item =~ /\As[0-9]{2}\z/;
        my $f = $FACT{$item};
        refuse("执行卡的依据点名不存在的事实键：$item，拒绝登记") unless $f;
        refuse("执行卡的依据点名 n.d. 的事实键：$item，拒绝登记") if $f->[1] eq 'n.d.';
    }
    for my $item (@stop_items) {
        if ($item =~ /\As[0-9]{2}\z/) {
            my $s = $JUDG{$item};
            refuse("执行卡的证伪依据点名不存在的路标：$item，拒绝登记") unless $s && ($s->[1] // '') eq 'signpost';
            next;
        }
        my $f = $FACT{$item};
        refuse("执行卡的依据点名不存在的事实键：$item，拒绝登记") unless $f;
        refuse("执行卡的依据点名 n.d. 的事实键：$item，拒绝登记") if $f->[1] eq 'n.d.';
    }
    if ($re =~ /\Ae[0-9]{2}\z/) {
        my $row = $JUDG{$re};
        refuse("执行卡的再评估点名不存在的催化：$re，拒绝登记") unless $row && ($row->[1] // '') eq 'catalyst';
    }
    elsif ($re =~ /\As[0-9]{2}\z/) {
        my $row = $JUDG{$re};
        refuse("执行卡的再评估点名不存在的路标：$re，拒绝登记") unless $row && ($row->[1] // '') eq 'signpost';
    }
    else {
        refuse("执行卡的再评估只能是 e 编号或 s 编号：$re，拒绝登记");
    }
    my $tp_v = ($FACT{tp_target} // [])->[1];
    refuse('正式目标价 n.d.（无法评级），不登记执行卡：先补足同业样本与核心假设证据，重跑 valuation 出正式目标价')
        unless defined $tp_v && $tp_v ne 'n.d.';
    # Price-level facts (USD facts other than spot `price`) anchor their cited numbers within +-3%;
    # citing only spot `price` or signpost ids is context-only (direction still gated by target price).
    my @ef_lvl = grep { $_ ne 'price' && ($FACT{$_}[2] // '') eq 'USD' } @entry_items;
    my @ef_vals = map { num_of($FACT{$_}[1]) } @ef_lvl;
    my ($lo, $hi) = $entry =~ /\A(-?[0-9]+(?:\.[0-9]+)?)(?:-(-?[0-9]+(?:\.[0-9]+)?))?\z/;
    my @pts = grep { defined $_ } (defined $hi ? ($lo, $hi) : ($lo));
    if (@ef_lvl) {
        for my $v (@pts) {
            next if grep { abs($_ - $v) <= 0.03 * abs($v) + 1e-9 } @ef_vals;
            refuse("执行卡入场点位 $v 与所引价格水平事实对不上（容差 ±3%）：--entry-facts 价格水平事实值为 "
                   . join(', ', map { $FACT{$_}[0] . '=' . $FACT{$_}[1] } @ef_lvl)
                   . " —— 改 --entry 为引用水平事实的真实数值（可取 3% 内取整），或改引其它事实键，拒绝登记");
        }
    }
    my @sf_lvl = grep { $FACT{$_} && $_ ne 'price' && ($FACT{$_}[2] // '') eq 'USD' } @stop_items;
    my @sf_vals = map { num_of($FACT{$_}[1]) } @sf_lvl;
    if (@sf_lvl) {
        my $sv = num_of($stop);
        unless (grep { abs($_ - $sv) <= 0.03 * abs($sv) + 1e-9 } @sf_vals) {
            refuse("执行卡证伪位 $stop 与所引价格水平事实对不上（容差 ±3%）：所引价格水平事实为 "
                   . join(', ', map { $FACT{$_}[0] . '=' . $FACT{$_}[1] } @sf_lvl)
                   . " —— 改 --stop 为引用水平事实的真实数值，或只引用路标编号（sNN）/现价表达止损情境，拒绝登记");
        }
    }
    # the card describes a long entry, so the invalidation price sits under the whole entry range
    my ($floor) = sort { $a <=> $b } @pts;
    refuse("执行卡证伪位 $stop 必须低于入场区下限 $floor（执行卡只描述做多进场），拒绝登记")
        unless num_of($stop) < $floor;
    my ($new) = judgments_append($run, ['execution', $th, "入场 $entry；证伪位 $stop；再评估 $re",
                                       $entry, $stop, '-', '-', '-', '-', "$ef;$sf;$re", '-', $NOW]);
    for my $r (judgments_rows($run)) {
        judgments_set_state($run, $r->[0], "已被 $new 取代")
            if ($r->[1] // '') eq 'execution' && ($r->[0] // '') ne $new && !superseded_p($r);
    }
    reseal($run);
    print "$new\n";
    exit 0;
}

# ---------------------------------------------------------------- render | check | gate

if ($action eq 'render') {
    usage_die() if @ARGV;
    stage_gates_read();
    write_atomic("$run/REPORT.md", render_report());
    exit 0;
}

if ($action eq 'check') {
    usage_die() if @ARGV;
    stage_gates_read();
    unless (-f "$run/REPORT.md") {
        gate_fail("REPORT.md 还没渲染：先执行 report $run_id");
    }
    my $content = do {
        open my $h, '<', "$run/REPORT.md" or gate_fail("REPORT.md 读不出来：$!");
        local $/;
        my $t = <$h> // '';
        close $h;
        $t;
    };
    my @out = gate_checks($content, 1);
    gate_fail(join("\n", @out)) if @out;
    exit 0;
}

if ($action eq 'gate') {
    usage_die() if @ARGV;
    stage_gates_write();
    my $content = render_report();
    write_atomic("$run/REPORT.md", $content);
    my @out = gate_checks($content, 0);
    gate_fail(join("\n", @out)) if @out;
    my $brief = render_brief();
    write_atomic("$run/BRIEF.md", $brief);
    my @bout = brief_gate_checks($brief);
    gate_fail(join("\n", @bout)) if @bout;
    state_set($run, 'report', 'done');
    reseal($run);
    # the file is written once more so the stage table it carries shows report=done: a later --check
    # re-renders from the finished ledger, and one ledger must render the same bytes every time
    write_atomic("$run/REPORT.md", render_report());
    write_atomic("$run/BRIEF.md", render_brief());
    print "报告完成\n";
    exit 0;
}

if ($action eq 'brief') {
    usage_die() if @ARGV;
    stage_gates_read();
    # Deliver only ledger-derived bytes produced and sealed by report --done; never raw disk text (r031 forgery).
    report_done_p() or gate_fail("报告阶段还没完成（report done 不是 ok）：BRIEF 不交付；先执行 report $run_id --done");
    unless (-f "$run/BRIEF.md") {
        gate_fail("BRIEF.md 还没有：先执行 report $run_id --done");
    }
    open my $h, '<:raw', "$run/BRIEF.md" or gate_fail("BRIEF.md 读不出来：$!");
    my $t;
    { local $/; $t = <$h> // ''; } # scope slurp mode ONLY to reading BRIEF (dynamic scope would break Ledger read_tsv)
    close $h;
    my $want = render_brief();
    if ($t ne $want) {
        gate_fail('BRIEF 与账本重新渲染的结果不一致 —— 禁止手改或直接写 BRIEF.md；如需修改论点/裁定请走命令入账后重跑 report '
                . $run_id . ' --done，若文件被误改可重跑 report ' . $run_id . ' --done 恢复');
    }
    my @probs = brief_gate_checks($t);
    gate_fail("BRIEF 自检未通过：\n" . join("\n", map { "  - $_" } @probs)) if @probs;
    print $t;
    exit 0;
}

usage_die();
