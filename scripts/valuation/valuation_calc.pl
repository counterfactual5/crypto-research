#!/usr/bin/perl
# valuation_calc.pl <run dir> peer add --coingecko <id> --llama <slug> --basis "<basis>" [--paprika <CoinPaprika id>]
#               (the three options repeat, in that order, to register several peers with one /coins/markets request)
#               | valuation_calc.pl <run dir> assumption add --key <k> --value <v> --basis "<basis>" [--evidence <fact key or claim id>] [--tier <A|B|C|D>，holder_share 必填]
#               | valuation_calc.pl <run dir> scenario add --name <bear|base|bull> --text "<text>" --revenue <ratio> --multiple <ratio> [--facts <keys>] [--claims <ids>]
#               | valuation_calc.pl <run dir> ruling add --follow <1|2> --reason "<reason>"
#               | valuation_calc.pl <run dir> calc [--window <30d|90d|365d>]
#               | valuation_calc.pl <run dir> gate            (the entry maps valuation --done to this)
# Registers a peer, an assumption, a scenario, a ruling or a signpost of a scenario (that one lives in
# thesis_calc.pl), runs the script part (docs/design/pipeline.md §7) or the stage's gate. Before the
# thesis stage is done every action exits 3 with the GATE line; after this stage is done every action
# that writes exits 3 too. The calc reads only what the ledger holds and writes once, reseals once; a
# refusal writes nothing. Exit: 0 ok | 1 refused | 2 usage | 3 gate not met.
use strict;
use warnings;
use Encode ();
use Ledger qw(facts_rows facts_upsert claims_rows judgments_rows judgments_append judgments_set_state
              peers_rows peers_append state_get state_set reseal utc_now table_get);
use Fetch qw(fetch_json retry_down);
use DefiLlama qw(tvl_probe chart_points window_sum);

my $usage = <<'EOF';
usage: valuation_calc.pl <run dir> peer add --coingecko <id> --llama <slug> --basis "<basis>" [--paprika <CoinPaprika id>]   (repeat the three options for several peers)
       valuation_calc.pl <run dir> assumption add --key <supply_12m|revenue_growth|holder_share|discount_rate> --value <v> --basis "<basis>" [--evidence <ref>] [--tier <A|B|C|D>，holder_share 必填]
       valuation_calc.pl <run dir> scenario add --name <bear|base|bull> --text "<text>" --revenue <r> --multiple <m> [--facts <keys>] [--claims <ids>]
       valuation_calc.pl <run dir> ruling add --follow <1|2> --reason "<reason>"
       valuation_calc.pl <run dir> calc [--window <30d|90d|365d>]
       valuation_calc.pl <run dir> gate
EOF

my $run = shift @ARGV or die $usage;
die "valuation_calc: $run is not a run directory\n" unless -d $run;
my $action = shift @ARGV // die $usage;
my $run_id = ($run =~ m{([^/]+)\z})[0];

my $NOW = utc_now();

sub usage_die { print STDERR "error: $_[0]" if @_; print STDERR $usage; exit 2 }
sub refuse { print STDERR "REFUSED: $_[0]\n"; exit 1 }
sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }
sub has_break { return $_[0] =~ /\t/ || $_[0] =~ /\n/ }
sub hs_tier_band { # <$tier> -> ($lo, $hi, $label) of the soft band, or empty list when outside A-D
    my ($t) = @_;
    return (75, 100, '合约硬约束')     if defined $t && $t eq 'A';
    return (40, 75,  '承诺比例但可调') if defined $t && $t eq 'B';
    return (10, 40,  '纯自由裁量')     if defined $t && $t eq 'C';
    return (0,  0,   '无捕获路径')     if defined $t && $t eq 'D';
    return ();
}
sub hs_tier_usage_msg { # single-line usage hint listing every tier label in order A B C D
    return 'holder_share 须带 --tier A|B|C|D：A 合约硬约束 75%–100%，B 承诺比例但可调 40%–75%，C 纯自由裁量 10%–40%，D 无捕获路径 0%（数值偏离区间为软提示，不拒写；分母为已入账收入基数中流向持币人的比例）';
}
sub num_of { # a string -> a number, undef when it is not one
    my ($v) = @_;
    return undef if !defined $v || ref $v || $v eq '';
    return undef unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
    return $v + 0;
}
sub is_num { return defined num_of($_[0]) ? 1 : 0 }
sub fmt { my ($x) = @_; return 'n.d.' unless defined $x; return sprintf('%.12g', $x) }
sub round4 { return sprintf('%.4f', $_[0]) + 0 }
sub median { my @s = sort { $a <=> $b } @_; my $n = @s; return $n % 2 ? $s[($n - 1) / 2] : ($s[$n / 2 - 1] + $s[$n / 2]) / 2 }
sub raw_name { my ($s) = @_; $s =~ s/[^A-Za-z0-9_]/_/g; return $s } # raw bodies carry no '-' or '.'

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

sub count_opt { # <name>: how many times the option appears in the rest of @ARGV, --name v and --name=v alike
    my ($name) = @_;
    my $n = 0;
    for my $a (@ARGV) { $n++ if $a eq $name || $a =~ /\A\Q$name\E=/ }
    return $n;
}

sub peer_groups { # the rest of @ARGV -> one hash per peer: {cg, slug, basis, paprika}. A group is
    # --coingecko <id> --llama <slug> --basis "<basis>" [--paprika <id>] and groups repeat in that order;
    # pairing by position would register one coin's id with another coin's slug, so an option out of
    # order, a group missing one of the three or an unknown option is a usage error.
    my %key = ('--coingecko' => 'cg', '--llama' => 'slug', '--basis' => 'basis');
    my @groups;
    while (@ARGV) {
        my %g = (paprika => '');
        for my $name (qw(--coingecko --llama --basis)) {
            my $a = @ARGV ? shift @ARGV : '';
            my $val;
            if ($a =~ /\A\Q$name\E=(.*)\z/s) { $val = $1 }
            elsif ($a eq $name) {
                usage_die("$name needs a value\n") unless @ARGV;
                $val = shift @ARGV;
            }
            else {
                usage_die("每一组要按 --coingecko <id> --llama <协议标识> --basis \"<依据>\" 的顺序给齐\n");
            }
            $g{ $key{$name} } = $val;
        }
        if (@ARGV && ($ARGV[0] eq '--paprika' || $ARGV[0] =~ /\A--paprika=/)) {
            my $a = shift @ARGV;
            if ($a =~ /\A--paprika=(.*)\z/s) { $g{paprika} = $1 }
            else {
                usage_die("--paprika needs a value\n") unless @ARGV;
                $g{paprika} = shift @ARGV;
            }
        }
        push @groups, \%g;
    }
    return @groups;
}

my %WINDOW = ( '30d' => ['30d', 30], '90d' => ['90d', 90], '365d' => ['1y', 365] );
sub booked_window { return state_get($run, 'valuation_window') // '365d' }

sub thesis_done_p { return (state_get($run, 'thesis') // '') eq 'done' }
sub valuation_done_p { return (state_get($run, 'valuation') // '') eq 'done' }

sub stage_gates_write { # every valuation action that writes runs behind these two
    gate_fail('论点阶段还没完成：估值接在论点之后（next 会给出命令）') unless thesis_done_p();
    gate_fail('估值阶段已完成，账本不再改写；要改估值，另起一个新运行') if valuation_done_p();
}

my $BAND_LINE = '评级口径: 买入 >15% · 增持 5-15% · 中性 -5-5% · 减持 <-5%（较现价的目标空间）';
# supply_12m vs circ_supply: assumption add refuses outside [1/3, 3]; valuation --done GATEs outside [0.5, 2.0]
# (a copy of the smoke fixture 260000000 onto a ~50M-circ asset). Absent/n.d./non-positive circ skips.
my $SUPPLY_ASSUME_LO = 1 / 3;
my $SUPPLY_ASSUME_HI = 3;
my $SUPPLY_GATE_LO = 0.5;
my $SUPPLY_GATE_HI = 2.0;
# substantive unlocks claim + supply_12m ≈ circ → GATE (unlock schedule ignored in the denominator)
my $SUPPLY_UNLOCK_FLAT_MAX = 0.02;
# Cross-comp sanity (valuation --done): a peer fee/revenue multiple vs the subject's own of the same kind.
# Ratio >100 either way (or absolute fee multiple >1000) GATEs; median fee mult >20× subject is a soft NOTE.
# Legitimate AI-infra comps that are merely 2–5× apart stay quiet.
my $PEER_MULT_RATIO_MAX = 100;
my $PEER_FEE_MULT_ABS_MAX = 1000;
my $PEER_MEDIAN_SOFT_RATIO = 20;
# peer flow as_of older than the subject's same-window as_of by more than this many UTC days
# is dropped from the median (Chutes-style series that stopped months earlier must not enter a 30d primary)
my $PEER_STALE_GRACE_DAYS = 14;
sub gate_peer { # the no-peer gate names the command with this run's id
    return "估值还没有同业：先用 peer $run_id add --coingecko <CoinGecko id> --llama <协议标识> --basis \"<依据>\" 登记同业";
}

sub parse_utc_epoch { # YYYY-MM-DDTHH:MM:SSZ -> epoch seconds, or undef
    my ($s) = @_;
    return undef unless defined $s && $s =~ /\A(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})Z\z/;
    require Time::Local;
    return Time::Local::timegm($6, $5, $4, $3, $2 - 1, $1);
}

sub fact_as_of { # <fact map> <key> -> as_of string or undef
    my ($fm, $key) = @_;
    my $r = $fm->{$key} or return undef;
    my $a = $r->[5] // '';
    return ($a ne '' && $a ne '-') ? $a : undef;
}

sub subject_flow_as_of { # <fact map> <fees_30d|…> -> best as_of for the subject's window end
    my ($fm, $dkey) = @_;
    my @keys = ($dkey);
    if ($dkey =~ /\Afees_/) {
        my $alt = $dkey; $alt =~ s/\Afees_/revenue_/;
        push @keys, $alt;
    }
    elsif ($dkey =~ /\Arevenue_/) {
        my $alt = $dkey; $alt =~ s/\Arevenue_/fees_/;
        push @keys, $alt;
    }
    for my $k (@keys) {
        my $r = $fm->{$k} or next;
        next if ($r->[1] // '') eq 'n.d.'; # a row without a value has no window end
        my $a = fact_as_of($fm, $k);
        return $a if defined $a;
    }
    # the scope's as_of is when the run started, not the end of any flow window: without a subject
    # flow value there is nothing a peer's series can be stale against
    return undef;
}

sub peer_metric_stale_p { # <fact map> <peer id> <denom key e.g. fees_30d> -> 1 when peer as_of is too old
    my ($fm, $pid, $dkey) = @_;
    return 0 unless $dkey =~ /\A(?:fees|revenue|holders_revenue)_/; # TVL is a cross-section; stale rule is for flow series
    my $peer_as = fact_as_of($fm, "${pid}_$dkey");
    return 0 unless defined $peer_as;
    my $subj_as = subject_flow_as_of($fm, $dkey);
    return 0 unless defined $subj_as;
    my ($pe, $se) = (parse_utc_epoch($peer_as), parse_utc_epoch($subj_as));
    return 0 unless defined $pe && defined $se;
    return ($se - $pe) > ($PEER_STALE_GRACE_DAYS * 86400) ? 1 : 0;
}

sub peer_excluded_reason { # <fact map> <peer id> -> verbatim exclude reason, or '' when in sample
    my ($fm, $pid) = @_;
    my $r = $fm->{"peer_excluded_$pid"};
    return '' unless $r && ($r->[1] // '') eq '1';
    my $note = $r->[7] // '';
    return $1 if $note =~ /exclude_reason=(.+)\z/s;
    return $note;
}

sub subject_ids { # -> (coingecko_id or '', llama_slug or '')
    return ((table_get($run, 'scope.tsv', 'coingecko_id') // ''),
            (table_get($run, 'scope.tsv', 'llama_slug') // ''));
}

sub peer_is_subject { # <cg id> <llama slug> -> 1 when either identity matches the subject
    my ($cg, $slug) = @_;
    my ($sub_cg, $sub_slug) = subject_ids();
    return 1 if $sub_cg ne '' && $cg eq $sub_cg;
    return 1 if $sub_slug ne '' && $slug eq $sub_slug;
    return 0;
}

sub circ_supply_num { # -> positive circ_supply number, or undef when absent / n.d. / not usable
    for my $r (facts_rows($run)) {
        next unless ($r->[0] // '') eq 'circ_supply';
        return undef if ($r->[1] // '') eq 'n.d.';
        my $c = num_of($r->[1]);
        return (defined $c && $c > 0) ? $c : undef;
    }
    return undef;
}

sub supply_ratio_msg { # <supply> <circ> <lo> <hi> <kind assume|gate> -> Chinese fix text
    my ($s, $c, $lo, $hi, $kind) = @_;
    my $ratio = $s / $c;
    my $band = $kind eq 'gate' ? sprintf('[%.1f, %.1f]', $lo, $hi) : '[1/3, 3]';
    my $head = $kind eq 'gate' ? 'supply_12m 相对 circ_supply 偏离过大' : 'supply_12m 相对 circ_supply 偏离过大，拒绝登记';
    return sprintf(
        '%s（supply_12m=%s，circ_supply=%s，比值 %s，允许 %s）：按本资产解锁表推算 12 个月后流通量，不要照抄冒烟夹具 260000000',
        $head, fmt($s), fmt($c), fmt($ratio), $band);
}

sub check_supply_vs_circ { # <supply> <lo> <hi> <kind assume|gate> -> (ok, message); ok when circ missing or ratio inside
    my ($s, $lo, $hi, $kind) = @_;
    my $c = circ_supply_num();
    return (1, '') unless defined $c;
    my $ratio = $s / $c;
    return (1, '') if $ratio >= $lo && $ratio <= $hi;
    return (0, supply_ratio_msg($s, $c, $lo, $hi, $kind));
}

# ---------------------------------------------------------------- peer add / exclude / include

if ($action eq 'peer') {
    my $subact = $ARGV[0] // '';
    if ($subact eq 'exclude' || $subact eq 'include') {
        shift @ARGV;
        stage_gates_write();
        my (@want, $reason, $have_reason, $rc, $have_rc, $efacts, $have_efacts, $eclaims, $have_eclaims);
        ($reason, $have_reason, $rc, $have_rc, $efacts, $have_efacts, $eclaims, $have_eclaims)
            = ('', 0, '', 0, '', 0, '', 0);
        while (@ARGV) {
            my $a = shift @ARGV;
            my $v;
            if ($a eq '--peer' || $a eq '--reason' || $a eq '--reason-code' || $a eq '--facts' || $a eq '--claims') {
                usage_die("$a needs a value\n") unless @ARGV;
                $v = shift @ARGV;
            }
            elsif ($a =~ /\A(--peer|--reason|--reason-code|--facts|--claims)=(.*)\z/s) {
                ($a, $v) = ($1, $2);
            }
            else {
                usage_die("unknown option: $a\n");
            }
            if ($a eq '--peer') { push @want, $v; next }
            my $flag_seen = $a eq '--reason' ? \$have_reason : $a eq '--reason-code' ? \$have_rc
                : $a eq '--facts' ? \$have_efacts : \$have_eclaims;
            usage_die("$a given more than once\n") if $$flag_seen;
            $$flag_seen = 1;
            if ($a eq '--reason') { $reason = $v }
            elsif ($a eq '--reason-code') { $rc = $v }
            elsif ($a eq '--facts') { $efacts = $v }
            else { $eclaims = $v }
        }
        usage_die('peer exclude/include 要给 --peer <p01 或 id 或 slug>\n') unless @want;
        if ($subact eq 'include') {
            usage_die("--reason-code/--facts/--claims 只用于 peer exclude，include 不收\n")
                if $have_rc || $have_efacts || $have_eclaims;
            refuse('include --reason 带制表符或换行，拒绝登记') if has_break($reason);
        }
        else {
            my $codes = 'yield_interest|gross_vs_burn|subsidy|double_count|other';
            usage_die("peer exclude 须指定 --reason-code <$codes>\n") if !$have_rc || $rc eq '';
            usage_die("未知 --reason-code $rc（只限 $codes）\n")
                unless $rc =~ /\A(?:yield_interest|gross_vs_burn|subsidy|double_count|other)\z/;
            usage_die("peer exclude 须挂证据：--facts <事实 key,...> 或 --claims <c 编号,...> 至少给一个\n")
                if !$have_efacts && !$have_eclaims;
            usage_die("peer exclude 要给 --reason \"<口径不可比原因>\"\n") unless $have_reason;
        }
        refuse('原因带制表符或换行，拒绝登记') if has_break($reason);
        refuse('peer exclude 的 --reason 不能为空') if $subact eq 'exclude' && $reason eq '';
        my $note_prefix = '';
        if ($subact eq 'exclude') {
            my @refs;
            my %seen_ref;
            my %fact_keys = map { ($_->[0] // '') => 1 } facts_rows($run);
            my %claim_ids = map { ($_->[0] // '') => 1 } claims_rows($run);
            if ($have_efacts) {
                refuse('peer exclude --facts 不能为空或含制表符/换行/分号') if $efacts eq '' || $efacts =~ /[\t\r\n;]/;
                for my $item (split /,/, $efacts, -1) {
                    refuse('peer exclude --facts 含空编号') if $item eq '';
                    refuse("peer exclude --facts 引用了账本里不存在的事实：$item") unless $fact_keys{$item};
                    push @refs, $item unless $seen_ref{$item}++;
                }
            }
            if ($have_eclaims) {
                refuse('peer exclude --claims 不能为空或含制表符/换行/分号') if $eclaims eq '' || $eclaims =~ /[\t\r\n;]/;
                for my $item (split /,/, $eclaims, -1) {
                    refuse('peer exclude --claims 含空编号') if $item eq '';
                    refuse("peer exclude --claims 引用了账本里不存在的主张：$item") unless $claim_ids{$item};
                    push @refs, $item unless $seen_ref{$item}++;
                }
            }
            refuse('peer exclude 至少要有一个有效 --facts 或 --claims 证据编号') unless @refs;
            if ($rc eq 'other') {
                my $compact = $reason;
                $compact =~ s/\s+//g;
                my $chars = eval { Encode::decode('UTF-8', $compact, Encode::FB_CROAK()) };
                $chars = $compact unless defined $chars;
                refuse('peer exclude --reason-code other 为受控兜底码，--reason 去空白后须至少 20 字写明具体不可比原因并挂证据')
                    if length($chars) < 20;
            }
            # reason_code and refs go BEFORE exclude_reason= so peer_excluded_reason's
            # /exclude_reason=(.+)\z extraction keeps returning the verbatim reason only
            $note_prefix = "reason_code=$rc; refs=" . join(',', @refs) . '; ';
        }
        my @all = peers_rows($run);
        my @pids;
        for my $w (@want) {
            my ($hit) = grep { ($_->[0] // '') eq $w } @all;
            ($hit) = grep { ($_->[1] // '') eq $w } @all unless $hit;
            ($hit) = grep { ($_->[2] // '') eq $w } @all unless $hit;
            refuse("未找到已登记的同业：$w（用 p01 编号、CoinGecko id 或协议标识，先 peer $run_id add 登记）") unless $hit;
            my $pid = $hit->[0];
            push @pids, $pid unless grep { $_ eq $pid } @pids;
        }
        my @rows;
        for my $pid (@pids) {
            if ($subact eq 'exclude') {
                push @rows, ["peer_excluded_$pid", '1', '-', '测算', '-', $NOW, $NOW, "${note_prefix}exclude_reason=$reason"];
            }
            else {
                my $r = $reason eq '' ? '恢复纳入倍数样本' : $reason;
                push @rows, ["peer_excluded_$pid", '0', '-', '测算', '-', $NOW, $NOW, "include_reason=$r"];
            }
        }
        facts_upsert($run, @rows);
        reseal($run);
        for my $pid (@pids) {
            if ($subact eq 'exclude') {
                print "$pid 已标为口径排除（未入倍数样本）：$reason\n";
            }
            else {
                print "$pid 已恢复纳入倍数样本\n";
            }
        }
        print "下一步: bash scripts/crypto_research_ctl.sh valuation $run_id（重算后估值账本才会与样本一致）\n";
        exit 0;
    }
    usage_die() unless $subact eq 'add';
    shift @ARGV;
    stage_gates_write();
    # one group is --coingecko <id> --llama <slug> --basis "<basis>" [--paprika <id>]; a single group keeps
    # the order-free parsing it always had, several groups repeat in that order.
    my @groups;
    if (count_opt('--coingecko') > 1) {
        @groups = peer_groups();
        usage_die("--paprika 只在一次登记一个同业时给：一次给多组时整批走 CoinGecko 的一个请求\n")
            if grep { $_->{paprika} ne '' } @groups;
    }
    else {
        my %o = opts_of(qw(--coingecko --llama --basis --paprika));
        my ($cg, $slug, $basis, $paprika) = ($o{'--coingecko'}, $o{'--llama'}, $o{'--basis'}, $o{'--paprika'});
        usage_die("peer add 要给 --coingecko、--llama 与 --basis\n") if $cg eq '' || $slug eq '' || $basis eq '';
        @groups = ({ cg => $cg, slug => $slug, basis => $basis, paprika => $paprika });
    }
    my (%seen_cg, %seen_slug);
    for my $g (@groups) {
        usage_die("peer add 要给 --coingecko、--llama 与 --basis\n") if $g->{cg} eq '' || $g->{slug} eq '' || $g->{basis} eq '';
        usage_die("--coingecko 只能是字母、数字、- 或 _: $g->{cg}\n") if $g->{cg} =~ /[^A-Za-z0-9_-]/;
        usage_die("--llama 只能是字母、数字、- 或 _: $g->{slug}\n") if $g->{slug} =~ /[^A-Za-z0-9_-]/;
        usage_die("--paprika 只能是字母、数字、- 或 _: $g->{paprika}\n")
            if $g->{paprika} ne '' && $g->{paprika} =~ /[^A-Za-z0-9_-]/;
        refuse('依据为空或带制表符/换行，拒绝登记') if has_break($g->{basis});
        my $nb = $g->{basis};
        $nb =~ s/\s+//g;
        my $nbl = lc($nb);
        refuse("同业依据不能只写来源页名或「同上」（$g->{basis}）：写清同赛道机制与费用/收入口径可比理由")
            if $nbl eq 'defillama' || $nbl eq 'defillama协议' || $nbl eq 'defillama协议页'
            || $nbl eq '协议页' || $nbl eq '官方文档' || $nbl eq 'coingecko'
            || $nbl eq 'coingecko页面' || $nbl eq '同上';
        refuse("同业依据不能只是一条 URL（$g->{basis}）：写明可比机制与口径") if $g->{basis} =~ m{^\s*https?://\S+\s*$};
        refuse('同业依据不得写「占位」或「数据不可用」') if $g->{basis} =~ /占位/ || $g->{basis} =~ /数据不可用/;
        refuse("同一批里同一个 CoinGecko id 出现两次是拒绝：$g->{cg}") if $seen_cg{ $g->{cg} }++;
        refuse("同一批里同一个协议标识出现两次是拒绝：$g->{slug}") if $seen_slug{ $g->{slug} }++;
        refuse('同业不能登记成主体自己') if peer_is_subject($g->{cg}, $g->{slug});
    }
    for my $r (peers_rows($run)) { # duplicates are refused before anything is fetched
        for my $g (@groups) {
            refuse("同一个 CoinGecko id 登记第二次是拒绝：$g->{cg}（已在 $r->[0]）") if ($r->[1] // '') eq $g->{cg};
            refuse("同一个协议标识登记第二次是拒绝：$g->{slug}（已在 $r->[0]）") if ($r->[2] // '') eq $g->{slug};
        }
    }

    # both identities are validated against their endpoints before a row is written: an id that is not
    # in the /coins/markets answer, or a slug whose /tvl answer carries no number, refuses the whole
    # registration (pipeline.md §3). One request carries every id of the batch — the free tier counts
    # requests, not ids. --paprika names the CoinPaprika id of the same coin and is read only when
    # /coins/markets does not answer at all, and only for a single peer; an answer that lacks the id stays
    # a refusal, because a live endpoint saying "no such id" is not a source outage.
    my @cgs = map { $_->{cg} } @groups;
    my $ids = join(',', @cgs);
    my $murl = "https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=$ids";
    my $f = retry_down(sub { fetch_json($run, 'p_markets_' . join('_', map { raw_name($_) } @cgs), $murl) });
    my @mk; # one markets record per group: mc, fd, src, ep, mc_note, fd_note, mc_why, fd_why
    if ($f->{class} eq 'ok') {
        my @docs = ref($f->{doc}) eq 'ARRAY' ? @{ $f->{doc} } : ();
        my %by_id = map { (($_->{id} // '') => $_) } grep { ref($_) eq 'HASH' } @docs;
        my @missing_cg = grep { !exists $by_id{$_} } @cgs;
        if (@missing_cg == 1) {
            gate_fail("CoinGecko 的 /coins/markets 里没有这个 id：$missing_cg[0]（检索范围内未发现），不登记、不入账；"
                    . "换一个 --coingecko <id> 重试");
        }
        elsif (@missing_cg) { # name every bad id at once so the caller does not retry one id at a time
            gate_fail("CoinGecko 的 /coins/markets 里没有这些 id（检索范围内未发现，整批不登记、不入账）："
                    . join('、', @missing_cg) . '；删掉或换成正确 id 后整批重试，或逐个登记确认');
        }
        for my $g (@groups) {
            my $obj = $by_id{ $g->{cg} };
            push @mk, { mc => num_of($obj->{market_cap}), fd => num_of($obj->{fully_diluted_valuation}),
                        src => 'CoinGecko', ep => "/api/v3/coins/markets?vs_currency=usd&ids=$ids",
                        mc_note => "inputs: $murl", fd_note => "inputs: $murl",
                        mc_why => '检索范围内未发现（响应无 market_cap）',
                        fd_why => '检索范围内未发现（响应无 fully_diluted_valuation）' };
        }
    }
    elsif (@groups > 1) {
        gate_fail("CoinGecko 的 /coins/markets 没有响应（$f->{reason}），这一批同业一个都不登记、不入账；稍后重试，"
                . "或逐个登记（peer $run_id add --coingecko <id> --llama <协议标识> --basis \"<依据>\" "
                . "[--paprika <CoinPaprika id>]）");
    }
    elsif ($groups[0]{paprika} eq '') {
        gate_fail("CoinGecko 的 /coins/markets 没有响应（$f->{reason}），不登记、不入账；稍后重试 "
                . "peer $run_id add --coingecko $groups[0]{cg} --llama $groups[0]{slug} --basis \"<依据>\"，"
                . "或给出同一个币的 CoinPaprika id 走备用源：--paprika <CoinPaprika id>");
    }
    else {
        my $paprika = $groups[0]{paprika};
        my $purl = "https://api.coinpaprika.com/v1/tickers/$paprika";
        my $p = retry_down(sub { fetch_json($run, 'p_paprika_' . raw_name($paprika), $purl) });
        gate_fail("CoinGecko 的 /coins/markets 没有响应（$f->{reason}），CoinPaprika 的 /v1/tickers 也没有响应"
                . "（$p->{reason}），不登记、不入账；稍后重试 peer $run_id add --coingecko $groups[0]{cg} "
                . "--llama $groups[0]{slug} --basis \"<依据>\" --paprika $paprika") if $p->{class} ne 'ok';
        my $doc = ref($p->{doc}) eq 'HASH' ? $p->{doc} : {};
        gate_fail("CoinPaprika 的 /v1/tickers 里没有这个 id：$paprika（检索范围内未发现），不登记、不入账；"
                . "换一个 --paprika <id> 重试") unless ($doc->{id} // '') eq $paprika;
        my $usd = (ref($doc->{quotes}) eq 'HASH' && ref($doc->{quotes}{USD}) eq 'HASH') ? $doc->{quotes}{USD} : {};
        my %m = (mc => num_of($usd->{market_cap}), fd => undef, src => 'CoinPaprika',
                 ep => "/v1/tickers/$paprika", mc_note => "inputs: $purl",
                 mc_why => '检索范围内未发现（响应无 market_cap）', fd_note => undef, fd_why => undef);
        my $price = num_of($usd->{price});
        my ($sup, $sup_field) = (num_of($doc->{total_supply}), 'total_supply');
        if (!defined $sup) { ($sup, $sup_field) = (num_of($doc->{max_supply}), 'max_supply') }
        if (defined $price && defined $sup) { # the free tier carries no FDV field: it is derived, and says so
            $m{fd} = $price * $sup;
            $m{fd_note} = 'inputs: price,' . $sup_field . "（CoinPaprika $m{ep}）；口径: 价格 × "
                        . ($sup_field eq 'total_supply' ? '总量' : '最大供应量');
        }
        else {
            $m{fd_why} = '检索范围内未发现（响应无 price 或 total_supply/max_supply）';
        }
        push @mk, \%m;
    }

    my @tv; # one TVL probe per group before the ledger is touched
    for my $g (@groups) {
        my $t = tvl_probe($run, $g->{slug}, 'p_tvl_' . raw_name($g->{slug}));
        if ($t->{class} eq 'down') {
            gate_fail("DefiLlama 的 /tvl 没有响应（$t->{reason}），不登记、不入账；稍后重试 "
                    . "peer $run_id add --coingecko $g->{cg} --llama $g->{slug} --basis \"<依据>\"");
        }
        # Empty / non-numeric TVL is allowed (AI app tokens often have no DeFi TVL); slug is
        # confirmed below via fees/revenue charts when TVL is missing (an earlier live run hit this).
        push @tv, $t;
    }
    my @charts; # per group: the fees, revenue and holders_revenue charts, fetched before anything is written
    for my $g (@groups) {
        my @pair;
        for my $pair (['fees', 'dailyFees'], ['revenue', 'dailyRevenue'], ['holders_revenue', 'dailyHoldersRevenue']) {
            my ($k, $dt) = @$pair;
            push @pair, chart_points($run, $g->{slug}, $dt, 'p_' . $k . '_' . raw_name($g->{slug}));
        }
        push @charts, \@pair;
    }
    my @bad_slugs;
    for my $i (0 .. $#groups) {
        next if defined $tv[$i]->{value};
        my ($fees_ch, $rev_ch) = @{ $charts[$i] };
        my $fees_ok = ($fees_ch->{class} // '') eq 'ok' && $fees_ch->{vals} && @{ $fees_ch->{vals} };
        my $rev_ok  = ($rev_ch->{class} // '') eq 'ok' && $rev_ch->{vals} && @{ $rev_ch->{vals} };
        next if $fees_ok || $rev_ok;
        my $why = ($tv[$i]->{reason} // '') ne '' ? $tv[$i]->{reason} : '检索范围内未发现（TVL 响应不是数字）';
        push @bad_slugs, "$groups[$i]->{slug}（TVL 非数字且费用/收入图皆空：$why）";
    }
    if (@bad_slugs == 1) {
        gate_fail("DefiLlama 协议标识无法确认：$bad_slugs[0]，不登记、不入账；换一个 --llama <协议标识> 重试");
    }
    elsif (@bad_slugs) {
        gate_fail('DefiLlama 协议标识无法确认（整批不登记、不入账）：' . join('；', @bad_slugs)
                . '；把无法确认的 --llama <协议标识> 换掉后整批重试');
    }

    my @ids = peers_append($run, map { [$_->{cg}, $_->{slug}, $_->{basis}] } @groups);
    my @rows;
    for my $i (0 .. $#groups) {
        my ($m, $t, $ch, $pid) = ($mk[$i], $tv[$i], $charts[$i], $ids[$i]);
        push @rows, defined $m->{mc} ? ["${pid}_market_cap", $m->{mc}, 'USD', $m->{src}, $m->{ep}, $NOW, $NOW, $m->{mc_note}]
                                    : ["${pid}_market_cap", 'n.d.', 'USD', $m->{src}, $m->{ep}, $NOW, $NOW, $m->{mc_why}];
        if (defined $m->{fd}) {
            # a derived FDV is a 测算 row: the source column says so and the endpoint column stays empty, the
            # note names the endpoint it was computed from
            my $derived = $m->{src} eq 'CoinPaprika';
            push @rows, ["${pid}_fdv", $m->{fd}, 'USD', $derived ? '测算' : $m->{src}, $derived ? '-' : $m->{ep},
                         $NOW, $NOW, $m->{fd_note}];
        }
        else {
            push @rows, ["${pid}_fdv", 'n.d.', 'USD', $m->{src}, $m->{ep}, $NOW, $NOW, $m->{fd_why}];
        }
        if (defined $t->{value}) {
            push @rows, ["${pid}_tvl", $t->{value}, 'USD', 'DefiLlama', $t->{endpoint}, $NOW, $NOW,
                         "inputs: $t->{url}（响应是裸数字，没有时间戳）"];
        }
        else {
            push @rows, ["${pid}_tvl", 'n.d.', 'USD', 'DefiLlama', $t->{endpoint}, $NOW, $NOW,
                         $t->{reason} ne '' ? $t->{reason} : '检索范围内未发现（TVL 响应不是数字）'];
        }
        for my $j (0, 1, 2) {
            my ($k, $p) = (('fees', 'revenue', 'holders_revenue')[$j], $ch->[$j]);
            my $asof = defined $p->{as_of} ? $p->{as_of} : $NOW;
            for my $w (['30d', 30], ['90d', 90], ['1y', 365]) {
                my ($suf, $need) = @$w;
                my ($sum, $why, $tail) = window_sum($p, $need);
                push @rows, ["${pid}_${k}_$suf", defined $sum ? $sum : 'n.d.', 'USD', 'DefiLlama', $p->{endpoint}, $asof, $NOW,
                             defined $sum ? "inputs: $p->{endpoint} 的 totalDataChart " . ($tail ne '' ? $tail : "末尾 $need 天之和") : $why];
            }
        }
    }
    facts_upsert($run, @rows);
    reseal($run);
    print "$_\n" for @ids;
    exit 0;
}

# ---------------------------------------------------------------- assumption add

if ($action eq 'assumption') {
    usage_die() unless ($ARGV[0] // '') eq 'add';
    shift @ARGV;
    stage_gates_write();
    my $n_tier = count_opt('--tier');
    my %o = opts_of(qw(--key --value --basis --evidence --tier));
    my ($key, $value, $basis, $ev, $tier) = ($o{'--key'}, $o{'--value'}, $o{'--basis'}, $o{'--evidence'}, $o{'--tier'});
    my %keys = map { $_ => 1 } qw(supply_12m revenue_growth holder_share discount_rate);
    usage_die("--key 只能是 supply_12m、revenue_growth、holder_share 或 discount_rate: $key\n")
        unless $keys{ $key };
    usage_die("--value 不是数: " . (defined $value ? $value : '') . "\n") unless defined $value && is_num($value);
    my $v = num_of($value);
    usage_die("supply_12m 要大于 0: $value\n") if $key eq 'supply_12m' && $v <= 0;
    usage_die("holder_share 要在 0 到 100 之间: $value\n") if $key eq 'holder_share' && ($v < 0 || $v > 100);
    usage_die("discount_rate 要大于 0: $value\n") if $key eq 'discount_rate' && $v <= 0;
    if ($key eq 'holder_share') {
        my ($hs_t) = hs_tier_band($tier);
        usage_die(hs_tier_usage_msg() . "\n") if $n_tier != 1 || !defined $hs_t;
    }
    else {
        usage_die("--tier 只用于 --key holder_share\n") if $n_tier != 0;
    }
    refuse('缺依据，或依据带制表符/换行，拒绝登记') if $basis eq '' || has_break($basis);
    refuse('assumption basis 不得写「占位」或「数据不可用」：无依据占位值会污染目标价分母')
        if $basis =~ /占位/ || $basis =~ /数据不可用/;
    if ($ev ne '') {
        my %facts = map { $_->[0] => $_ } facts_rows($run);
        my %claims = map { $_->[0] => 1 } claims_rows($run);
        refuse("证据不存在：$ev（--evidence 给事实 key 或主张编号）") unless $facts{ $ev } || $claims{ $ev };
        refuse("证据事实 $ev 当前值为 n.d.，缺失事实不能充当假设 --evidence")
            if $facts{ $ev } && ($facts{ $ev }->[1] // '') eq 'n.d.';
    }
    if ($key eq 'supply_12m') {
        my ($ok, $msg) = check_supply_vs_circ($v, $SUPPLY_ASSUME_LO, $SUPPLY_ASSUME_HI, 'assume');
        refuse($msg) unless $ok;
    }
    my ($new_id) = judgments_append($run, ['assumption', '-', "$key=$value（依据：$basis）", $key, $value,
                                           '-', '-', ($ev ne '' ? $ev : '[待证据]'), '-',
                                           ($ev ne '' ? $ev : '-'), ($ev ne '' ? '-' : '待证据'), $NOW]);
    for my $r (judgments_rows($run)) { # the same key again supersedes the older rows
        next unless ($r->[1] // '') eq 'assumption' && ($r->[4] // '') eq $key
                 && ($r->[11] // '') !~ /\A已被 / && ($r->[0] // '') ne $new_id;
        judgments_set_state($run, $r->[0], "已被 $new_id 取代");
    }
    if ($key eq 'holder_share') {
        # Soft-band tag lives in facts.tsv so judgments.tsv assumption rows keep their exact 13-column shape.
        # Upserted in the same step as the new assumption, sealed once together with supersede states.
        my ($lo, $hi) = hs_tier_band($tier);
        facts_upsert($run, ['holder_share_tier', $tier, '-', '测算', '-', $NOW, $NOW,
            "tier=$tier; band=$lo-$hi; value=$value; hs_id=$new_id"]);
    }
    reseal($run);
    print "$new_id\n";
    exit 0;
}

# ---------------------------------------------------------------- scenario add

if ($action eq 'scenario') {
    usage_die() unless ($ARGV[0] // '') eq 'add';
    shift @ARGV;
    stage_gates_write();
    my %o = opts_of(qw(--name --text --revenue --multiple --facts --claims));
    my ($name, $text, $rev, $mult, $flist, $clist)
        = ($o{'--name'}, $o{'--text'}, $o{'--revenue'}, $o{'--multiple'}, $o{'--facts'}, $o{'--claims'});
    my %names = map { $_ => 1 } qw(bear base bull);
    usage_die("--name 只能是 bear、base 或 bull: $name\n") unless $names{ $name };
    usage_die("--revenue 不是正数: " . (defined $rev ? $rev : '') . "\n")
        unless defined $rev && is_num($rev) && num_of($rev) > 0;
    usage_die("--multiple 不是正数: " . (defined $mult ? $mult : '') . "\n")
        unless defined $mult && is_num($mult) && num_of($mult) > 0;
    usage_die("中性情景的两个比例都要是 1\n") if $name eq 'base' && (num_of($rev) != 1 || num_of($mult) != 1);
    usage_die("情景要引用事实或主张：给 --facts、--claims 至少一个\n") if $flist eq '' && $clist eq '';
    refuse('缺经营假设，或假设带制表符/换行，拒绝登记') if $text eq '' || has_break($text);
    # drivers often repeat the grade tag in --text ("bear：..."); the row already prefixes "$name："
    while ($text =~ /\A\Q$name\E(?::|\xEF\xBC\x9A)\s*(.+)\z/s) { $text = $1 }
    refuse('引用清单带制表符/换行，拒绝登记') if has_break($flist) || has_break($clist);
    my %facts = map { $_->[0] => 1 } facts_rows($run);
    my %claims = map { $_->[0] => 1 } claims_rows($run);
    my @refs;
    for my $pair (['主张', $clist, \%claims], ['事实', $flist, \%facts]) {
        my ($word, $list, $known) = @$pair;
        next if $list eq '';
        for my $item (split /,/, $list, -1) {
            refuse("引用的${word}清单里有空项（只有逗号、连续的逗号或收尾的逗号），拒绝登记") if $item eq '';
            refuse("引用的${word}不存在：$item") unless $known->{ $item };
            push @refs, $item;
        }
    }
    my ($new_id) = judgments_append($run, ['scenario', '-', "$name：$text", 'revenue,multiple',
                                           "$rev,$mult", '12 个月后', '-', '-', '-', join(';', @refs), '-', $NOW]);
    for my $r (judgments_rows($run)) { # the same grade again supersedes the older rows
        next unless ($r->[1] // '') eq 'scenario' && ($r->[3] // '') =~ /\A\Q$name\E：/
                 && ($r->[11] // '') !~ /\A已被 / && ($r->[0] // '') ne $new_id;
        judgments_set_state($run, $r->[0], "已被 $new_id 取代");
    }
    reseal($run);
    print "$new_id\n";
    exit 0;
}

# ---------------------------------------------------------------- ruling add

if ($action eq 'ruling') {
    usage_die() unless ($ARGV[0] // '') eq 'add';
    shift @ARGV;
    stage_gates_write();
    my %o = opts_of(qw(--follow --reason));
    my ($follow, $reason) = ($o{'--follow'}, $o{'--reason'});
    usage_die("--follow 只能是 1 或 2: $follow\n") unless $follow eq '1' || $follow eq '2';
    refuse('缺原因，或原因带制表符/换行，拒绝登记') if $reason eq '' || has_break($reason);
    my %fm = map { $_->[0] => $_ } facts_rows($run);
    for my $k (qw(tp_method1 tp_method2)) { # a ruling only makes sense once both methods have a value
        my $r = $fm{$k};
        refuse("两法还没有各自的结果（$k 没有值）：先执行 valuation <运行编号>")
            unless $r && $r->[1] ne 'n.d.' && defined num_of($r->[1]);
    }
    my ($new_id) = judgments_append($run, ['ruling', '-', "目标价跟第 $follow 法；另一法折价的原因：$reason",
                                           'tp_method1,tp_method2', $follow, booked_window(), '-', '-', '-',
                                           'tp_method1;tp_method2', '-', $NOW]);
    for my $r (judgments_rows($run)) { # a second ruling supersedes the first
        next unless ($r->[1] // '') eq 'ruling' && ($r->[11] // '') !~ /\A已被 /
                 && ($r->[0] // '') ne $new_id;
        judgments_set_state($run, $r->[0], "已被 $new_id 取代");
    }
    reseal($run);
    print "$new_id\n";
    exit 0;
}

# ---------------------------------------------------------------- the computation (calc and gate share it)

sub active_of { # <type>: the judgment rows of the type nothing superseded
    my ($type) = @_;
    return grep { ($_->[1] // '') eq $type && ($_->[11] // '') !~ /\A已被 / } judgments_rows($run);
}

sub fact_map {
    my %m;
    for my $r (facts_rows($run)) { $m{ $r->[0] } = $r unless exists $m{ $r->[0] } }
    return \%m;
}
sub fnum { # <map> <key> -> the number the row holds, undef when the row is n.d., absent or not a number
    my ($fm, $k) = @_;
    my $r = $fm->{$k};
    return undef unless $r && $r->[1] ne 'n.d.';
    return num_of($r->[1]);
}
sub fnd_reason { # <map> <key> -> the n.d. reason of the row, undef when the row has a value
    my ($fm, $k) = @_;
    my $r = $fm->{$k};
    return ($r && $r->[1] eq 'n.d.') ? $r->[7] : undef;
}

# key => [numerator fact, denominator fact, 口径 numerator, 口径 denominator, annualized in the denominator]
our %MDEF = (
    fees        => ['market_cap',   'fees_30d',   '市值',       '年化费用', 1],
    revenue     => ['market_cap',   'revenue_30d', '市值',      '年化收入', 1],
    tvl         => ['market_cap',   'tvl',        '市值',       'TVL',      0],
    fees_fdv    => ['fdv',          'fees_30d',   '完全稀释估值', '年化费用', 1],
    revenue_fdv => ['fdv',          'revenue_30d', '完全稀释估值', '年化收入', 1],
    tvl_fdv     => ['fdv',          'tvl',        '完全稀释估值', 'TVL',      0],
    holders_revenue     => ['market_cap', 'holders_revenue_30d', '市值', '年化持币人收入', 1],
    holders_revenue_fdv => ['fdv',        'holders_revenue_30d', '完全稀释估值', '年化持币人收入', 1],
);
my @MKEYS = qw(fees revenue tvl fees_fdv revenue_fdv tvl_fdv holders_revenue holders_revenue_fdv);

sub mult_of { # <map> <peer id or ''> <key> -> (value or undef, reason or undef)
    # the reason follows the input row's own reason when that row is n.d. (a short window stays
    # 历史不足, a missing endpoint stays 检索范围内未发现); an absent row becomes 源不可用（缺：<键>）
    my ($fm, $pre, $k, $days) = @_;
    my $d = $MDEF{ $k };
    my $nkey = $pre eq '' ? $d->[0] : "${pre}_$d->[0]";
    my $dkey = $pre eq '' ? $d->[1] : "${pre}_$d->[1]";
    my ($nv, $dv) = (fnum($fm, $nkey), fnum($fm, $dkey));
    my (@missing, $inh);
    for my $pair ([$nkey, $nv], [$dkey, $dv]) {
        next if defined $pair->[1];
        push @missing, $pair->[0];
        my $r = fnd_reason($fm, $pair->[0]);
        $inh = $r if !defined $inh && defined $r && $r ne '';
    }
    if (@missing) {
        my $reason = defined $inh ? $inh : '源不可用（缺：' . join(',', @missing) . '）';
        return (undef, $reason);
    }
    return (undef, "检索范围内未发现（$dkey 为零，不能作分母）") if $dv == 0; # a zero denominator is simply unusable; no input is missing
    my $den = $d->[4] ? $dv * 365 / $days : $dv;
    return ($nv / $den, undef);
}

sub annualized { return defined $_[0] ? $_[0] * 365 / $_[1] : undef }

sub claim_text_plain { # strip optional （备注：…） suffix the claims writer may append
    my ($t) = @_;
    $t = '' unless defined $t;
    $t =~ s/（备注：.*）\z//;
    return $t;
}

sub substantive_claims_p { # <topic> -> 1 when any claim of that topic is not exactly 检索范围内未发现
    my ($topic) = @_;
    for my $c (claims_rows($run)) {
        next unless ($c->[1] // '') eq $topic;
        return 1 if claim_text_plain($c->[2]) ne '检索范围内未发现';
    }
    return 0;
}

sub only_absent_claims_p { # <topic> -> 1 when the topic has ≥1 claim and every plain text is 检索范围内未发现
    my ($topic) = @_;
    my $n = 0;
    for my $c (claims_rows($run)) {
        next unless ($c->[1] // '') eq $topic;
        $n++;
        return 0 if claim_text_plain($c->[2]) ne '检索范围内未发现';
    }
    return $n > 0 ? 1 : 0;
}

# Method 2 discounts holder accrual (burn / buyback-burn / fee share), not treasury cash.
# No path → n.d.; missing value_capture rows (unit fixtures) do not block.
sub holder_path_missing_reason {
    my ($hs) = @_;
    return '源不可用（无持币人路径：holder_share=0；第二法折的是持币人经济流，不是金库余额）'
        if defined $hs && $hs == 0;
    return '源不可用（无持币人路径：价值捕获主张为检索范围内未发现）'
        if only_absent_claims_p('value_capture');
    return undef;
}

sub compute { # -> everything one calc pass books and the gate re-derives
    my ($window, $comparison, $ignore_excl) = @_;
    my ($suffix, $days) = @{ $WINDOW{$window} };
    my $fee = "fees_$suffix";
    my $revenue = "revenue_$suffix";
    local %MDEF = map {
        my @def = @{ $MDEF{$_} };
        $def[1] =~ s/_30d\z/_$suffix/;
        ($_ => \@def)
    } @MKEYS;
    my $flow_basis = $days == 365 ? '近 365 天实绩' : "年化 = 近 $days 天之和 × 365 / $days";
    my $fm = fact_map();
    my @peers = peers_rows($run);
    my %ass; # assumption key -> [id, value string]
    my %ass_basis;
    for my $r (active_of('assumption')) {
        $ass{ $r->[4] } = [ $r->[0], $r->[5] ];
        $ass_basis{ $r->[4] } = $r->[3] // '';
    }
    my %scen; # grade -> row
    for my $r (active_of('scenario')) { $scen{ (($r->[3] // '') =~ /\A([^：]+)：/)[0] } = $r }
    my ($ruling) = $comparison ? () : grep { ($_->[6] // '') eq $window } reverse active_of('ruling');
    my %has_sp; # scenario id -> 1
    for my $r (judgments_rows($run)) {
        $has_sp{ $r->[2] } = 1 if ($r->[1] // '') eq 'signpost';
    }

    my @rows;       # the facts rows of one pass
    my %mult;       # mult key -> value or undef
    my %multnote;   # mult key -> note of the valued row
    my %multreason; # mult key -> reason of the n.d. row

    # the subject's own multiples
    for my $k (@MKEYS) {
        my ($v, $why) = mult_of($fm, '', $k, $days);
        $mult{ $k } = $v;
        my $d = $MDEF{ $k };
        my $koujing = $d->[4] ? "$d->[2] / $d->[3]（$flow_basis）" : "$d->[2] / $d->[3]（不年化）";
        if (defined $v) {
            $multnote{ $k } = "inputs: $d->[0],$d->[1]；口径: $koujing";
            push @rows, ["mult_$k", fmt($v), '倍', '测算', '-', $NOW, $NOW, $multnote{ $k }];
        }
        else {
            $multreason{ $k } = $why // '源不可用（缺：' . "$d->[0],$d->[1]" . '）';
            push @rows, ["mult_$k", 'n.d.', '倍', '测算', '-', $NOW, $NOW, $multreason{ $k }];
        }
    }

    # each peer's multiples
    for my $p (@peers) {
        my $id = $p->[0];
        my $excl_why = $ignore_excl ? '' : peer_excluded_reason($fm, $id);
        for my $k (@MKEYS) {
            my ($v, $why) = mult_of($fm, $id, $k, $days);
            my $d = $MDEF{ $k };
            my $koujing = $d->[4] ? "$d->[2] / $d->[3]（$flow_basis）" : "$d->[2] / $d->[3]（不年化）";
            my $stale = peer_metric_stale_p($fm, $id, $d->[1]);
            if (defined $v) {
                my $note = "inputs: ${id}_$d->[0],${id}_$d->[1]；口径: $koujing";
                $note .= '；序列陈旧，未进中位' if $stale;
                $note .= "；口径排除，未进中位（$excl_why）" if $excl_why ne '';
                push @rows, ["${id}_mult_$k", fmt($v), '倍', '测算', '-', $NOW, $NOW, $note];
            }
            else {
                push @rows, ["${id}_mult_$k", 'n.d.', '倍', '测算', '-', $NOW, $NOW,
                             $why // '源不可用（缺：' . "${id}_$d->[0],${id}_$d->[1]" . '）'];
            }
        }
    }

    # the peer medians with the modified z score (0.6745 × (x − median) ÷ MAD, |z| > 3.5 flags);
    # fewer than three values or a MAD of zero flags nobody. Stale flow series (as_of too old vs subject)
    # and peers excluded via peer exclude stay out of the median — they keep per-peer rows for disclosure.
    my %med; my %sample; my %outliers; my %stale; my %excluded;
    my %medv; my %medid; # in-sample values and peer ids per leg (exact median input set, for spread check)
    for my $k (@MKEYS) {
        my (@v, @have, @stale_ids, @excl_ids, @miss_why);
        my $d = $MDEF{ $k };
        for my $p (@peers) {
            my $pid = $p->[0];
            my $excl_why = $ignore_excl ? '' : peer_excluded_reason($fm, $pid);
            if ($excl_why ne '') { push @excl_ids, $pid; next }
            my ($pv, $pwhy) = mult_of($fm, $pid, $k, $days);
            if (!defined $pv) { push @miss_why, $pwhy // ''; next }
            if (peer_metric_stale_p($fm, $pid, $d->[1])) {
                push @stale_ids, $pid;
                next;
            }
            push @v, $pv;
            push @have, $pid;
        }
        $medv{ $k } = [@v]; $medid{ $k } = [@have];
        $stale{ $k } = @stale_ids ? join(',', @stale_ids) : '';
        $excluded{ $k } = @excl_ids ? join(',', @excl_ids) : '';
        $sample{ $k } = scalar @v;
        $med{ $k } = @v ? median(@v) : undef;
        my @out;
        if (@v >= 3) {
            my $mad = median(map { abs($_ - $med{ $k }) } @v);
            if ($mad != 0) {
                @out = grep { abs(0.6745 * ($v[$_] - $med{ $k }) / $mad) > 3.5 } 0 .. $#v;
            }
        }
        $outliers{ $k } = @out ? join(',', map { $have[$_] } @out) : '无';
        if (defined $med{ $k }) {
            my $note = 'inputs: ' . join(',', map { "$_\_mult_$k" } @have)
                     . "；口径: $d->[2] / $d->[3]"
                     . "；同业 $sample{$k} 个（" . join(',', @have) . "）"
                     . "；离群: $outliers{$k}";
            $note .= "；剔除陈旧: $stale{$k}" if $stale{$k} ne '';
            $note .= "；排除未入样: $excluded{$k}" if $excluded{$k} ne '';
            push @rows, ["peer_median_mult_$k", fmt($med{ $k }), '倍', '测算', '-', $NOW, $NOW, $note];
        }
        else {
            # name the upstream missing class so a leg absent on DefiLlama is not mislabelled an outage
            my $not_found_only = @miss_why && !grep { index($_, '检索范围内未发现') != 0 } @miss_why;
            my $cls = $not_found_only ? '检索范围内未发现' : '源不可用';
            my $why = "${cls}（没有同业有这一项）";
            $why = "源不可用（同业均陈旧或缺失；剔除陈旧: $stale{$k}）" if $stale{$k} ne '';
            $why = "源不可用（同业均排除未入样或缺失；排除未入样: $excluded{$k}）" if $excluded{$k} ne '';
            push @rows, ["peer_median_mult_$k", 'n.d.', '倍', '测算', '-', $NOW, $NOW, $why];
        }
    }

    # method 1: each market-cap (or fdv) peer median multiplies the subject's metric; median only over
    # valid legs. A leg is invalid when its peer median is missing, the subject's metric is missing/n.d.,
    # or (TVL leg) the subject's TVL is zero or non-positive — do not feed a zero TVL into the median.
    # N=0 → 源不可用; N≥1 → compute and remark which legs (pipeline.md §7).
    my $S  = defined $ass{supply_12m}       ? num_of($ass{supply_12m}[1])       : undef;
    my $G  = defined $ass{revenue_growth}   ? num_of($ass{revenue_growth}[1])   : undef;
    my $HS = defined $ass{holder_share}     ? num_of($ass{holder_share}[1])     : undef;
    my $R  = defined $ass{discount_rate}    ? num_of($ass{discount_rate}[1])    : undef;
    my $af = annualized(fnum($fm, $fee), $days);
    my $ar = annualized(fnum($fm, $revenue), $days);
    my $tvl = fnum($fm, 'tvl');

    # peers with a usable fees or revenue multiple in this window (outlier detection needs ≥3, so
    # fewer than two usable peers is not a comps set: no relative method is computed, the rows stay
    # in the ledger as n.d. with that reason, and the stage ends without a rating);
    # a peer whose only usable flow legs are stale does not count
    my $peer_flow_n = 0;
    my @stale_flow;
    for my $p (@peers) {
        my $id = $p->[0];
        next if !$ignore_excl && peer_excluded_reason($fm, $id) ne '';
        my ($fv) = mult_of($fm, $id, 'fees', $days);
        my ($rv) = mult_of($fm, $id, 'revenue', $days);
        my $fees_ok = defined $fv && !peer_metric_stale_p($fm, $id, $MDEF{fees}[1]);
        my $rev_ok  = defined $rv && !peer_metric_stale_p($fm, $id, $MDEF{revenue}[1]);
        if ($fees_ok || $rev_ok) { $peer_flow_n++; next }
        if ((defined $fv && peer_metric_stale_p($fm, $id, $MDEF{fees}[1]))
            || (defined $rv && peer_metric_stale_p($fm, $id, $MDEF{revenue}[1]))) {
            push @stale_flow, $id;
        }
    }
    push @rows, ['valuation_peer_flow_n', $peer_flow_n, '-', '测算', '-', $NOW, $NOW,
                 'inputs: peer fees/revenue multiples'
                 . (@stale_flow ? '；剔除陈旧: ' . join(',', @stale_flow) : '')];
    my $thin = $peer_flow_n < 2;
    my $thin_why = "源不可用（同业费用/收入有效样本不足，n=$peer_flow_n）";
    # With circ_supply n.d. the [0.5, 2.0] ratio gate is blind, so no --evidence or basis wording can vouch
    # for the denominator (r035, twice). A ledger with no circ_supply row at all is a unit fixture: the
    # market stage always books one.
    my $circ_row = $fm->{circ_supply};
    my $unanchored_s = 0;
    if ($ass{supply_12m}) {
        $unanchored_s = 1 if ($circ_row && ($circ_row->[1] // '') eq 'n.d.')
            || ($ass_basis{supply_12m} // '') =~ /数据不可用|占位/;
    }
    my $unanchored_why = '源不可用（流通量 circ_supply 缺失或 supply_12m 依据为占位，分母无法核对，不出目标价）';

    my $leg_build = sub { # <fdv?> -> (\@caps, \@names, \@missing_labels)
        my ($fdv) = @_;
        my $suf = $fdv ? '_fdv' : '';
        my (@caps, @names, @miss);
        for my $pair (['fees', $af, $fee], ['revenue', $ar, $revenue], ['tvl', $tvl, 'tvl']) {
            my ($name, $metric, $subj_key) = @$pair;
            my $med_key = $name . $suf;
            my $pm_key = "peer_median_mult_$med_key";
            if (!defined $med{$med_key}) { push @miss, $pm_key; next }
            if (!defined $metric) { push @miss, $subj_key; next }
            if ($name eq 'tvl' && $metric <= 0) { push @miss, 'tvl（非正，不作第一法腿）'; next }
            push @caps, $med{$med_key} * $metric;
            push @names, $name;
        }
        return (\@caps, \@names, \@miss);
    };

    my ($caps1, $names1, $miss_legs1) = $leg_build->(0);
    my ($tp1, $tp1_why, $method1_n) = (undef, undef, scalar @$caps1);
    if ($unanchored_s) {
        $tp1_why = $unanchored_why;
    }
    elsif ($thin) {
        $tp1_why = $thin_why;
    }
    elsif (!defined $S) {
        $tp1_why = '源不可用（缺：supply_12m）';
    }
    elsif ($method1_n < 1) {
        $tp1_why = '源不可用（有效腿: 0；缺：' . join(',', @$miss_legs1) . '）';
    }
    else {
        $tp1 = median(@$caps1) / $S;
        my @in_keys = map {
            ("peer_median_mult_$_", $_ eq 'fees' ? $fee : $_ eq 'revenue' ? $revenue : 'tvl')
        } @$names1;
        push @rows, ['tp_method1', fmt($tp1), 'USD', '测算', '-', $NOW, $NOW,
                     'inputs: ' . join(',', @in_keys) . ",supply_12m；有效腿: $method1_n（" . join(',', @$names1) . '）'];
    }
    push @rows, ['tp_method1', 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $tp1_why] if !defined $tp1;

    my ($caps1f, $names1f, $miss_legs1f) = $leg_build->(1);
    my ($tp1f, $tp1f_why, $method1f_n) = (undef, undef, scalar @$caps1f);
    if ($unanchored_s) {
        $tp1f_why = $unanchored_why;
    }
    elsif ($thin) {
        $tp1f_why = $thin_why;
    }
    elsif (!defined $S) {
        $tp1f_why = '源不可用（缺：supply_12m）';
    }
    elsif ($method1f_n < 1) {
        $tp1f_why = '源不可用（有效腿: 0；缺：' . join(',', @$miss_legs1f) . '）';
    }
    else {
        $tp1f = median(@$caps1f) / $S;
        my @in_keys = map {
            ("peer_median_mult_${_}_fdv", $_ eq 'fees' ? $fee : $_ eq 'revenue' ? $revenue : 'tvl')
        } @$names1f;
        push @rows, ['tp_method1_fdv', fmt($tp1f), 'USD', '测算', '-', $NOW, $NOW,
                     'inputs: ' . join(',', @in_keys) . ",supply_12m；有效腿: $method1f_n（" . join(',', @$names1f) . '）'];
    }
    push @rows, ['tp_method1_fdv', 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $tp1f_why] if !defined $tp1f;

    # method 2 (plan A): one-period discount of holder economic flow (not treasury) and terminal capitalized
    # at the peer median market-cap-over-holders_revenue multiple, so holder_share scales both terms
    my $medhr = $med{holders_revenue};
    my $nhr = $sample{holders_revenue} // 0;
    my @missing2 = ( map { defined $ass{$_} ? () : $_ } qw(supply_12m revenue_growth holder_share discount_rate) );
    push @missing2, $revenue unless defined $ar;
    my ($tp2, $tp2_why);
    my $no_path = !@missing2 ? holder_path_missing_reason($HS) : undef;
    if ($unanchored_s) {
        $tp2_why = $unanchored_why;
    }
    elsif ($thin) {
        $tp2_why = $thin_why;
    }
    elsif (@missing2) {
        $tp2_why = '源不可用（缺：' . join(',', @missing2) . '）';
    }
    elsif (defined $no_path) {
        $tp2_why = $no_path;
    }
    elsif (!defined $medhr) {
        $tp2_why = '源不可用（缺：peer_median_mult_holders_revenue）';
    }
    elsif ($nhr < 2) {
        $tp2_why = "源不可用（同业持币人收入有效样本不足，n=$nhr）";
    }
    else {
        my $rev12 = $ar * (1 + $G / 100);
        my $hrev12 = $rev12 * ($HS / 100);
        $tp2 = ($hrev12 + $hrev12 * $medhr) / (1 + $R / 100) / $S;
        push @rows, ['tp_method2', fmt($tp2), 'USD', '测算', '-', $NOW, $NOW,
                     "inputs: supply_12m,revenue_growth,holder_share,discount_rate,$revenue,peer_median_mult_holders_revenue"];
    }
    push @rows, ['tp_method2', 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $tp2_why] if !defined $tp2;

    # the target price: a ruling decides, otherwise the lower method, otherwise the only one with a result
    my ($target, $target_why, $marker, $selected);
    if ($ruling && defined $tp1 && defined $tp2) {
        my $follow = ($ruling->[5] // '') eq '1' ? $tp1 : $tp2;
        my $which  = ($ruling->[5] // '') eq '1' ? 1 : 2;
        if (defined $follow) { $selected = $which; $target = $follow; $marker = "$ruling->[0]（裁定）" }
        else { $target_why = "源不可用（缺：tp_method$which）" }
    }
    elsif (defined $tp1 && defined $tp2) {
        $selected = $tp1 <= $tp2 ? 1 : 2;
        $target = $selected == 1 ? $tp1 : $tp2;
        $marker = '取两法中较低者';
    }
    elsif (defined $tp1 || defined $tp2) {
        $selected = defined $tp1 ? 1 : 2;
        $target = defined $tp1 ? $tp1 : $tp2;
        $marker = '只有第 ' . (defined $tp1 ? 1 : 2) . ' 法有结果';
    }
    else {
        $target_why = $unanchored_s ? $unanchored_why
            : $thin ? "$thin_why：两法均无结果" : '源不可用（缺：tp_method1,tp_method2）';
    }
    if (defined $target) {
        push @rows, ['tp_target', fmt($target), 'USD', '测算', '-', $NOW, $NOW,
                     "inputs: tp_method1,tp_method2；跟: $marker"];
    }
    else {
        push @rows, ['tp_target', 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $target_why];
    }

    push @rows, ['valuation_window_days', $days, '天', '测算', '-', $NOW, $NOW, "inputs: valuation_window；$flow_basis"];
    push @rows, ['tp_selected_method', defined $selected ? $selected : 'n.d.', '-', '测算', '-', $NOW, $NOW,
                 defined $marker ? "inputs: tp_target；跟: $marker" : '源不可用（没有可采用的目标价）'];

    # the divergence of the two methods, rounded to four decimals
    my ($div, $div_why);
    if (defined $tp1 && defined $tp2) {
        my $lo = $tp1 < $tp2 ? $tp1 : $tp2;
        if ($lo != 0) { $div = round4(abs($tp1 - $tp2) / $lo * 100) }
        else { $div_why = '源不可用（较低的一法是 0）' }
    }
    else {
        my @m;
        push @m, 'tp_method1' unless defined $tp1;
        push @m, 'tp_method2' unless defined $tp2;
        $div_why = $thin ? $thin_why : '源不可用（缺：' . join(',', @m) . '）';
    }
    push @rows, defined $div
        ? ['tp_divergence', fmt($div), '%', '测算', '-', $NOW, $NOW, 'inputs: tp_method1,tp_method2']
        : ['tp_divergence', 'n.d.', '%', '测算', '-', $NOW, $NOW, $div_why];

    # the scenarios: the target price times the registered revenue and multiple ratios
    my (%tpscen, %tpscen_why);
    for my $name (qw(bear base bull)) {
        my $row = $scen{$name};
        if (!defined $target) { $tpscen_why{$name} = $target_why }
        elsif (!$row) { $tpscen_why{$name} = "源不可用（缺：$name 情景）" }
        else {
            my ($rr, $mr) = split /,/, ($row->[5] // '1,1');
            $tpscen{$name} = $target * num_of($rr) * num_of($mr);
        }
    }
    for my $name (qw(bear base bull)) {
        my $key = 'tp_' . $name;
        push @rows, defined $tpscen{$name}
            ? [$key, fmt($tpscen{$name}), 'USD', '测算', '-', $NOW, $NOW,
               defined $scen{$name} ? "inputs: tp_target,$scen{$name}[0]" : '']
            : [$key, 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $tpscen_why{$name}];
    }

    # the upside of the base scenario against the current price
    my $price = fnum($fm, 'price');
    my ($up, $up_why);
    if (defined $tpscen{base} && defined $price) {
        $up = round4(($tpscen{base} - $price) / $price * 100);
    }
    else {
        $up_why = defined $tpscen{base} ? '源不可用（缺：price）' : $tpscen_why{base};
    }
    push @rows, defined $up
        ? ['upside_base', fmt($up), '%', '测算', '-', $NOW, $NOW, 'inputs: tp_base,price']
        : ['upside_base', 'n.d.', '%', '测算', '-', $NOW, $NOW, $up_why];

    # Decision 1: with exactly one flow peer (n=1), formal TPs stay n.d. and rating stays 无法评级,
    # but a clearly-labelled single-peer reference conversion price gives the reader a yardstick.
    my ($sp_ref, $sp_why);
    if ($peer_flow_n != 1) {
        $sp_why = "同业费用/收入有效 n=$peer_flow_n（≠1）：单同业参照折算价仅在恰好 1 家有效同业时给出";
    }
    elsif ($unanchored_s) {
        $sp_why = $unanchored_why;
    }
    elsif (!defined $S || $S <= 0) {
        $sp_why = '源不可用（缺 supply_12m，单同业参照折算价分母缺失）';
    }
    elsif (!@$caps1) {
        $sp_why = '检索范围内未发现（第一法有效腿 0 条，单同业参照折算价分子缺失）';
    }
    else {
        my $m1_note = 'inputs: ' . join(',', map {
            ("peer_median_mult_$_", $_ eq 'fees' ? $fee : $_ eq 'revenue' ? $revenue : 'tvl')
        } @$names1) . ",supply_12m；有效腿: $method1_n（" . join(',', @$names1) . '）';
        $sp_ref = median(@$caps1) / $S;
        push @rows, ['single_peer_ref_price', fmt($sp_ref), 'USD', '测算', '-', $NOW, $NOW,
            "$m1_note；单同业参照折算价（n=$peer_flow_n，非估值目标价）：仅按唯一入样同业倍数折算市值÷S，不参与评级"];
    }
    push @rows, ['single_peer_ref_price', 'n.d.', 'USD', '测算', '-', $NOW, $NOW, $sp_why]
        unless defined $sp_ref;

    # short rating only — band legend is a fixed script line / report table row, not embedded here
    my $band = !defined $up
        ? ($thin ? "无法评级（同业费用/收入有效样本不足，n=$peer_flow_n）" : '无法评级（两法都没有结果）')
        : $up > 15 ? '买入' : $up >= 5 ? '增持' : $up >= -5 ? '中性' : '减持';
    my $content = !defined $up
        ? $band
        : "$band（目标空间 " . fmt($up) . "%）";
    if ($unanchored_s) {
        $band = '无法评级（流通量 circ_supply 缺失，supply_12m 无法核对）';
        $content = $band;
    }

    # what the calc is still missing, each with the command that registers it
    my @miss_ass = grep { !$ass{$_} } qw(supply_12m revenue_growth holder_share discount_rate);
    my @miss_scen = grep { !$scen{$_} } qw(bear base bull);
    my @miss_sp = map { $_->[0] } grep { !$has_sp{ $_->[0] } } values %scen;
    @miss_sp = sort @miss_sp;
    my $needs_ruling = defined $tp1 && defined $tp2 && defined $div && $div > 20
        && !$ruling;

    my %peer_excluded;
    for my $p (@peers) {
        my $r = peer_excluded_reason($fm, $p->[0]);
        $peer_excluded{ $p->[0] } = $r if $r ne '';
    }

    # Pure spread disclosure on the main pass: uses only the legs' actual median input sets (unexcluded,
    # non-stale, non-n.d.). Never alters samples, medians, target prices or stage pass/fail.
    if (!$comparison) {
        my @sp_parts;
        for my $leg (qw(fees revenue)) {
            my @v = @{ $medv{$leg} // [] };
            my @ids = @{ $medid{$leg} // [] };
            my $n = scalar @v;
            next unless $n >= 2;
            my ($minv, $maxv, $mini, $maxi) = ($v[0], $v[0], 0, 0);
            for my $i (1 .. $#v) {
                if ($v[$i] < $minv) { $minv = $v[$i]; $mini = $i }
                if ($v[$i] > $maxv) { $maxv = $v[$i]; $maxi = $i }
            }
            next unless $minv > 0;
            my $ratio = $maxv / $minv;
            next unless $ratio > 10;
            my $lbl = $leg eq 'fees' ? '费用' : '收入';
            my $n_txt = $n == 2
                ? 'n=2，中位数只是两家均值，n<3 离群检验不启用'
                : "n=$n，统计离群仅标注不移出样本";
            push @sp_parts, sprintf('%s腿 %.2f×（%s）～%.2f×（%s），跨度 %.2f×（%s）',
                $lbl, $minv, $ids[$mini], $maxv, $ids[$maxi], $ratio, $n_txt);
        }
        if (@sp_parts) {
            push @rows, ['valuation_peer_spread', 'warn', '-', '测算', '-', $NOW, $NOW,
                '入样同业倍数跨度 >10×（中位数代表性提示，不改样本与公式）：' . join('；', @sp_parts)];
        }
        else {
            push @rows, ['valuation_peer_spread', '-', '-', '测算', '-', $NOW, $NOW,
                '入样费用/收入倍数最大÷最小均未超过 10×（或入样不足 2 家）'];
        }

        # holder_share soft band check (Plan-A aware: method 2 scales linearly with holder_share, so
        # band membership is a high-impact judgment, still soft here: warn fact + report disclosure only).
        # Note text embeds tier, band and value so gate's note comparison catches tier-only edits too.
        my $tfm = fact_map();
        my $hs_t_row = $tfm->{holder_share_tier};
        my $hs_tier = ($hs_t_row && ($hs_t_row->[1] // '') =~ /\A[ABCD]\z/) ? $hs_t_row->[1] : '';
        if (!defined $HS) {
            push @rows, ['valuation_holder_share_tier', '-', '-', '测算', '-', $NOW, $NOW,
                'holder_share 假设未登记，无档位区间可核对'];
        }
        elsif ($hs_tier eq '') {
            push @rows, ['valuation_holder_share_tier', '-', '-', '测算', '-', $NOW, $NOW,
                '未登记 holder_share 档位（旧账本或未走 --tier 登记），跳过档位区间提示'];
        }
        else {
            my ($lo, $hi, $tlabel) = hs_tier_band($hs_tier);
            if ($HS >= $lo && $HS <= $hi) {
                push @rows, ['valuation_holder_share_tier', 'ok', '-', '测算', '-', $NOW, $NOW,
                    "holder_share 档位核对：$HS% 在所选 $hs_tier 档（$tlabel）允许区间 ${lo}%–${hi}% 内（软约束，分母为已入账收入基数流向持币人的比例）"];
            }
            else {
                push @rows, ['valuation_holder_share_tier', 'warn', '-', '测算', '-', $NOW, $NOW,
                    "holder_share 档位区间偏离提示：所选 $hs_tier 档（$tlabel）允许区间 ${lo}%–${hi}%，但当前 holder_share=" . fmt($HS) . "% 超出该区间（软约束不拒写、不改公式与目标价，仅提示档位或数值不一致；分母口径为已入账收入基数流向持币人的比例）"];
            }
        }
    }

    return {
        rows => \@rows, mult => \%mult, med => \%med, sample => \%sample, outliers => \%outliers,
        stale => \%stale, stale_flow => \@stale_flow, excluded => \%excluded, peer_excluded => \%peer_excluded,
        tp1 => $tp1, tp1f => $tp1f, tp2 => $tp2, target => $target, marker => $marker,
        div => $div, selected => $selected, days => $days, tpscen => \%tpscen, up => $up, band => $band, content => $content,
        single_peer_ref_price => $sp_ref, unanchored_s => $unanchored_s,
        miss_ass => \@miss_ass, miss_scen => \@miss_scen, miss_sp => \@miss_sp,
        needs_ruling => $needs_ruling,
        peer_flow_n => $peer_flow_n,
        method1_n => $method1_n, method1_legs => join(',', @$names1),
        ruling => $ruling, window => $window,
    };
}

# Short-window peer medians that are >5× (or <1/5×) the 365d medians make relative-method
# TPs pathological (an earlier live run: 30d fees median ~8× 365d → +242% 「买入」 vs structural 减持). Same
# formulas stay; suppress only compare TP rows — medians remain for audit.
my $COMPARE_MEDIAN_RATIO_MAX = 5;

sub median_deviation_detail { # <\%ref> <\%cmp> -> '费用中位 B× / A× ≈ r[；收入中位 ...]' or ''
    my ($ref, $cmp) = @_;
    my %lbl = (fees => '费用', revenue => '收入', holders_revenue => '持币人收入');
    my @bits;
    for my $leg (qw(fees revenue holders_revenue)) {
        my $a = $ref->{$leg}; my $b = $cmp->{$leg};
        next unless defined $a && defined $b && $a > 0 && $b > 0;
        my $ratio = $b > $a ? $b / $a : $a / $b;
        next unless $ratio > $COMPARE_MEDIAN_RATIO_MAX;
        push @bits, sprintf('%s中位 %s× / %s× ≈ %.1f', $lbl{$leg}, fmt($b), fmt($a), $ratio);
    }
    return join('；', @bits);
}

sub compare_median_unsuitable_reason { # <cmp_w> <\%ref> <\%cmp> -> reason or ''
    my ($cmp_w, $ref, $cmp) = @_;
    my $detail = median_deviation_detail($ref, $cmp);
    return '' if $detail eq '';
    return "不宜解读：短窗同业倍数相对 365d 偏离过大（$cmp_w：$detail；阈值 >${COMPARE_MEDIAN_RATIO_MAX}×）";
}

# Primary-window deviation policy (user decision): a short primary deviating >5x (or <1/5x) from the
# 365d peer medians is hard-suppressed to n.d. only when the 365d anchor itself has >=2 usable peers.
# With a thin 365d anchor (n<2, the only way a short window is normally booked) we do not kill the target
# price on a one-peer yardstick: keep numbers but book a mandatory BRIEF warning (`warn`).
sub primary_deviation_action { # <window> <n365> <detail> -> none|warn|nd
    my ($window, $n365, $detail) = @_;
    return 'none' if !defined $detail || $detail eq '' || $window eq '365d';
    return ($n365 // 0) >= 2 ? 'nd' : 'warn';
}

sub apply_primary_deviation_nd { # <compute hash> <why> -> clears TP/scenario/upside in place
    my ($c, $why) = @_;
    for my $r (@{ $c->{rows} }) {
        if ($r->[0] eq 'tp_selected_method') {
            $r->[1] = 'n.d.';
            $r->[7] = '源不可用（没有可采用的目标价）';
        }
        elsif ($r->[0] =~ /\A(?:tp_method1|tp_method1_fdv|tp_method2|tp_target|tp_divergence|tp_bear|tp_base|tp_bull|upside_base|single_peer_ref_price)\z/) {
            $r->[1] = 'n.d.';
            $r->[7] = $why;
        }
    }
    $c->{tp1} = undef; $c->{tp1f} = undef; $c->{tp2} = undef; $c->{target} = undef;
    $c->{marker} = undef; $c->{selected} = undef; $c->{div} = undef; $c->{up} = undef;
    $c->{single_peer_ref_price} = undef;
    $c->{tpscen} = { bear => undef, base => undef, bull => undef };
    if ($c->{unanchored_s}) {
        $c->{band} = "无法评级（流通量 circ_supply 缺失，supply_12m 无法核对）；另有主窗偏离：$why";
        $c->{content} = $c->{band};
    }
    else {
        $c->{band} = '无法评级（两法都没有结果）';
        $c->{content} = '无法评级（两法都没有结果）';
    }
    $c->{needs_ruling} = 0;
}

sub compute_with_comparison {
    # retain 30d/90d (and 365d when the primary is short) comps beside the main window;
    # they never drive tp_target / rating. When primary is already 365d, BRIEF/ch1 结构 reads
    # primary tp_*; skip compare_365d_* so the ledger does not duplicate the same numbers.
    # A compare window with peer_flow_n < 2 books tp_method* as n.d.（单同业情景）so BRIEF
    # never presents a one-peer structure row as solid 实绩.
    # When 30d/90d peer median fees/revenue vs 365d exceed COMPARE_MEDIAN_RATIO_MAX, book
    # compare tp_method* as n.d.（不宜解读）— same relative method, not a second formula.
    my ($window) = @_;
    my $c = compute($window);
    my %side_by_w = ($window => $c);
    for my $cmp_w (qw(30d 90d 365d)) {
        next if $cmp_w eq '365d' && $window eq '365d';
        my $side = $window eq $cmp_w ? $c : compute($cmp_w, 1);
        $side_by_w{$cmp_w} = $side;
        my $weak = ($side->{peer_flow_n} // 0) < 2;
        for my $r (@{ $side->{rows} }) {
            next unless $r->[0] =~ /\A(?:tp_method[12]|single_peer_ref_price|peer_median_mult_(?:fees|revenue|holders_revenue)|valuation_peer_flow_n)\z/;
            my @cell = @{$r}[1 .. 7];
            if ($weak && $r->[0] =~ /\Atp_method[12]\z/) {
                $cell[0] = 'n.d.';
                $cell[6] = '同业不足（n=' . ($side->{peer_flow_n} // 0) . '，单同业情景）';
            }
            # compare medians are computed in $cmp_w, so their inputs: must cite $cmp_w window keys,
            # never the 365d-multiple keys pXX_mult_fees copied verbatim from main-window wording.
            if ($r->[0] =~ /\Apeer_median_mult_(fees|revenue|holders_revenue)\z/) {
                my $kind = $1;
                my $suf = $cmp_w eq '365d' ? '1y' : $cmp_w;
                if ($cell[6] =~ /同业 \d+ 个（([^）]+)）/) {
                    my @ids = sort split /,/, $1;
                    my @in;
                    for my $id (@ids) {
                        push @in, "${id}_market_cap", "${id}_${kind}_${suf}";
                    }
                    $cell[6] =~ s/\Ainputs: [^；]+/'inputs: ' . join(',', @in) . "（${cmp_w} 年化倍数分子分母）"/e;
                }
            }
            push @{ $c->{rows} }, ["compare_${cmp_w}_$r->[0]", @cell];
        }
    }
    # Structural reference medians: primary when it is 365d, else the compare_365d side.
    my $ref_side = $window eq '365d' ? $c : ($side_by_w{'365d'} // undef);
    my %ref_med;
    if ($ref_side) {
        $ref_med{fees} = $ref_side->{med}{fees};
        $ref_med{revenue} = $ref_side->{med}{revenue};
        $ref_med{holders_revenue} = $ref_side->{med}{holders_revenue};
    }
    if (defined $ref_med{fees} || defined $ref_med{revenue}) {
        for my $cmp_w (qw(30d 90d)) {
            next if $cmp_w eq $window; # never suppress the primary window's own TPs via compare_*
            my $side = $side_by_w{$cmp_w} or next;
            next if ($side->{peer_flow_n} // 0) < 2; # already n.d. 单同业情景
            my %cmp_med = (
                fees => $side->{med}{fees},
                revenue => $side->{med}{revenue},
                holders_revenue => $side->{med}{holders_revenue},
            );
            my $why = compare_median_unsuitable_reason($cmp_w, \%ref_med, \%cmp_med);
            next if $why eq '';
            for my $r (@{ $c->{rows} }) {
                next unless $r->[0] =~ /\Acompare_${cmp_w}_tp_method[12]\z/;
                # keep 单同业情景; overwrite numeric or 源不可用 — pathology is the compare message
                next if ($r->[7] // '') =~ /单同业情景/;
                $r->[1] = 'n.d.';
                $r->[7] = $why;
            }
        }
    }
    # primary window deviation vs the 365d medians: never silently exempt a short main window.
    my $n365_ref = $ref_side ? ($ref_side->{peer_flow_n} // 0) : 0;
    my $main_detail = '';
    if ($window ne '365d' && (defined $ref_med{fees} || defined $ref_med{revenue})
        && ($c->{peer_flow_n} // 0) >= 2) {
        $main_detail = median_deviation_detail(\%ref_med, {
            fees => $c->{med}{fees}, revenue => $c->{med}{revenue}, holders_revenue => $c->{med}{holders_revenue},
        });
    }
    my $pact = primary_deviation_action($window, $n365_ref, $main_detail);
    my $pact_nd_why = '';
    if ($pact eq 'nd') {
        my $why = "源不可用（主窗 $window 同业倍数偏离结构窗过大：$main_detail；阈值 >${COMPARE_MEDIAN_RATIO_MAX}×）";
        $pact_nd_why = $why;
        apply_primary_deviation_nd($c, $why);
        push @{ $c->{rows} }, ['valuation_primary_deviation', 'n.d.', '-', '测算', '-', $NOW, $NOW, $why];
    }
    elsif ($pact eq 'warn') {
        push @{ $c->{rows} }, ['valuation_primary_deviation', 'warn', '-', '测算', '-', $NOW, $NOW,
            "短窗 $window 同业倍数相对 365d 偏离过大：$main_detail（阈值 >${COMPARE_MEDIAN_RATIO_MAX}×）；"
            . "365d 结构锚有效同业 n=$n365_ref<2，不作硬 n.d.，目标价与评级不宜作强结论"];
    }
    else {
        push @{ $c->{rows} }, ['valuation_primary_deviation', '-', '-', '测算', '-', $NOW, $NOW, '无短窗主窗偏离异常'];
    }
    # Before/after peer exclude disclosure: all 5 keys are always booked so an exclude -> include -> recalc
    # cycle overwrites old counterfactual values with '-' instead of leaving stale numbers behind.
    my @no_ex_map = (
        ['peer_median_mult_fees', 'no_exclude_peer_median_mult_fees', '倍'],
        ['peer_median_mult_revenue', 'no_exclude_peer_median_mult_revenue', '倍'],
        ['peer_median_mult_holders_revenue', 'no_exclude_peer_median_mult_holders_revenue', '倍'],
        ['tp_method1', 'no_exclude_tp_method1', 'USD'],
        ['tp_method2', 'no_exclude_tp_method2', 'USD'],
    );
    if (!%{$c->{peer_excluded} || {}}) {
        for my $m (@no_ex_map) {
            push @{ $c->{rows} }, [$m->[1], '-', '-', '测算', '-', $NOW, $NOW,
                '当前没有 peer exclude 口径排除的同业，无需排除前后对照'];
        }
    }
    else {
        # comparison=1 ignores ruling prose (tp_method1/2 do not read rulings anyway); ignore_excl=1 puts
        # every excluded peer back into the sample for the counterfactual pass only.
        my $u = compute($window, 1, 1);
        apply_primary_deviation_nd($u, $pact_nd_why) if $pact_nd_why ne '';
        my %urow;
        for my $r (@{ $u->{rows} }) { $urow{ $r->[0] } = $r }
        my $suffix = '；未排除口径对照（假设 peer exclude 未生效，仅披露不作正式目标价）';
        for my $m (@no_ex_map) {
            my $r = $urow{ $m->[0] };
            if ($r) {
                push @{ $c->{rows} }, [$m->[1], $r->[1], $r->[2], '测算', '-', $NOW, $NOW, ($r->[7] // '') . $suffix];
            }
            else {
                push @{ $c->{rows} }, [$m->[1], 'n.d.', $m->[2], '测算', '-', $NOW, $NOW,
                    '源不可用（未排除对照测算未产出该行）'];
            }
        }
    }
    return $c;
}

sub ruling_prose_mismatch { # <ruling row> <compute hash> -> GATE text or undef
    # Active ruling prose that cites 「N 倍」or「只有一家」must agree with the current medians / sample.
    my ($rul, $c) = @_;
    return undef unless $rul;
    my $reason = $rul->[3] // '';
    my @meds;
    for my $k (@MKEYS) {
        push @meds, $c->{med}{$k} if defined $c->{med}{$k};
    }
    my @cited;
    while ($reason =~ /([0-9]+(?:\.[0-9]+)?)\s*倍/g) { push @cited, $1 + 0 }
    for my $cited (@cited) {
        my $ok = 0;
        for my $m (@meds) {
            next unless defined $m;
            if ($m == 0) { $ok = 1 if abs($cited) < 1e-9; next }
            my $ratio = $cited > $m ? $cited / $m : $m / $cited;
            if ($ratio <= 1.25 || abs($cited - $m) <= 1) { $ok = 1; last }
        }
        # also accept a cited figure that matches the subject's own multiples (fees/revenue legs)
        unless ($ok) {
            for my $m (values %{ $c->{mult} // {} }) {
                next unless defined $m && $m != 0;
                my $ratio = $cited > $m ? $cited / $m : $m / $cited;
                if ($ratio <= 1.25 || abs($cited - $m) <= 1) { $ok = 1; last }
            }
        }
        unless ($ok) {
            my $shown = join('、', map { fmt($_) . '×' } @meds);
            $shown = '（无）' if $shown eq '';
            return "裁定理由引用的倍数 ${cited}× 与当前同业中位 $shown 不符：重写 ruling 后再 valuation $run_id";
        }
    }
    if ($reason =~ /只有.{0,30}一家|有效样本只有|同业\s*1\s*个|单一同业|一家（/) {
        my $n = $c->{peer_flow_n} // 0;
        my $sf = $c->{sample}{fees} // 0;
        my $sr = $c->{sample}{revenue} // 0;
        if ($n >= 2 || $sf >= 2 || $sr >= 2) {
            return "裁定理由称仅单一同业样本，但当前费用/收入同业有效 n≥2（peer_flow_n=$n）：重写 ruling 后再 valuation $run_id";
        }
    }
    return undef;
}

sub append_window_note { # <compute hash> <window> <n365> -> forced reason string ('' when default 365d)
    my ($c, $window, $n365) = @_;
    my $forced = ($window ne '365d')
        ? "被迫短窗：$window（365d 同业费用/收入有效样本不足 n=$n365）"
        : '';
    if ($forced ne '') {
        push @{ $c->{rows} }, ['valuation_window_note', '被迫短窗', '-', '测算', '-', $NOW, $NOW, $forced];
    }
    else {
        push @{ $c->{rows} }, ['valuation_window_note', '-', '-', '测算', '-', $NOW, $NOW, '默认 365d'];
    }
    $c->{forced_reason} = $forced;
    return $forced;
}

# ---------------------------------------------------------------- calc: write one pass

if ($action eq 'calc') {
    gate_fail('论点阶段还没完成：估值接在论点之后（next 会给出命令）') unless thesis_done_p();
    gate_fail('估值阶段已完成，账本不再改写；要改估值，另起一个新运行') if valuation_done_p();
    gate_fail(gate_peer()) unless peers_rows($run);

    # Default-window discipline: prefer 365d. A short window is allowed only when 365d peer
    # effective n < 2; BRIEF then marks 被迫短窗. Explicit --window 30d|90d while 365d is
    # viable is refused so drivers cannot silently treat 30d as the default.
    my $probe365 = compute('365d', 1);
    my $n365 = $probe365->{peer_flow_n} // 0;
    my $window;
    if (@ARGV) {
        usage_die() unless @ARGV == 2 && $ARGV[0] eq '--window' && exists $WINDOW{$ARGV[1]};
        $window = $ARGV[1];
    }
    else {
        # bare calc: upgrade to 365d whenever its peer sample is enough; else keep the booked short window
        $window = ($n365 >= 2) ? '365d' : booked_window();
    }
    if ($window ne '365d' && $n365 >= 2) {
        gate_fail("默认窗应是 365d（365d 同业费用/收入有效样本 n=$n365≥2）；不得改用 $window。"
                . "去掉 --window 重跑 valuation $run_id");
    }

    my $c = compute_with_comparison($window);
    my $forced = append_window_note($c, $window, $n365);
    facts_upsert($run, @{ $c->{rows} });
    state_set($run, 'valuation_window', $window);
    state_set($run, 'valuation_window_forced', $forced ne '' ? $forced : '-');
    my @cur_ratings = active_of('rating'); # every rating row nothing superseded, whatever marker it was written with
    # the row keeps the thirteen-column shape of pipeline.md §1: the 论点 cell is '-' and the 内容 cell
    # carries the band text (a later stage reads it there). A current row's 状态 cell is '-' like every
    # other current judgment row; only a superseded one names its successor.
    my ($vid) = judgments_append($run, ['rating', '-', $c->{content}, 'upside_base',
                                        defined $c->{up} ? fmt($c->{up}) : '-', '12 个月后', '-',
                                        'references/valuation.md', '-', 'tp_base;price', '-', $NOW]);
    for my $r (@cur_ratings) { # a recalculation supersedes the rating row before it
        judgments_set_state($run, $r->[0], "已被 $vid 取代");
    }
    state_set($run, 'valuation_calc', 'ok');
    reseal($run);

    for my $r (@{ $c->{rows} }) { print "$r->[0]\t$r->[1]\t$r->[2]\n" }
    print "rating\t$c->{band}\t-\n";
    for my $k (@{ $c->{miss_ass} }) {
        if ($k eq 'holder_share') {
            print "缺假设: $k：assumption $run_id add --key holder_share --value <数> --basis \"<依据>\" --tier <A|B|C|D>\n";
        }
        else {
            print "缺假设: $k：assumption $run_id add --key $k --value <数> --basis \"<依据>\"\n";
        }
    }
    for my $n (@{ $c->{miss_scen} }) {
        print "缺情景: $n：scenario $run_id add --name $n --text \"<经营假设>\" --revenue <比例> --multiple <比例> --facts <事实 key,…>\n";
    }
    for my $b (@{ $c->{miss_sp} }) {
        print "情景缺路标: $b：signpost $run_id add --scenario $b --observe \"<观测量>\" --threshold \"<阈值>\" --at \"<时点>\"\n";
    }
    if ($c->{needs_ruling}) {
        print "分歧超过两成、缺裁定：ruling $run_id add --follow <1|2> --reason \"<另一法为什么折价>\"\n";
    }
    exit 0;
}

# ---------------------------------------------------------------- gate

if ($action eq 'gate') {
    usage_die() if @ARGV;
    gate_fail('论点阶段还没完成：估值接在论点之后（next 会给出命令）') unless thesis_done_p();

    my @problems;
    my $calced = (state_get($run, 'valuation_calc') // '') eq 'ok';
    push @problems, '估值的脚本部分还没算过：先执行 valuation ' . $run_id unless $calced;

    my $c;
    if ($calced) {
        my $booked = booked_window();
        my $n365_gate = ($booked eq '365d')
            ? undef
            : (compute('365d', 1)->{peer_flow_n} // 0);
        $c = compute_with_comparison($booked);
        $n365_gate = $c->{peer_flow_n} // 0 if $booked eq '365d';
        if ($booked ne '365d' && $n365_gate >= 2) {
            push @problems, "默认窗应是 365d（365d 同业费用/收入有效样本 n=$n365_gate≥2）；"
                . "当前短窗 $booked 不再允许：去掉 --window 重跑 valuation $run_id";
        }
        append_window_note($c, $booked, $n365_gate // ($c->{peer_flow_n} // 0));
        my $fm = fact_map();
        for my $pair (['1', 'tp_method1'], ['2', 'tp_method2']) {
            push @problems, "第 $pair->[0] 法没有结果行（既没有值、也没有 n.d.）：先执行 valuation $run_id"
                unless $fm->{ $pair->[1] };
        }
        # the registration of this stage changed since the last pass: the rows the ledger holds and
        # what the ledger's current inputs recompute to must agree, down to the note of who the target
        # price follows and the rating row's text
        my @mismatch;
        my %stored;
        for my $k (qw(tp_method1 tp_method1_fdv tp_method2 tp_target tp_bear tp_base tp_bull upside_base tp_selected_method valuation_window_days single_peer_ref_price)) {
            my $r = $fm->{$k};
            $stored{$k} = ($r && $r->[1] ne 'n.d.') ? num_of($r->[1]) : undef;
        }
        my %recomp = (
            tp_method1 => $c->{tp1}, tp_method1_fdv => $c->{tp1f}, tp_method2 => $c->{tp2},
            tp_target => $c->{target}, tp_bear => $c->{tpscen}{bear}, tp_base => $c->{tpscen}{base},
            tp_bull => $c->{tpscen}{bull}, upside_base => $c->{up},
            tp_selected_method => $c->{selected}, valuation_window_days => $c->{days},
            single_peer_ref_price => $c->{single_peer_ref_price},
        );
        for my $k (sort keys %recomp) {
            my ($a, $b) = ($stored{$k}, $recomp{$k});
            my $same = (!defined $a && !defined $b)
                || (defined $a && defined $b && abs($a - $b) <= 1e-9 * (abs($a) > abs($b) ? abs($a) : abs($b)) + 1e-12);
            push @mismatch, $k unless $same;
        }
        for my $row (@{ $c->{rows} }) {
            my $key = $row->[0];
            next unless $key =~ /\A(?:mult_|p[0-9]+_mult_|peer_median_mult_|compare_(?:30|90|365)d_|tp_selected_method\z|valuation_window_days\z|valuation_peer_flow_n\z|valuation_window_note\z|valuation_peer_spread\z|valuation_holder_share_tier\z|no_exclude_(?:peer_median_mult_|tp_method)|single_peer_ref_price\z)/;
            my $stored = $fm->{$key};
            push @mismatch, $key unless $stored && $stored->[1] eq $row->[1] && ($stored->[7] // '') eq $row->[7];
        }
        my $r = $fm->{tp_target};
        # the marker is the note's tail: the byte-mode regex cannot stop at the next full-width
        # ；because （ shares its leading bytes
        my $stored_marker = $r && $r->[7] =~ /；跟: (.*)\z/ ? $1 : '';
        if ($stored_marker ne ($c->{marker} // '')) {
            push @mismatch, 'tp_target' unless grep { $_ eq 'tp_target' } @mismatch;
        }
        if (@mismatch) {
            my %seen_mismatch;
            push @problems, '账本里的登记改了、估值没有重算（对不上的键：' . join(',', grep { !$seen_mismatch{$_}++ } @mismatch)
                . "）：先执行 valuation $run_id";
        }
        my ($cur_rating) = active_of('rating');
        my $stored_content = $cur_rating ? ($cur_rating->[3] // '') : '';
        if ($stored_content ne $c->{content}) {
            push @problems, "评级与评级带不一致（账本里是 " . ($stored_content eq '' ? '没有评级行' : '另一档')
                . "，按账本现值重算是 $c->{band}）：先执行 valuation $run_id";
        }
        if ($c->{needs_ruling}) {
            push @problems, "两法目标价相差 " . fmt($c->{div}) . "%，超过两成，需要一条裁定：ruling $run_id"
                . ' add --follow <1|2> --reason "<另一法为什么折价>"';
        }
        for my $n (@{ $c->{miss_scen} }) {
            push @problems, "三档情景缺：$n：scenario $run_id add --name $n --text \"<经营假设>\""
                . ' --revenue <比例> --multiple <比例> --facts <事实 key,…>';
        }
        for my $b (@{ $c->{miss_sp} }) { # one line a scenario, the command names that scenario's id
            push @problems, "这些情景还没有路标：$b：signpost $run_id add --scenario $b"
                . ' --observe "<观测量>" --threshold "<阈值>" --at "<时点>"';
        }
        if (my $rm = ruling_prose_mismatch($c->{ruling}, $c)) {
            push @problems, $rm;
        }
        for my $p (peers_rows($run)) {
            if (peer_is_subject($p->[1] // '', $p->[2] // '')) {
                push @problems, '同业不能登记成主体自己';
                last;
            }
        }
        # Extreme peer multiples vs subject (active window): ratio either way >100, or absolute fee mult >1000
        {
            my %peer_mult;
            for my $r (@{ $c->{rows} }) {
                next unless ($r->[0] // '') =~ /\A(p[0-9]+)_mult_(fees|revenue)\z/;
                next if ($r->[1] // '') eq 'n.d.';
                my $n = num_of($r->[1]);
                $peer_mult{"$1\t$2"} = $n if defined $n;
            }
            my @extreme;
            for my $kind (qw(fees revenue)) {
                my $s = $c->{mult}{$kind};
                my $label = $kind eq 'fees' ? '费用' : '收入';
                for my $p (peers_rows($run)) {
                    my $id = $p->[0];
                    next if (($c->{peer_excluded}{$id} // '') ne ''); # explicitly excluded peers never gate
                    my $pv = $peer_mult{"$id\t$kind"};
                    next unless defined $pv;
                    if ($kind eq 'fees' && $pv > $PEER_FEE_MULT_ABS_MAX) {
                        push @extreme, "$id ${label}倍数=" . fmt($pv)
                            . "（绝对上限 $PEER_FEE_MULT_ABS_MAX）";
                        next;
                    }
                    next unless defined $s && $s > 0;
                    my $ratio = $pv > $s ? $pv / $s : $s / $pv;
                    if ($ratio > $PEER_MULT_RATIO_MAX) {
                        push @extreme, "$id ${label}倍数=" . fmt($pv)
                            . "、主体=" . fmt($s) . "、比值=" . fmt($ratio)
                            . "（允许 ≤$PEER_MULT_RATIO_MAX）";
                    }
                }
            }
            if (@extreme) {
                my %seen_ex;
                push @problems, '同业倍数相对主体偏离过大（'
                    . join('；', grep { !$seen_ex{$_}++ } @extreme)
                    . "）：换掉不可比同业后重算 valuation $run_id";
            }
        }
        my ($cur_supply) = map { num_of($_->[5]) } grep { ($_->[4] // '') eq 'supply_12m' } active_of('assumption');
        if (defined $cur_supply) {
            my ($ok, $msg) = check_supply_vs_circ($cur_supply, $SUPPLY_GATE_LO, $SUPPLY_GATE_HI, 'gate');
            push @problems, $msg unless $ok;
            my $circ = fnum(fact_map(), 'circ_supply');
            if (substantive_claims_p('unlocks') && defined $circ && $circ > 0) {
                my $ratio = $cur_supply / $circ;
                my $dev = abs($ratio - 1);
                if ($dev < $SUPPLY_UNLOCK_FLAT_MAX) {
                    push @problems,
                        sprintf('有解锁主张却 supply_12m 相对 circ_supply 几乎不变（supply_12m=%s，circ_supply=%s，比值 %s，允许偏离 ≥%s%%）：按解锁表重推 12 个月后流通量（circ + 净增发 − 销毁 + 计划解锁）',
                            fmt($cur_supply), fmt($circ), fmt($ratio),
                            fmt($SUPPLY_UNLOCK_FLAT_MAX * 100));
                }
            }
        }
    }

    if (@problems) {
        print STDERR "GATE: $_\n" for @problems;
        exit 3;
    }

    state_set($run, 'valuation', 'done');
    reseal($run);
    print "估值完成\n";
    my @down;
    for my $r (facts_rows($run)) {
        push @down, $r->[0] if $r->[0] =~ /\A((p[0-9][0-9])?mult_|peer_median_mult_|tp_|upside_base)/
            && $r->[7] =~ /源不可用/;
    }
    printf "源不可用: %s\n", join(', ', @down) if @down;
    for my $r (active_of('assumption')) {
        print "[待证据]: $r->[0]（$r->[4]）\n" if ($r->[11] // '') eq '待证据';
    }
    print "评级: $c->{content}\n";
    print "$BAND_LINE\n";
    # soft notes: do not fail the gate
    my @notes;
    if (($c->{method1_n} // 0) == 1 && defined $c->{tp1}) {
        push @notes, "第一法有效腿仅 1 条（$c->{method1_legs}）";
    }
    {
        my $s = $c->{mult}{fees};
        my $med = $c->{med}{fees};
        if (defined $s && $s > 0 && defined $med && ($med / $s) > $PEER_MEDIAN_SOFT_RATIO) {
            push @notes, "同业中位费用倍数 " . fmt($med) . " 相对主体 " . fmt($s)
                . " 超过 ${PEER_MEDIAN_SOFT_RATIO} 倍（未触硬闸，请复核同业集是否可比）";
        }
    }
    if ($c->{forced_reason} && $c->{forced_reason} ne '') {
        push @notes, $c->{forced_reason};
    }
    if (keys %{ $c->{peer_excluded} }) {
        push @notes, '同业口径排除未入倍数样本：'
            . join('；', map { "$_（$c->{peer_excluded}{$_}）" } sort keys %{ $c->{peer_excluded} });
    }
    my @stale_ids;
    for my $k (qw(fees revenue)) {
        my $s = $c->{stale}{$k} // '';
        push @stale_ids, split /,/, $s if $s ne '';
    }
    if (@stale_ids) {
        my %seen_st;
        my @uniq = grep { !$seen_st{$_}++ } @stale_ids;
        push @notes, '同业费用/收入序列陈旧已剔出中位：' . join(',', @uniq)
            . "（as_of 比主体同窗早超过 ${PEER_STALE_GRACE_DAYS} 天）";
    }
    print "NOTE: $_\n" for @notes;
    exit 0;
}

usage_die();
