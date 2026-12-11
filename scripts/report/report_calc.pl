#!/usr/bin/perl
# report_calc.pl <run dir> narr set --chapter <1-7> --text "<text>"
#              | report_calc.pl <run dir> narr list
#              | report_calc.pl <run dir> exe set --thesis <tNN> --entry "<n | n-n>" --entry-facts <keys>
#                                --stop <n> --stop-facts <keys or sNN,…> --recheck <eNN or sNN>
#              | report_calc.pl <run dir> render           (the entry maps report <运行编号> to this)
#              | report_calc.pl <run dir> check            (the entry maps report --check to this)
#              | report_calc.pl <run dir> gate             (the entry maps report --done to this)
# Registers a chapter's narrative text (with {{facts:…}}/{{claims:…}}/{{judgments:…}} placeholders) or the
# execution card, renders REPORT.md from the ledger alone, or runs the report gate (docs/design/pipeline.md
# §3, the sixth command surface). Before the risk stage is done every action exits 3 with the GATE line;
# after the report stage is done every action that writes exits 3 too — render and check stay readable.
# REPORT.md is not a sealed table: writing it does not reseal. A refusal or a refused gate writes nothing
# into the ledger. Exit: 0 ok | 1 refused | 2 usage | 3 gate not met.
use strict;
use warnings;
use Ledger qw(peers_rows facts_rows claims_rows judgments_rows narrative_rows narrative_set judgments_append
              judgments_set_state sources_rows risks_rows state_get state_set read_tsv write_atomic
              reseal utc_now);

my $usage = <<'EOF';
usage: report_calc.pl <run dir> narr set --chapter <1-7> --text "<text>"
       report_calc.pl <run dir> narr list
       report_calc.pl <run dir> exe set --thesis <t 编号> --entry "<价格区间>" --entry-facts <事实 key,…>
                                       --stop <止损价> --stop-facts <事实 key 或 s 编号,…> --recheck <e 或 s 编号>
       report_calc.pl <run dir> render | check | gate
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
# the display names of the rows a chapter table carries; a key without one here prints as the key is
my %HEAD_LABEL = (price => '现价', tvl => 'TVL', market_cap => '流通市值', fdv => '完全稀释估值',
                  volume_24h => '24 小时成交额', circ_supply => '流通量', total_supply => '总量',
                  max_supply => '上限', non_circulating => '非流通量', tp_target => '目标价',
                  tp_divergence => '分歧', upside_base => '目标空间', tp_bear => '悲观',
                  tp_base => '中性', tp_bull => '乐观');
# the ledger units the number check knows; each ledger unit maps to the unit words a text may write,
# with the scale each word stands for
my %CHECK_UNIT = ('USD' => [['美元', 1], ['万美元', 1e4], ['亿美元', 1e8]],
                  '枚'  => [['枚', 1], ['万枚', 1e4], ['亿枚', 1e8]],
                  '%'  => [['%', 1]],
                  '倍'  => [['倍', 1]]);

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

sub num_unit { # <value string> <unit> -> value and its Chinese unit word, '-' carries no word
    my ($v, $u) = @_;
    my $w = $UNIT_WORD{ $u };
    return $v unless defined $w && $w ne '';
    return $w eq '%' ? "$v%" : "$v $w";
}

sub fact_cell { # a facts.tsv row -> what {{facts:key}} renders to
    my ($r) = @_;
    my ($v, $u, $s, $e, $note) = @{$r}[1, 2, 3, 4, 7];
    return 'n.d.（' . ($note // '') . '）' if $v eq 'n.d.';
    my $base = num_unit($v, $u);
    return "$base [测算]" if $s eq '测算';
    my $ep = $e // '';
    $ep =~ s/\?.*\z//; # the source row carries the endpoint without its query string
    my $id = $SRC1{ ($s // '') . "\t$ep" };
    return defined $id ? "$base [披露][$id]" : "$base [披露]";
}

sub claim_cell { # a claim id -> what {{claims:id}} renders to
    my ($id) = @_;
    my $r = $CLAIM{$id} or return '';
    my ($text, $src, $st, $flag) = @{$r}[2, 3, 5, 9];
    $flag //= '-';
    my $tag = ($st eq '已确认' && $flag eq '-') ? '[披露]' : '[媒体]';
    my $sid = $SRC2{ $src // '' };
    my $ref = defined $sid ? "[$sid]" : '';
    my $paren = ($flag eq '-' || $flag eq '') ? "（$st）" : "（$st；$flag）";
    return "$text$paren$tag$ref";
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
    return ($r->[4] // '') . ' ' . ($r->[5] // '') . '（' . ($r->[6] // '') . '）' if $type eq 'signpost';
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

my %FG_BAND = ('Extreme Fear' => '极度恐惧', Fear => '恐惧', Neutral => '中性', Greed => '贪婪', 'Extreme Greed' => '极度贪婪');
sub fg_cell { # <key> [with band]: the reading cell of the sentiment table. A row the ledger does not hold
    # (a run made before the reading existed) reads 未入账, an n.d. row carries its reason
    my ($k, $with_band) = @_;
    my $r = $FACT{$k};
    return 'n.d.（未入账）' unless $r;
    return 'n.d.（' . ($r->[7] // '') . '）' if $r->[1] eq 'n.d.';
    my $v = $r->[1];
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
            for my $k (qw(price tp_target upside_base tp_bear tp_base tp_bull)) {
                my $r = $FACT{$k};
                push @rows, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            my $as_of = scope_value('as_of');
            push @rows, ['数据截至', $as_of] if defined $as_of;
            push @lines, '', kv_table(['项目', '值'], @rows) if @rows;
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
                if ($r->[1] eq 'n.d.') { push @rows, [$k, 'n.d.（' . ($r->[7] // '') . '）', $unit, '-'] }
                else { push @rows, [$k, $r->[1], $unit, '[测算]'] }
            }
            push @lines, '', kv_table(['项', '值', '单位', '出处'], @rows) if @rows;
            push @lines, '', sentiment_lines();
        }
        elsif ($n == 5) {
            my $days = $FACT{valuation_window_days} ? $FACT{valuation_window_days}[1] : '';
            if (my $suffix = {30 => '30d', 90 => '90d', 365 => '1y'}->{$days}) {
                my $basis = $days == 365 ? '近 365 天实绩' : "近 $days 天之和 × 365 / $days（年化）";
                push @lines, '', "估值历史口径：$basis；目标期限：未来 12 个月。第一法用费用、收入和 TVL（截面）；第二法用收入。";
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
                if ($days != 30) {
                    my @short;
                    for my $m (1, 2) {
                        my $r = $FACT{"compare_30d_tp_method$m"};
                        push @short, ["第 $m 法", fact_cell($r)] if $r && $r->[1] ne 'n.d.';
                    }
                    push @lines, '', '近 30 天年化对照（不参与主目标价或评级）：',
                        kv_table(['方法', '单独对照'], @short) if @short;
                }
            }
            my @rows;
            for my $k (qw(tp_method1 tp_method1_fdv tp_method2 tp_target tp_divergence upside_base)) {
                my $r = $FACT{$k};
                push @rows, [ $HEAD_LABEL{$k} // $k, fact_cell($r) ] if $r;
            }
            push @lines, '', kv_table(['项目', '值'], @rows) if @rows;
            my $adopted = adopted_ruling_id();
            my @rulings = map { [ $_->[0], $_->[3] ] }
                grep { defined $adopted && $_->[0] eq $adopted } current_of_type('ruling');
            push @lines, '', kv_table(['裁定', '分析判断（不是计算口径）'], @rulings) if @rulings;
            my @mults;
            for my $r (facts_rows($run)) {
                my $k = $r->[0] // '';
                push @mults, [ $k, fact_cell($r), $r->[7] // '-' ] if $k =~ /\A(p[0-9]{2}_mult_|peer_median_mult_)/;
            }
            push @lines, '', kv_table(['项目', '值', '输入与样本'], @mults) if @mults;
        }
        elsif ($n == 6) {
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
                push @events, [$e->[6], $e->[3], $progress{$e->[5] // ''} // '进度未核实', $e->[8],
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
    # a degrade is a limitation the reader has to see next to its reason: nobody but the driver looked at the claims
    push @lines9, '核验未独立：主张没有经过第二个核验者反驳，标「未独立核验」；装上 research skill'
        . '（https://github.com/counterfactual5/research）可获得独立核验。'
        if $tv =~ /\A源不可用/;
    my $fg = $FACT{fear_greed};
    if ($fg && $fg->[1] ne 'n.d.') { # the one sentiment reading the ledger holds; positioning is still not fetched
        my $c = $FACT{fear_greed_class};
        my $band = $c && $c->[1] ne 'n.d.' ? '，' . ($FG_BAND{ $c->[1] } // $c->[1]) : '';
        push @lines9, '', '情绪与仓位：情绪只取全市场的恐惧与贪婪指数（最新读数 ' . $fg->[1] . $band . '，截至 '
            . fg_day('fear_greed') . '；Alternative.me 口径，不是本资产的情绪）；资金费率与未平仓量未取，仓位未覆盖。';
    }
    {
        my $why = $fg ? 'n.d.（' . ($fg->[7] // '') . '）' : '未入账';
        push @lines9, '', '情绪与仓位：未覆盖（恐惧与贪婪指数' . $why . '）；未取资金费率、未平仓量；不以价格强弱替代。';
    }
    my @stages = map { [ ($_->[0] // ''), ($_->[1] // '') ] } read_tsv("$run/state.tsv");
    push @lines9, '', kv_table(['阶段', '状态'], @stages);
    push @lines9, '', kv_table(['类别', '状态', '说明', '来源', '严重度', '所影响的论点'],
        map { [ $_, $cov{$_}, '-', '-', '-', '-' ] } @CATS);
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
        next if $text =~ /\[推断\]/; # a paragraph marked as an inference is exempt as a whole
        my $masked = placeholder_mask($text);
        while ($masked =~ /(-?[0-9]+(?:\.[0-9]+)?)\s*(亿美元|万美元|亿枚|万枚|美元|枚|%|倍)/g) {
            my ($num, $word) = ($1, $2);
            next if ledger_has_number($num, $word);
            push @out, "第 $n 章：「" . sentence_around($masked, $-[0]) . "」里的 $num $word 对不上账本"
                . '——改法：换成 {{facts:<键>}} 这样的占位引用，或删掉；或把这一段标为 [推断]';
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
    my $cov_table = grep { $_ eq '| 类别 | 状态 | 说明 | 来源 | 严重度 | 所影响的论点 |' } @ch9;
    push @out, '第 9 章缺覆盖范围块（「覆盖范围：」那一行或七类的三态覆盖表）' unless $cov_line && $cov_table;
    # 3 the numbers of the judgment text
    push @out, check_judgment_numbers();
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
    # 5 scenarios with signposts, the rating on its band
    push @out, check_band();
    # 6 the causal sentences of chapter 4 while the move is ordinary
    push @out, check_causal();
    # 7 the closing line
    my @nonblank = grep { /\S/ } split /\n/, $content;
    push @out, '报告末尾缺「' . $CLOSE_LINE . '」' unless @nonblank && $nonblank[-1] eq $CLOSE_LINE;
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
    state_set($run, 'report', 'done');
    reseal($run);
    # the file is written once more so the stage table it carries shows report=done: a later --check
    # re-renders from the finished ledger, and one ledger must render the same bytes every time
    write_atomic("$run/REPORT.md", render_report());
    print "报告完成\n";
    exit 0;
}

usage_die();
