#!/usr/bin/env bash
# tests/acceptance/r4_valuation.sh — the acceptance probe of roadmap stage R4 (估值阶段).
#   bash tests/acceptance/r4_valuation.sh              run from any directory
#   bash tests/acceptance/r4_valuation.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1, R2 and R3 probes read-only: sourcing tests/acceptance/r3_thesis.sh with CR_R3_LIB=1 gives their
# assertion helpers, entry runners, ledger readers, fixtures, fetch stubs, oracles and the research stand-in. On top
# of those this file carries:
#   - gen4.pl: the peers' responses (CoinGecko /coins/markets, DefiLlama TVL, fees and revenue) for four peers. Three
#     have a full history; one of them is priced at ten times the others on fees and revenue but normally on TVL. The
#     fourth has twenty days of fees and no revenue endpoint.
#   - stub4.sh: answers /coins/markets for the peers (an id without a fixture is left out of the answer) and hands every
#     other URL to the R2 stub.
#   - oracle4.pl: computes every row the valuation stage books from the fixture files, the expectations of the R1 and
#     R2 oracles and the assumptions the probe registers. It also solves the assumptions that put the two methods on
#     chosen target prices (100 with 125, 110 and 120; a target price k% above the price for the rating bands). It
#     shares nothing with scripts/.
# Scenarios (the scope, market, fundamentals and thesis stages run first every time):
#   V1 main path          before 论点完成 every valuation command exits 3; after it verify exits 3 and leaves the
#                         ledger alone; next gives valuation; without a peer it exits 3 and names the peer command;
#                         wrong, duplicate and unreachable peers are refused with nothing written; three peers booked
#                         with their data and both bases of their multiples; assumptions, scenarios and their
#                         signposts land as registered; the gate refuses a scenario without a signpost and a 25%
#                         divergence without a ruling; after the ruling and a recalculation the gate passes, the
#                         target price follows method 1; after 估值完成 no valuation command writes any more
#   V2, V3 small gaps     methods at 100 with 110 and with 120: no ruling needed, the target price is the lower one
#   V4a..e rating bands   only method 1 has a result; the base scenario sits 20%, 15%, 5%, -5%, -6% above the price
#   V5 no fees            the asset has neither fees nor revenue: both methods are n.d., the gate passes, the rating
#                         says it cannot be rated
#   V6 short peer         a peer with twenty days of fees and no revenue: its rows are n.d. with their reasons
#   V7 tamper             one byte changed in peers.tsv: valuation, next and peer exit 12
#   V8 rest               SKILL.md, references/valuation.md, unit cases, version
shopt -s nullglob
export LC_ALL=C
# CR_R3_LIB=1 makes the R3 probe (and through it the R2 and R1 probes) define its functions and stop before its scenarios
# shellcheck source=r3_thesis.sh
CR_R3_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r3_thesis.sh"
unset CR_R3_LIB

# ---------------------------------------------------------------- this stage's own readers

PEER_BASIS='同赛道：永续合约 DEX'
V_ROW_RE='^((p[0-9][0-9])?mult_(fees|revenue|tvl)(_fdv)?|peer_median_mult_(fees|revenue|tvl)(_fdv)?|tp_[a-z0-9_]+|upside_base|p[0-9][0-9]_(market_cap|fdv|tvl|fees_30d|fees_1y|revenue_30d|revenue_1y))$'
V_EXP=""; V_F=""; V1_RUN=""; PL_SUPPLY=""; PL_G=""; PL_HS=""; PL_R=""

xv() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$V_EXP" 2>/dev/null; }      # <key>: one expectation of oracle4
seal_of() { cat "$1/seal" 2>/dev/null; }                                             # <run dir>
current_rating() { jrows "$1" rating | awk -F'\t' '$12 == "-"'; }    # <run dir>: the rating row nothing superseded
plain() { perl -pe 's/\.0+$//' <<< "$1"; }                                           # 20.0000 -> 20

check_peers() { # <tag> <run dir> <expected rows, one a line, tab separated>
    local tag="$1" f="$2/peers.tsv" want="$3" bad
    if [[ ! -s "$f" ]]; then notok "$tag peers.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag peers.tsv 有行"
    bad="$(awk -F'\t' 'NF != 4 { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag peers.tsv 每行四列" "" "$bad"
    bad="$(awk -F'\t' '{ n++; if ($1 != sprintf("p%02d", n)) print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag peers.tsv 的编号是 p 加两位数字、按登记顺序递增" "" "$bad"
    if [[ "$want" == "$(cat "$f")" ]]; then ok "$tag peers.tsv 逐行照登记的样子入账"
    else notok "$tag peers.tsv 逐行照登记的样子入账" "want: $(printf '%s' "$want" | tr '\t' '|' | tr '\n' ';')" "got:  $(tr '\t' '|' < "$f" | tr '\n' ';')"; fi
}

check_judgments4() { # <tag> <run dir>: thirteen columns; the id follows the type; unique ids; every signpost under a registered thesis or scenario; every citation of an assumption or a scenario present
    local tag="$1" dir="$2" f="$2/judgments.tsv" bad
    if [[ ! -s "$f" ]]; then notok "$tag judgments.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag judgments.tsv 有行"
    check_eq "$tag judgments.tsv 每行十三列" "" "$(awk -F'\t' 'NF != 13 { print $1 }' "$f" | paste -sd, -)"
    bad="$(perl -e 'my %p = (thesis => "t", signpost => "s", catalyst => "e", assumption => "a", scenario => "b", ruling => "r", rating => "v");
        while (<>) { chomp; my @c = split /\t/, $_, -1; my $q = $p{ $c[1] // "" }; print(($c[0] // ""), "\n") if !defined $q || ($c[0] // "") !~ /\A\Q$q\E[0-9]{2}\z/ }' "$f" | paste -sd, -)"
    check_eq "$tag judgments.tsv 的编号跟着类型走" "" "$bad"
    check_eq "$tag judgments.tsv 的编号不重复" "" "$(awk -F'\t' '{ n[$1]++ } END { for (k in n) if (n[k] > 1) print k }' "$f" | sort | paste -sd, -)"
    bad="$(awk -F'\t' 'NR == FNR { if ($2 == "thesis" || $2 == "scenario") o[$1] = 1; next } $2 == "signpost" && !o[$3] { print $1 }' "$f" "$f" | paste -sd, -)"
    check_eq "$tag 每个路标挂在一条已登记的论点或情景上" "" "$bad"
    bad="$( { cut -f1 "$dir/facts.tsv" 2>/dev/null; cut -f1 "$dir/claims.tsv" 2>/dev/null; } | awk -F'\t' 'NR == FNR { k[$1] = 1; next }
        $2 == "assumption" && $9 != "[待证据]" && $9 != "-" && !k[$9] { print $1 }
        $2 == "scenario" { n = split($11, a, ";"); for (i = 1; i <= n; i++) if (!k[a[i]]) print $1 ":" a[i] }' - "$f" | paste -sd, -)"
    check_eq "$tag 假设的证据与情景的引用都在账本里" "" "$bad"
}

check_val() { # <tag> <run dir> <expectations of oracle4>: every expected row with its value (n.d. with a reason), its unit and its shape
    local tag="$1" f="$2/facts.tsv" exp="$3" k want got note bad
    bad="$(awk -F'\t' -v re="$V_ROW_RE" -v ts="^$TS_RE\$" '$1 ~ re && (NF != 8 || $4 == "" || $5 == "" || $6 !~ ts || $7 !~ ts) { print $1 }' "$f" 2>/dev/null | paste -sd, -)"
    check_eq "$tag 估值阶段的每行八列，带来源、端点与时间戳" "" "$bad"
    bad="$(awk -F'\t' '$1 ~ /^((p[0-9][0-9])?mult_|peer_median_mult_|tp_|upside_base)/ && ($4 != "测算" || $5 != "-") { print $1 }' "$f" 2>/dev/null | paste -sd, -)"
    check_eq "$tag 倍数、中位数、目标价与目标空间都是测算行" "" "$bad"
    bad="$(awk -F'\t' '$1 ~ /^((p[0-9][0-9])?mult_|peer_median_mult_|tp_|upside_base)/ && $2 != "n.d." && $8 !~ /^inputs:/ { print $1 }
        $1 ~ /^((p[0-9][0-9])?mult_|peer_median_mult_|tp_|upside_base)/ && $2 == "n.d." && $8 !~ /(源不可用|检索范围内未发现|历史不足)/ { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 测算行的备注：有值写 inputs，n.d. 写三种理由之一" "" "$bad"
    bad="$(awk -F'\t' '$1 ~ /^((p[0-9][0-9])?mult_|peer_median_mult_)/ && $3 != "倍" { print $1 }
        $1 ~ /^tp_(method1|method1_fdv|method2|target|bear|base|bull)$/ && $3 != "USD" { print $1 }
        ($1 == "tp_divergence" || $1 == "upside_base") && $3 != "%" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 倍数的单位是倍、目标价是 USD、两个比例是 %" "" "$bad"
    bad="$(awk -F'\t' '$1 ~ /^p[0-9][0-9]_(market_cap|fdv|tvl|fees_30d|fees_1y|revenue_30d|revenue_1y|holders_revenue_30d|holders_revenue_1y)$/ && $2 != "n.d." && ($4 !~ /^(CoinGecko|DefiLlama)$/ || $5 == "-" || $5 == "") { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 同业的原始行带数据提供方与端点" "" "$bad"
    while IFS=$'\t' read -r k want; do
        case "$k" in plan|outliers_*|sample_*|rating|needs_ruling) continue ;; esac
        got="$(ff "$2" "$k" 2)"; note="$(ff "$2" "$k" 8)"
        if [[ -z "$got" ]]; then notok "$tag facts 有 $k 这一行" "want: $want" "got:  no row"; continue; fi
        if [[ "$want" == "n.d." ]]; then
            check_eq "$tag facts[$k] 是 n.d." "n.d." "$got"
            check_re "$tag facts[$k] 的 note 写着理由" '源不可用|检索范围内未发现|历史不足' "$note"
        else
            check_num "$tag facts[$k] = $want" "$want" "$got"
        fi
        case "$k" in
            peer_median_mult_*)
                check_has "$tag facts[$k] 的 note 写明同业个数" "同业 $(xv "sample_${k#peer_median_}") 个" "$note"
                check_has "$tag facts[$k] 的 note 写明离群的同业" "离群: $(xv "outliers_${k#peer_median_}")" "$note" ;;
            *mult_fees|*mult_revenue)
                if [[ "$want" != "n.d." ]]; then check_has "$tag facts[$k] 的 note 写明年化口径" "365 / 30" "$note"; fi ;;
        esac
    done < "$exp"
}

rating_check() { # <tag> <run dir>: one current rating row, its band as the oracle expects, its text carrying the space and the band line
    local tag="$1" f="$2" row text
    check_eq "$tag 只有一行没被取代的评级行" 1 "$(current_rating "$f" | grep -c .)"
    row="$(current_rating "$f" | head -n 1)"
    text="$(printf '%s\n' "$row" | cut -f4)"
    case "$text" in
        "$(xv rating)"*) ok "$tag 评级的档位与 oracle 一致" ;;
        *) notok "$tag 评级的档位与 oracle 一致" "want a text starting with: $(xv rating)" "got:  $text" ;;
    esac
    check_re "$tag 评级行的内容是短文案「档位（目标空间 x%）」或无法评级，不嵌评级口径" \
        '^((买入|增持|中性|减持)（目标空间 -?[0-9.]+%）|无法评级（两法都没有结果）)$' "$text"
    check_eq "$tag 评级行的状态是 -" "-" "$(printf '%s\n' "$row" | cut -f12)"
    check_eq "$tag 评级行引用中性情景的目标价与现价" "tp_base;price" "$(printf '%s\n' "$row" | cut -f11)"
    check_eq "$tag 评级行的来源写 references/valuation.md（评级带在仓库里）" "references/valuation.md" "$(printf '%s\n' "$row" | cut -f9)"
    check_eq "$tag 其余的评级行都写着被谁取代" "" "$(jrows "$f" rating | awk -F'\t' '$12 != "-" && $12 !~ /^已被 v[0-9][0-9] 取代$/' | cut -f1 | paste -sd, -)"
    if [[ "$(xv rating)" != 无法评级* ]]; then
        check_num "$tag 评级行里的目标空间就是 upside_base" "$(ff "$f" upside_base 2)" "$(sed -n 's/^[^（]*（目标空间 \(-\{0,1\}[0-9.]*\)%.*/\1/p' <<< "$text")"
    fi
}

stop_check() { # <tag>: after 估值完成 next gives DONE or a later stage's command, never one of the valuation stage
    do_next
    check_re "$1 估值完成后 next 给 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE( --done)?)\$" "$NEXT_LAST"
    check_nore "$1 估值完成后 next 不再给估值阶段的命令" '[[:space:]]valuation[[:space:]]' "$NEXT_LAST"
}

# ---------------------------------------------------------------- this stage's own machinery

build_kit4() { # the peers' fixture generator, the oracle and the fetch stub, next to the earlier kits
    cat > "$WORK/gen4.pl" <<'PERL_GEN4'
#!/usr/bin/perl
# gen4.pl <fundamentals fixture dir> <peer fixture dir> — the responses the valuation stage needs for its peers, shaped
# like the live endpoints of 2026-12-09 (CoinGecko /coins/markets answers a list of objects; the DefiLlama endpoints are
# as in gen2.pl). Run by tests/acceptance/r4_valuation.sh, never by scripts/.
use strict; use warnings; use JSON::PP; use Time::Local; use File::Path qw(make_path);

my ($d2, $d4) = @ARGV;
make_path($d2) unless -d $d2;
make_path($d4) unless -d $d4;
my $DAY = 86_400;
my $d_last = timegm(0, 0, 0, 7, 11, 2026); # the last completed UTC day, as in gen2.pl
# id, slug, market cap, fdv, tvl, fees a day, revenue a day (0: the revenue endpoint answers 404), days of history
# days=100: enough for 30d/90d annualization tests, not enough for 365d peer_flow_n≥2 —
# so valuation --window 30d is the allowed 被迫短窗 path (default-window discipline).
my @peers = (
    ['peera', 'peer-a', 20_000_000_000, 30_000_000_000, 750_000_000, 1_000_000, 700_000, 100],
    ['peerb', 'peer-b', 22_000_000_000, 33_000_000_000, 800_000_000, 1_200_000, 750_000, 100],
    # the outlier: twice the market cap on a fifth of the fees and the revenue, a normal TVL multiple
    ['peerc', 'peer-c', 40_000_000_000, 50_000_000_000, 1_600_000_000, 200_000, 140_000, 100],
    # a short history: twenty days of fees, no revenue endpoint
    ['peerd', 'peer-d', 5_000_000_000, 6_000_000_000, 300_000_000, 900_000, 0, 20],
);
sub put {
    my ($name, $doc) = @_;
    open my $h, '>', $name or die "gen4: $name: $!\n";
    print {$h} $doc;
    close $h or die "gen4: $name: $!\n";
}
my $json = JSON::PP->new->canonical;
for my $p (@peers) {
    my ($id, $slug, $mcap, $fdv, $tvl, $fees, $rev, $days) = @$p;
    put("$d4/markets_$id.json", $json->encode([{id => $id, symbol => $id, name => "Peer $id", market_cap_rank => 500,
        current_price => 1, market_cap => $mcap, fully_diluted_valuation => $fdv, total_volume => 1_000_000,
        circulating_supply => 1}]) . "\n");
    put("$d2/tvl_$slug.json", "$tvl\n");
    next unless $days;
    for my $c (['fees', $fees], ['revenue', $rev], ['holders_revenue', $rev * 0.4]) {
        next unless $c->[1];
        my $chart = [map { [$d_last - ($days - 1 - $_) * $DAY, $c->[1]] } 0 .. $days - 1];
        # the provider's own aggregates are wrong on purpose, as in gen2.pl: the pipeline sums the chart
        put("$d2/$c->[0]_$slug.json", $json->encode({slug => $slug, total24h => $c->[1], total30d => 1, total1y => 2,
            totalDataChart => $chart}) . "\n");
    }
}
PERL_GEN4
    cat > "$WORK/oracle4.pl" <<'PERL_ORACLE4'
#!/usr/bin/perl
# oracle4.pl <fundamentals fixture dir> <peer fixture dir> <market expectations> <fundamentals expectations>
#            <none|nofee|main|d11|d20|band<percent>> <out> [id:slug ...]
# What the valuation stage must book, computed here from the fixture files, the expectations the R1 and R2 oracles
# wrote for the subject and the assumptions named in the output's plan line. It shares nothing with scripts/.
#   none              no assumption is registered
#   nofee             the subject has neither fees nor revenue
#   main, d11, d20    the assumptions that put method 1 on 100 and method 2 on 125, 110, 120
#   band<percent>     only supply_12m, solved so that the base target price is <percent>% above the price
# Output, "key<TAB>value" a line: plan (the assumptions to register), the rows of facts.tsv (n.d. where a row cannot be
# computed), outliers_<multiple> (the peers flagged, or 无), sample_<multiple> (peers with that multiple), rating, needs_ruling.
use strict; use warnings; use JSON::PP;

my ($fx2, $fx4, $exp1, $exp2, $variant, $out, @peers) = @ARGV;
die "usage: oracle4.pl <fx2> <fx4> <market exp> <fundamentals exp> <none|nofee|main|d11|d20|band<percent>> <out> [id:slug ...]\n"
    unless defined $out && @peers;
sub slurp { open my $h, '<', $_[0] or die "oracle4: cannot read $_[0]\n"; local $/; my $t = <$h>; close $h; return $t }
sub jload { return JSON::PP->new->decode(slurp($_[0])) }
sub read_exp { my %e; for my $l (split /\n/, slurp($_[0])) { my ($k, $x) = split /\t/, $l; $e{$k} = $x } return \%e }
sub num { return undef if !defined $_[0] || $_[0] !~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/; return $_[0] + 0 }
sub sum { my $t = 0; $t += $_ for @_; return $t }
sub median { my @s = sort { $a <=> $b } @_; my $n = @s; return $n % 2 ? $s[($n - 1) / 2] : ($s[$n / 2 - 1] + $s[$n / 2]) / 2 }
sub round4 { return sprintf('%.4f', $_[0]) + 0 }
sub outliers { # the indexes beyond the modified z score: 0.6745 * (x - median) / MAD, absolute value above 3.5; none
    # with fewer than three values or a MAD of zero
    my @v = @_;
    return () if @v < 3;
    my $med = median(@v);
    my $mad = median(map { abs($_ - $med) } @v);
    return () if $mad == 0;
    return grep { abs(0.6745 * ($v[$_] - $med) / $mad) > 3.5 } 0 .. $#v;
}
sub div { my ($a, $b) = @_; return undef unless defined $a && defined $b && $b != 0; return $a / $b }
sub fmt { my ($x) = @_; return 'n.d.' unless defined $x; return sprintf('%.12g', $x) }
my $ann = sub { my ($x) = @_; return defined $x ? $x * 365 / 30 : undef };
sub mults { # market cap, fdv, tvl, fees/30d, revenue/30d, holders_revenue/30d -> the eight multiples, undef where an input is missing
    my ($mc, $fd, $tv, $f30, $r30, $hr30) = @_;
    my ($af, $ar, $ah) = ($ann->($f30), $ann->($r30), $ann->($hr30));
    return {fees => div($mc, $af), revenue => div($mc, $ar), tvl => div($mc, $tv),
            fees_fdv => div($fd, $af), revenue_fdv => div($fd, $ar), tvl_fdv => div($fd, $tv),
            holders_revenue => div($mc, $ah), holders_revenue_fdv => div($fd, $ah)};
}
sub tail_sum { # <chart file> <days>: the sum of the last <days> points, undef without a chart long enough
    my ($file, $n) = @_;
    return undef unless -f $file;
    my $c = jload($file)->{totalDataChart};
    return undef unless ref $c eq 'ARRAY' && @$c;
    my @v = map { $_->[1] + 0 } @$c;
    return @v >= $n ? sum(@v[-$n .. -1]) : undef;
}

my ($m, $f) = (read_exp($exp1), read_exp($exp2));
my %e;
my (@pm, @ids);
for my $i (0 .. $#peers) { # in registration order: p01, p02, ...
    my ($id, $slug) = split /:/, $peers[$i];
    my $p = sprintf('p%02d', $i + 1);
    push @ids, $p;
    my ($mc, $fd) = (undef, undef);
    if (-f "$fx4/markets_$id.json") {
        my ($o) = @{jload("$fx4/markets_$id.json")};
        ($mc, $fd) = (num($o->{market_cap}), num($o->{fully_diluted_valuation}));
    }
    # /tvl answers a bare number with a line break at the end
    my $tv = -f "$fx2/tvl_$slug.json" ? num(slurp("$fx2/tvl_$slug.json") =~ s/\s+\z//r) : undef;
    my ($f30, $f1y) = (tail_sum("$fx2/fees_$slug.json", 30), tail_sum("$fx2/fees_$slug.json", 365));
    my ($r30, $r1y) = (tail_sum("$fx2/revenue_$slug.json", 30), tail_sum("$fx2/revenue_$slug.json", 365));
    my ($hr30, $hr1y) = (tail_sum("$fx2/holders_revenue_$slug.json", 30), tail_sum("$fx2/holders_revenue_$slug.json", 365));
    $e{"${p}_market_cap"} = fmt($mc); $e{"${p}_fdv"} = fmt($fd); $e{"${p}_tvl"} = fmt($tv);
    $e{"${p}_fees_30d"} = fmt($f30); $e{"${p}_fees_1y"} = fmt($f1y);
    $e{"${p}_revenue_30d"} = fmt($r30); $e{"${p}_revenue_1y"} = fmt($r1y);
    $e{"${p}_holders_revenue_30d"} = fmt($hr30); $e{"${p}_holders_revenue_1y"} = fmt($hr1y);
    my $mu = mults($mc, $fd, $tv, $f30, $r30, $hr30);
    $e{"${p}_mult_$_"} = fmt($mu->{$_}) for sort keys %$mu;
    push @pm, $mu;
}

# the subject: what the R1 and R2 oracles expect the market and fundamentals stages to have booked
my ($PR, $MC, $FD) = (num($m->{price}), num($m->{market_cap}), num($m->{fdv}));
my ($F30, $R30, $TV) = (num($f->{fees_30d}), num($f->{revenue_30d}), num($f->{tvl}));
($F30, $R30) = (undef, undef) if $variant eq 'nofee';
my $own = mults($MC, $FD, $TV, $F30, $R30, undef); # subject holders_revenue chart is not in the stub fixtures (404 -> n.d.)
$e{"mult_$_"} = fmt($own->{$_}) for sort keys %$own;

my (%med, %out, %sample);
for my $k (sort keys %$own) {
    my @idx = grep { defined $pm[$_]->{$k} } 0 .. $#pm;
    my @v = map { $pm[$_]->{$k} } @idx;
    $med{$k} = @v ? median(@v) : undef;
    my @o = outliers(@v);
    $sample{$k} = scalar @v;
    $out{$k} = @o ? join(',', map { $ids[$idx[$_]] } @o) : '无';
    $e{"peer_median_mult_$k"} = fmt($med{$k});
}

# the plan: the assumptions the probe registers
my ($S, $G, $HS, $R) = (undef, undef, undef, undef);
my (@caps, @capsf);
push @caps, $med{fees} * $ann->($F30) if defined $med{fees} && defined $F30;
push @caps, $med{revenue} * $ann->($R30) if defined $med{revenue} && defined $R30;
push @caps, $med{tvl} * $TV if defined $med{tvl} && defined $TV && $TV > 0;
push @capsf, $med{fees_fdv} * $ann->($F30) if defined $med{fees_fdv} && defined $F30;
push @capsf, $med{revenue_fdv} * $ann->($R30) if defined $med{revenue_fdv} && defined $R30;
push @capsf, $med{tvl_fdv} * $TV if defined $med{tvl_fdv} && defined $TV && $TV > 0;
my $medimp = @caps ? median(@caps) : undef;
my $medimpf = @capsf ? median(@capsf) : undef;
my %k = (main => 1.25, d11 => 1.10, d20 => 1.20);
die "oracle4: variant $variant needs method 1 to be computable\n"
    if (exists $k{$variant} || $variant =~ /\Aband[0-9]+\z/) && !defined $medimp;
if (exists $k{$variant}) {
    # method 1 lands on 100 by the choice of supply_12m; method 2 on k * 100 by the choice of the growth rate
    # (holder share 100, discount rate 8): hrev12 * (1 + med_hr) / 1.08 / S where hrev12 = rev12 * HS / 100
    $S = $medimp / 100;
    ($HS, $R) = (100, 8);
    $G = (($k{$variant} * $medimp * (1 + $R / 100)) / ($ann->($R30) * ($HS / 100) * (1 + $med{holders_revenue})) - 1) * 100;
}
elsif ($variant =~ /\Aband([0-9]+)\z/) { $S = $medimp / ($PR * ($1 / 100)) }
my @plan;
if (defined $S) {
    push @plan, 'supply_12m=' . sprintf('%.10g', $S);
    if (defined $G) {
        push @plan, 'revenue_growth=' . sprintf('%.10g', $G), 'holder_share=' . sprintf('%.10g', $HS),
                   'discount_rate=' . sprintf('%.10g', $R);
    }
}
$e{plan} = join(';', @plan);

# the two methods, the target price, the scenarios, the space and the band
my $tp1 = defined $S && defined $medimp ? $medimp / $S : undef;
my $tp1f = defined $S && defined $medimpf ? $medimpf / $S : undef;
my $tp2;
if (defined $S && defined $G && defined $HS && defined $R && defined $R30
        && ($sample{holders_revenue} // 0) >= 2 && defined $med{holders_revenue}) {
    my $rev12 = $ann->($R30) * (1 + $G / 100);
    my $hrev12 = $rev12 * ($HS / 100);
    $tp2 = ($hrev12 + $hrev12 * $med{holders_revenue}) / (1 + $R / 100) / $S;
}
my @have = sort { $a <=> $b } grep { defined } ($tp1, $tp2);
my $tg = @have ? $have[0] : undef; # the lower method without a ruling; method 1, the lower one, after the ruling of V1
my $dg = defined $tp1 && defined $tp2 ? round4(abs($tp1 - $tp2) / $have[0] * 100) : undef;
$e{tp_method1} = fmt($tp1); $e{tp_method1_fdv} = fmt($tp1f); $e{tp_method2} = fmt($tp2);
$e{tp_target} = fmt($tg); $e{tp_divergence} = fmt($dg);
$e{tp_bear} = fmt(defined $tg ? $tg * 0.8 * 0.8 : undef);
$e{tp_base} = fmt($tg);
$e{tp_bull} = fmt(defined $tg ? $tg * 1.25 * 1.2 : undef);
my $up = defined $tg && defined $PR ? round4(($tg - $PR) / $PR * 100) : undef;
$e{upside_base} = fmt($up);
$e{rating} = !defined $up ? '无法评级（两法都没有结果）' : $up > 15 ? '买入' : $up >= 5 ? '增持' : $up >= -5 ? '中性' : '减持';
$e{needs_ruling} = defined $dg && $dg > 20 ? 1 : 0;

open my $o, '>', $out or die "oracle4: $out: $!\n";
print {$o} "plan\t$e{plan}\n";
print {$o} "$_\t$e{$_}\n" for sort keys %e;
print {$o} "outliers_mult_$_\t$out{$_}\nsample_mult_$_\t$sample{$_}\n" for sort keys %med;
close $o or die "oracle4: $out: $!\n";
PERL_ORACLE4
    cat > "$WORK/stub4.sh" <<'STUB4'
#!/usr/bin/env bash
# R4 fetch stub: <url> <outfile>. Answers CoinGecko /coins/markets for the peers from $STUB_FX4 (an id without a fixture
# is left out of the answer, the way the live endpoint answers an unknown id) and hands every other URL to the R2 stub
# ($STUB2_PATH). The R1 tokens of $STUB_FAIL keep their meaning through the R2 stub; the token "markets" takes
# /coins/markets down (no response).
set -u
url="$1"; out="$2"
rest="${url#*://}"; host="${rest%%/*}"; rest="${rest#*/}"
q=""; case "$rest" in *\?*) q="${rest#*\?}"; rest="${rest%%\?*}" ;; esac
path="/$rest"
if [[ "$host" == api.coingecko.com && "$path" == /api/v3/coins/markets ]]; then
    case " ${STUB_FAIL:-} " in *" markets "*) echo "stub4: CoinGecko /coins/markets is down ($url)" >&2; exit 1 ;; esac
    ids="$(printf '%s\n' "$q" | tr '&' '\n' | sed -n 's/^ids=//p' | head -n 1)"
    printf '%s\n' 200
    perl -MJSON::PP -e '
        my ($fx, $ids, $out) = @ARGV; my @rows;
        for my $id (split /,/, $ids) {
            my $f = "$fx/markets_$id.json";
            next unless -f $f;
            open my $h, "<", $f or exit 1; my $j = JSON::PP->new->decode(do { local $/; <$h> }); close $h;
            push @rows, @$j;
        }
        open my $o, ">", $out or exit 1; print {$o} JSON::PP->new->canonical->encode(\@rows);' "$STUB_FX4" "$ids" "$out" || exit 1
    exit 0
fi
exec bash "$STUB2_PATH" "$url" "$out"
STUB4
}

use_home4() { # <home> <market variant> <fundamentals variant> [what export-refs does]: the R3 home plus the peers
    use_home3 "$1" "$2" "$3" "$4"
    export STUB_FX4="$WORK/fx4" STUB2_PATH="$WORK/stub2.sh"
    perl "$WORK/gen4.pl" "$STUB_FX2" "$STUB_FX4" || { echo "cannot run: the peer fixture generator failed" >&2; exit 2; }
    export CRYPTO_RESEARCH_FETCH="bash $WORK/stub4.sh"
}

exp4() { # <variant> <output file> [peers as id:slug ...]: the expectations of oracle4; V_EXP names the file
    local v="$1" out="$2"
    shift 2
    # the subject's own rows come from the expectations of the R1 and R2 oracles, computed once
    [[ -s "$WORK/exp.tsv" ]] || oracle ok > /dev/null
    [[ -s "$WORK/exp2.tsv" ]] || oracle2 ok "$WORK/exp2.tsv" > /dev/null
    perl "$WORK/oracle4.pl" "$STUB_FX2" "$STUB_FX4" "$WORK/exp.tsv" "$WORK/exp2.tsv" "$v" "$out" "$@" 2>&1 || { echo "cannot run: oracle4 failed" >&2; exit 2; }
    V_EXP="$out"
}

read_plan() { # the oracle's plan line -> PL_SUPPLY, PL_G, PL_HS, PL_R ("" for an assumption the plan does not register)
    local item
    PL_SUPPLY=""; PL_G=""; PL_HS=""; PL_R=""
    for item in $(printf '%s\n' "$(xv plan)" | tr ';' ' '); do
        case "${item%%=*}" in
            supply_12m) PL_SUPPLY="${item#*=}" ;;
            revenue_growth) PL_G="${item#*=}" ;;
            holder_share) PL_HS="${item#*=}" ;;
            discount_rate) PL_R="${item#*=}" ;;
        esac
    done
}

to_thesis_done() { # after to_fundamentals_done: one claim verified by the stand-in, one thesis with a signpost, the thesis gate passed
    reg inflation "$T_HIP" hip
    fund_gate
    do_next
    check_re "$SCN next 给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "$SCN verify 退出 0" 0 "$CMD_RC"
    # a second claim the stand-in can confirm: it stays 未核验 unless verify runs a second time
    reg value_capture "$T_AF" hip
    cr thesis "$RUN" add --text "$TH1" --claims c01
    check_eq "$SCN 登记论点退出 0" 0 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "$SCN 登记论点的路标退出 0" 0 "$CR_RC"
    cr thesis "$RUN" --done
    check_eq "$SCN 论点闸门退出 0" 0 "$CR_RC"
}

peer_add() { # <coingecko id> <slug> <expected id>
    cr peer "$RUN" add --coingecko "$1" --llama "$2" --basis "$PEER_BASIS"
    check_eq "$SCN 登记同业 $2 退出 0" 0 "$CR_RC"
    check_eq "$SCN 登记同业 $2 打印编号" "$3" "$(last_line "$CR_OUT")"
}
assump() { # <key> <value> <basis> [evidence]: one assumption; without evidence it is the one flagged 待证据
    # holder_share requires a --tier band tag; map value into the band it falls inside so this
    # arithmetic probe does not mix tier-band soft warnings into its plan expectations.
    if [[ "$1" == holder_share ]]; then
        local t
        t="$(awk -v v="$2" 'BEGIN { if (v == 0) print "D"; else if (v <= 40) print "C"; else if (v <= 75) print "B"; else print "A" }')"
        if [[ $# -ge 4 ]]; then cr assumption "$RUN" add --key "$1" --value "$2" --basis "$3" --evidence "$4" --tier "$t"
        else cr assumption "$RUN" add --key "$1" --value "$2" --basis "$3" --tier "$t"; fi
    elif [[ $# -ge 4 ]]; then cr assumption "$RUN" add --key "$1" --value "$2" --basis "$3" --evidence "$4"
    else cr assumption "$RUN" add --key "$1" --value "$2" --basis "$3"; fi
    check_eq "$SCN 登记假设 $1 退出 0" 0 "$CR_RC"
}
scen() { # <name> <text> <revenue ratio> <multiple ratio> <expected id>
    cr scenario "$RUN" add --name "$1" --text "$2" --revenue "$3" --multiple "$4" --facts tvl
    check_eq "$SCN 登记情景 $1 退出 0" 0 "$CR_RC"
    check_eq "$SCN 登记情景 $1 打印编号" "$5" "$(last_line "$CR_OUT")"
}
sp_scen() { # <scenario id>: one signpost for a scenario
    cr signpost "$RUN" add --scenario "$1" --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "$SCN 给情景 $1 登记路标退出 0" 0 "$CR_RC"
}
calc() { # the script part of the valuation stage
    cr valuation "$RUN" --window 30d
    check_eq "$SCN valuation 退出 0" 0 "$CR_RC"
}
three_scenarios() { # bear, base and bull, each with a signpost
    scen bear '费用与收入都下滑两成' 0.8 0.8 b01
    scen base '延续当前的费用与收入' 1 1 b02
    scen bull '费用与收入各增长两成以上' 1.25 1.2 b03
    sp_scen b01
    sp_scen b02
    sp_scen b03
}
four_assumptions() { # the oracle's plan: all four assumptions, each with evidence
    assump supply_12m "$PL_SUPPLY" '按解锁时间表推到 12 个月后（夹具）' circ_supply
    assump revenue_growth "$PL_G" '按近一年的收入趋势（夹具）' c01
    assump holder_share "$PL_HS" '回购用掉全部收入（夹具）' fees_30d
    assump discount_rate "$PL_R" '折现率取 8%（夹具）' tvl
}

prep4() { # <home> <market variant> <fundamentals variant>: thesis done, three peers registered, valued once without assumptions
    use_home4 "$1" "$2" "$3" ok
    REG_TXT="$WORK/reg_${SCN}.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 1
    to_fundamentals_done || return 1
    to_thesis_done || return 1
    V_F="$1/$RUN"
    peer_add peera peer-a p01
    peer_add peerb peer-b p02
    peer_add peerc peer-c p03
    do_next
    check_re "$SCN 论点完成后 next 给 valuation" "^NEXT: bash scripts/crypto_research_ctl\\.sh valuation $RUN_ID_RE\$" "$NEXT_LAST"
    calc
}

selftest4() { # this probe's own machinery must be right before its red can mean anything
    local d="$WORK/self4" tab=$'\t' out rc fx2 fx4 ts='2026-12-09T00:00:00Z' p
    use_home4 "$WORK/home/self4" ok ok ok
    fx2="$STUB_FX2"; fx4="$STUB_FX4"
    for p in "$fx4/markets_peera.json" "$fx4/markets_peerb.json" "$fx4/markets_peerc.json" "$fx4/markets_peerd.json" \
             "$fx2/tvl_peer-a.json" "$fx2/fees_peer-b.json" "$fx2/revenue_peer-c.json" "$fx2/tvl_peer-d.json" "$fx2/fees_peer-d.json"; do
        check_eq "自检：同业夹具 $(basename "$p") 已生成" 1 "$([[ -f "$p" ]] && echo 1 || echo 0)"
    done
    check_eq "自检：没有收入的同业没有收入夹具" 0 "$([[ -f "$fx2/revenue_peer-d.json" ]] && echo 1 || echo 0)"
    check_eq "自检：费用只有 20 天的那个同业" 20 "$(perl -MJSON::PP -e 'my $j = JSON::PP->new->decode(do { local $/; <STDIN> }); print scalar @{$j->{totalDataChart}}' < "$fx2/fees_peer-d.json")"
    check_num "自检：同业 A 的近 30 天费用之和是三千万" 30000000 "$(perl -MJSON::PP -e 'my $j = JSON::PP->new->decode(do { local $/; <STDIN> }); my $s = 0; $s += $_->[1] for @{$j->{totalDataChart}}[-30 .. -1]; print $s' < "$fx2/fees_peer-a.json")"
    # the stub
    export STUB_FAIL=""
    bash "$WORK/stub4.sh" 'https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=peera,nosuchcoin' "$WORK/self4_markets.json" > "$WORK/self4_status.txt" 2>&1; rc=$?
    check_eq "自检：替身对 /coins/markets 退出 0" 0 "$rc"
    check_eq "自检：状态行是 200" 200 "$(head -n 1 "$WORK/self4_status.txt")"
    check_eq "自检：只答出有夹具的那个同业" "peera" "$(perl -MJSON::PP -e 'my $j = JSON::PP->new->decode(do { local $/; <STDIN> }); print join(",", map { $_->{id} } @$j)' < "$WORK/self4_markets.json")"
    bash "$WORK/stub4.sh" 'https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=nosuchcoin' "$WORK/self4_markets.json" > /dev/null 2>&1
    check_eq "自检：id 没有夹具时答空列表" "[]" "$(cat "$WORK/self4_markets.json")"
    STUB_FAIL=markets bash "$WORK/stub4.sh" 'https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=peera' "$WORK/self4_markets.json" > /dev/null 2>&1; rc=$?
    check_nore "自检：令 /coins/markets 宕掉时没有响应（退出非 0）" '^0$' "$rc"
    bash "$WORK/stub4.sh" 'https://api.llama.fi/tvl/peer-b' "$WORK/self4_tvl.txt" > "$WORK/self4_status.txt" 2>&1; rc=$?
    check_eq "自检：其余网址交给 R2 替身（退出 0）" 0 "$rc"
    check_eq "自检：同业的 TVL 从夹具答出" "200 $(cat "$fx2/tvl_peer-b.json" | tr -d '\n')" "$(head -n 1 "$WORK/self4_status.txt") $(tr -d '\n' < "$WORK/self4_tvl.txt")"
    bash "$WORK/stub4.sh" 'https://api.llama.fi/tvl/nosuch-slug' "$WORK/self4_body.json" > "$WORK/self4_status.txt" 2>&1
    check_eq "自检：协议标识没有夹具时状态行是 404" 404 "$(head -n 1 "$WORK/self4_status.txt")"
    # the oracle against values worked out by hand
    exp4 none "$WORK/self4_none.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_num "自检：oracle 的同业中位「市值 / 年化费用」与手算一致" 54.79452054794521 "$(xv peer_median_mult_fees)"
    check_num "自检：oracle 的同业中位「市值 / 年化收入」与手算一致" 80.36529680365297 "$(xv peer_median_mult_revenue)"
    check_num "自检：oracle 的同业中位「市值 / TVL」与手算一致" 26.666666666666668 "$(xv peer_median_mult_tvl)"
    # holder daily revenue is 40% of revenue daily, so each peer's holder multiple is 2.5x its revenue multiple:
    # peers A/B/C give 195.694716242…, 200.913242009… (22e9 / (300000*365)), 1956.947… -> median = 44000/219, outlier p03
    check_num "自检：oracle 的同业中位「市值 / 年化持币人收入」与手算一致" 200.91324200913243 "$(xv peer_median_mult_holders_revenue)"
    check_eq "自检：持币人收入倍数上离群的是 p03" "p03" "$(xv outliers_mult_holders_revenue)"
    check_eq "自检：十倍的那个同业在费用倍数上标了离群" "p03" "$(xv outliers_mult_fees)"
    check_eq "自检：十倍的那个同业在收入倍数上标了离群" "p03" "$(xv outliers_mult_revenue)"
    check_eq "自检：TVL 倍数正常，没有离群" "无" "$(xv outliers_mult_tvl)"
    check_eq "自检：中位数的样本数是三个" "3 3 3 3" "$(xv sample_mult_fees) $(xv sample_mult_revenue) $(xv sample_mult_tvl) $(xv sample_mult_holders_revenue)"
    check_num "自检：同业的 TVL 抄自夹具" 750000000 "$(xv p01_tvl)"
    check_eq "自检：没有假设时两法都是 n.d." "n.d. n.d." "$(xv tp_method1) $(xv tp_method2)"
    exp4 main "$WORK/self4_main.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_num "自检：main 的解让第一法落在 100" 100 "$(xv tp_method1)"
    check_num "自检：main 的解让第二法落在 125" 125 "$(xv tp_method2)"
    check_eq "自检：main 的分歧是 25，要裁定" "25 1" "$(xv tp_divergence) $(xv needs_ruling)"
    check_nore "自检：完全稀释口径的第一法另有目标价（不是 n.d.、不等于流通口径）" "^n\\.d\\.$|^$(xv tp_method1)\\$" "$(xv tp_method1_fdv)"
    exp4 d20 "$WORK/self4_d20.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：相差两成的那组不要裁定" "20 0" "$(xv tp_divergence) $(xv needs_ruling)"
    exp4 d11 "$WORK/self4_d11.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：相差一成的那组不要裁定" "10 0" "$(xv tp_divergence) $(xv needs_ruling)"
    exp4 band115 "$WORK/self4_band115.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：高于现价 15% 的那一档是增持（不是买入）" "15 增持" "$(xv upside_base) $(xv rating)"
    exp4 band95 "$WORK/self4_band95.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：低于现价 5% 的那一档是中性（不是减持）" "-5 中性" "$(xv upside_base) $(xv rating)"
    exp4 nofee "$WORK/self4_nofee.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：没有费用与收入时评级行写无法评级" "无法评级（两法都没有结果）" "$(xv rating)"
    exp4 none "$WORK/self4_d.tsv" peera:peer-a peerb:peer-b peerc:peer-c peerd:peer-d
    check_eq "自检：历史不足的同业费用记 n.d." "n.d. n.d." "$(xv p04_fees_30d) $(xv p04_revenue_30d)"
    # check_val against ledgers written by hand: one right, each wrong one in one way
    rm -rf "$d"; mkdir -p "$d/ok" "$d/w1" "$d/w2" "$d/w3" "$d/w4" "$d/w5"
    printf '%s\n' \
        "mult_fees${tab}54.79452054794521${tab}倍${tab}测算${tab}-${tab}$ts${tab}$ts${tab}inputs: market_cap,fees_30d；口径: 市值 / 年化费用（年化 = 近 30 天之和 × 365 / 30）" \
        "tp_method2${tab}n.d.${tab}USD${tab}测算${tab}-${tab}$ts${tab}$ts${tab}源不可用（缺：supply_12m）" \
        "p01_market_cap${tab}20000000000${tab}USD${tab}CoinGecko${tab}/api/v3/coins/markets?vs_currency=usd&ids=peera${tab}$ts${tab}$ts${tab}inputs: https://api.coingecko.com/api/v3/coins/markets" \
        "peer_median_mult_fees${tab}54.79452054794521${tab}倍${tab}测算${tab}-${tab}$ts${tab}$ts${tab}inputs: p01_mult_fees,p02_mult_fees,p03_mult_fees；口径: 市值 / 年化费用；同业 3 个（p01,p02,p03）；离群: p03" > "$d/ok/facts.tsv"
    printf 'mult_fees\t54.79452054794521\ntp_method2\tn.d.\np01_market_cap\t20000000000\npeer_median_mult_fees\t54.79452054794521\noutliers_mult_fees\tp03\nsample_mult_fees\t3\n' > "$WORK/self4_exp.tsv"
    sed 's/^mult_fees\t54.79/mult_fees\t53.00/' "$d/ok/facts.tsv" > "$d/w1/facts.tsv"
    grep -v '^tp_method2' "$d/ok/facts.tsv" > "$d/w2/facts.tsv"
    sed 's/^mult_fees\t54.79452054794521\t倍/mult_fees\t54.79452054794521\tx/' "$d/ok/facts.tsv" > "$d/w3/facts.tsv"
    sed 's/；离群: p03$/；离群: 无/' "$d/ok/facts.tsv" > "$d/w4/facts.tsv"
    awk -F'\t' 'BEGIN { OFS = "\t" } { NF = 7; print }' "$d/ok/facts.tsv" > "$d/w5/facts.tsv"
    V_EXP="$WORK/self4_exp.tsv"
    out="$( ( check_val 自检 "$d/ok" "$WORK/self4_exp.tsv" ) 2>&1 )"; check_nore "自检：check_val 放过一份对的账本" '^not ok' "$out"
    for p in w1 w2 w3 w4 w5; do
        out="$( ( check_val 自检 "$d/$p" "$WORK/self4_exp.tsv" ) 2>&1 )"
        check_re "自检：check_val 查出 $p 这份错的账本" '^not ok' "$out"
    done
    # check_judgments4 against ledgers written by hand
    mkdir -p "$d/j_ok" "$d/j_w1" "$d/j_w2" "$d/j_w3" "$d/j_w4"
    for p in j_ok j_w1 j_w2 j_w3 j_w4; do printf 'price\t55\ncirc_supply\t333870000\ntvl\t735421096.75\n' > "$d/$p/facts.tsv"; printf 'c01\tinflation\ttext\thttps://docs.example/x\t-\t未核验\n' > "$d/$p/claims.tsv"; done
    printf '%s\n' \
        "t01${tab}thesis${tab}-${tab}论点一${tab}-${tab}-${tab}-${tab}-${tab}-${tab}-${tab}c01${tab}-${tab}$ts" \
        "s01${tab}signpost${tab}t01${tab}-${tab}近 30 天费用${tab}低于 1 亿${tab}每月 5 日${tab}-${tab}-${tab}-${tab}t01${tab}-${tab}$ts" \
        "a01${tab}assumption${tab}-${tab}supply_12m=200000000（依据：解锁表）${tab}supply_12m${tab}200000000${tab}-${tab}-${tab}circ_supply${tab}-${tab}circ_supply${tab}-${tab}$ts" \
        "b01${tab}scenario${tab}-${tab}bear：费用下滑${tab}revenue,multiple${tab}0.8,0.8${tab}12 个月后${tab}-${tab}-${tab}-${tab}tvl${tab}-${tab}$ts" \
        "s02${tab}signpost${tab}b01${tab}-${tab}近 30 天费用${tab}低于 1 亿${tab}每月 5 日${tab}-${tab}-${tab}-${tab}b01${tab}-${tab}$ts" \
        "v01${tab}rating${tab}-${tab}买入（目标空间 81.8182%）${tab}upside_base${tab}81.8182${tab}12 个月后${tab}-${tab}references/valuation.md${tab}-${tab}tp_base;price${tab}-${tab}$ts" > "$d/j_ok/judgments.tsv"
    perl -pe 's/^v01\trating/x01\trating/' "$d/j_ok/judgments.tsv" > "$d/j_w1/judgments.tsv"
    perl -pe 's/^s02\tsignpost\tb01/s02\tsignpost\tb09/' "$d/j_ok/judgments.tsv" > "$d/j_w2/judgments.tsv"
    perl -pe 's/\tcirc_supply\t-\tcirc_supply\t-\t/\tnosuchkey\t-\tnosuchkey\t-\t/' "$d/j_ok/judgments.tsv" > "$d/j_w3/judgments.tsv"
    perl -ape '$_ = join("\t", @F[0 .. 10]) . "\n"' "$d/j_ok/judgments.tsv" > "$d/j_w4/judgments.tsv"
    check_eq "自检：手写的错账 j_w1 与对账不同（改了评级行的编号）" 1 "$(cmp -s "$d/j_ok/judgments.tsv" "$d/j_w1/judgments.tsv"; echo $?)"
    check_eq "自检：手写的错账 j_w2 与对账不同（改了路标的归属）" 1 "$(cmp -s "$d/j_ok/judgments.tsv" "$d/j_w2/judgments.tsv"; echo $?)"
    check_eq "自检：手写的错账 j_w3 与对账不同（改了假设的证据）" 1 "$(cmp -s "$d/j_ok/judgments.tsv" "$d/j_w3/judgments.tsv"; echo $?)"
    check_eq "自检：手写的错账 j_w4 与对账不同（少了一列）" 1 "$(cmp -s "$d/j_ok/judgments.tsv" "$d/j_w4/judgments.tsv"; echo $?)"

    out="$( ( check_judgments4 自检 "$d/j_ok" ) 2>&1 )"; check_nore "自检：check_judgments4 放过一份对的账本" '^not ok' "$out"
    for p in j_w1 j_w2 j_w3 j_w4; do
        out="$( ( check_judgments4 自检 "$d/$p" ) 2>&1 )"
        check_re "自检：check_judgments4 查出 $p 这份错的账本" '^not ok' "$out"
    done
    # check_jrow on the row V1 pins for an assumption without evidence (docs/design/pipeline.md §1: 时点 and 日期 are
    # '-', then 来源 [待证据], 影响 '-', 引用 '-', 状态 待证据): one right, one with a dash too many
    local a_shape
    mkdir -p "$d/a_ok" "$d/a_w1"
    printf 'a04\tassumption\t-\tdiscount_rate=8（依据：x）\tdiscount_rate\t8\t-\t-\t[待证据]\t-\t-\t待证据\t%s\n' "$ts" > "$d/a_ok/judgments.tsv"
    printf 'a04\tassumption\t-\tdiscount_rate=8（依据：x）\tdiscount_rate\t8\t-\t-\t-\t[待证据]\t-\t-\t待证据\t%s\n' "$ts" > "$d/a_w1/judgments.tsv"
    a_shape="assumption${tab}-${tab}discount_rate=8（依据：x）${tab}discount_rate${tab}8${tab}-${tab}-${tab}[待证据]${tab}-${tab}-${tab}待证据"
    out="$( ( check_jrow 自检 "$d/a_ok" a04 "$a_shape" ) 2>&1 )"; check_nore "自检：check_jrow 放过一行没有证据的假设（十一个字段）" '^not ok' "$out"
    out="$( ( check_jrow 自检 "$d/a_w1" a04 "$a_shape" ) 2>&1 )"; check_re "自检：check_jrow 查出多写一个横杠的那一行" '^not ok' "$out"
    check_eq "自检：空的表用 grep -c 数出来是 0，不是空串" 0 "$(printf '' | grep -c .)"
    # rating_check against ledgers written by hand: the band text is the fourth column, the oracle names the band
    local band='买入（目标空间 20%）' p
    mkdir -p "$d/r_ok" "$d/r_w1" "$d/r_w2" "$d/r_w3"
    for p in r_ok r_w1 r_w2 r_w3; do
        printf 'price\t55\tUSD\t测算\t-\t%s\t%s\tinputs: a\ntp_base\t66\tUSD\t测算\t-\t%s\t%s\tinputs: b\nupside_base\t20\t%%\t测算\t-\t%s\t%s\tinputs: c\n' "$ts" "$ts" "$ts" "$ts" "$ts" "$ts" > "$d/$p/facts.tsv"
    done
    printf 'v01\trating\t-\t%s\tupside_base\t20\t12 个月后\t-\treferences/valuation.md\t-\ttp_base;price\t-\t%s\n' "$band" "$ts" > "$d/r_ok/judgments.tsv"
    printf 'v01\trating\t%s\t-\tupside_base\t20\t12 个月后\t-\treferences/valuation.md\t-\ttp_base;price\t-\t%s\n' "$band" "$ts" > "$d/r_w1/judgments.tsv"
    printf 'v01\trating\t-\t%s\tupside_base\t20\t12 个月后\t-\treferences/valuation.md\t-\ttp_base;price\t-\t%s\n' "${band/买入/增持}" "$ts" > "$d/r_w2/judgments.tsv"
    { cat "$d/r_ok/judgments.tsv"; printf 'v02\trating\t-\t%s\tupside_base\t20\t12 个月后\t-\treferences/valuation.md\t-\ttp_base;price\t-\t%s\n' "$band" "$ts"; } > "$d/r_w3/judgments.tsv"
    V_EXP="$WORK/self4_rating.tsv"
    printf 'rating\t买入\n' > "$V_EXP"
    out="$( ( rating_check 自检 "$d/r_ok" ) 2>&1 )"; check_nore "自检：rating_check 放过一行对的评级行（内容在第四列）" '^not ok' "$out"
    out="$( ( rating_check 自检 "$d/r_w1" ) 2>&1 )"; check_re "自检：rating_check 查出内容放在第三列的评级行" '^not ok' "$out"
    out="$( ( rating_check 自检 "$d/r_w2" ) 2>&1 )"; check_re "自检：rating_check 查出档位与 oracle 不同的评级行" '^not ok' "$out"
    out="$( ( rating_check 自检 "$d/r_w3" ) 2>&1 )"; check_re "自检：rating_check 查出两行都没被取代的评级行" '^not ok' "$out"
    # the stop regex of this stage is tolerant at the boundary on purpose
    out="$( ( check_re 自检 '^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\.sh [a-z_]+ r[0-9]{3}-[0-9]{8}( --done)?)?$' 'DONE: 估值完成，后面还有阶段' ) 2>&1 )"; check_nore "自检：停点正则放过带文字的 DONE" '^not ok' "$out"
    out="$( ( check_re 自检 '^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\.sh [a-z_]+ r[0-9]{3}-[0-9]{8}( --done)?)?$' 'NEXT: bash scripts/crypto_research_ctl.sh risk r001-20261209 --done' ) 2>&1 )"; check_nore "自检：停点正则放过后续阶段带参数的命令" '^not ok' "$out"
    out="$( ( check_re 自检 '^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\.sh [a-z_]+ r[0-9]{3}-[0-9]{8}( --done)?)?$' 'NEXT: bash scripts/crypto_research_ctl.sh valuation r001-20261209 --done' ) 2>&1 )"; check_re "自检：停点正则仍认得估值自己的命令（所以「不再给估值命令」要另查）" '^ok' "$out"
    out="$( ( check_nore 自检 '[[:space:]]valuation[[:space:]]' 'NEXT: bash scripts/crypto_research_ctl.sh valuation r001-20261209 --done' ) 2>&1 )"; check_re "自检：「不再给估值命令」那条查出估值自己的命令" '^not ok' "$out"
}

# ---------------------------------------------------------------- scenarios

v1_main() {
    local home="$WORK/home/v1" f sig tab=$'\t'
    SCN=V1
    use_home4 "$home" ok ok ok
    REG_TXT="$WORK/reg_v1.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    # before the thesis stage is done no valuation command runs
    cr valuation "$RUN" --window 30d
    check_eq "V1 论点没完成时 valuation 退出 3" 3 "$CR_RC"
    cr peer "$RUN" add --coingecko peera --llama peer-a --basis "$PEER_BASIS"
    check_eq "V1 论点没完成时 peer add 退出 3" 3 "$CR_RC"
    cr valuation "$RUN" --done
    check_eq "V1 论点没完成时闸门退出 3" 3 "$CR_RC"
    to_thesis_done || return 0
    f="$home/$RUN"
    # once the thesis stage is done verify no longer rewrites the verdict
    sig="$(seal_of "$f")"
    cr verify "$RUN"
    check_eq "V1 论点完成后重跑 verify 退出 3" 3 "$CR_RC"
    check_eq "V1 论点完成后重跑 verify 账本不变（封条相同）" "$sig" "$(seal_of "$f")"
    check_eq "V1 论点完成后那条可核验的主张仍是未核验" "未核验" "$(awk -F'\t' -v t="$T_AF" '$3 == t { print $6; exit }' "$f/claims.tsv")"
    do_next
    check_re "V1 论点完成后 next 给 valuation" "^NEXT: bash scripts/crypto_research_ctl\\.sh valuation $RUN_ID_RE\$" "$NEXT_LAST"
    do_cmd
    check_eq "V1 一条同业都没有时 valuation 退出 3" 3 "$CMD_RC"
    check_has "V1 那时输出给出登记同业的命令" "peer $RUN add --coingecko" "$CMD_OUT"
    check_eq "V1 那时账本不变" "$sig" "$(seal_of "$f")"
    check_eq "V1 那时没有建 peers.tsv" "" "$(ls "$f/peers.tsv" 2>/dev/null)"
    # wrong, malformed and unreachable peers: nothing is registered
    cr peer "$RUN" add --coingecko nosuchcoin --llama peer-a --basis "随手写的"
    check_eq "V1 CoinGecko 没有这个 id 时退出 3" 3 "$CR_RC"
    check_eq "V1 CoinGecko 没有这个 id 时账本不变" "$sig" "$(seal_of "$f")"
    cr peer "$RUN" add --coingecko peera --llama nosuch-slug --basis "随手写的"
    check_eq "V1 DefiLlama 没有这个协议标识时退出 3" 3 "$CR_RC"
    check_eq "V1 DefiLlama 没有这个协议标识时账本不变" "$sig" "$(seal_of "$f")"
    cr peer "$RUN" add --coingecko peera --llama peer-a
    check_eq "V1 缺依据是用法错误" 2 "$CR_RC"
    cr peer "$RUN" add --coingecko 'bad id' --llama peer-a --basis "随手写的"
    check_eq "V1 id 带非法字符是用法错误" 2 "$CR_RC"
    cr peer "$RUN" add --coingecko peera --llama peer-a --basis ""
    check_eq "V1 依据为空是拒绝" 1 "$CR_RC"
    cr peer "$RUN" add --coingecko peera --llama peer-a --basis "$(printf 'a\tb')"
    check_eq "V1 依据带制表符是拒绝" 1 "$CR_RC"
    export STUB_FAIL=markets
    cr peer "$RUN" add --coingecko peerb --llama peer-b --basis "随手写的"
    export STUB_FAIL=""
    check_eq "V1 CoinGecko 没有响应时退出 3" 3 "$CR_RC"
    check_has "V1 那时说明是源不可用" "源不可用" "$CR_OUT"
    check_eq "V1 取数没有响应时账本不变" "$sig" "$(seal_of "$f")"
    check_eq "V1 被拒的同业一行都没登记" "" "$(ls "$f/peers.tsv" 2>/dev/null)"
    # three peers
    peer_add peera peer-a p01
    peer_add peerb peer-b p02
    peer_add peerc peer-c p03
    check_peers "V1" "$f" "$(printf 'p01\tpeera\tpeer-a\t%s\np02\tpeerb\tpeer-b\t%s\np03\tpeerc\tpeer-c\t%s' "$PEER_BASIS" "$PEER_BASIS" "$PEER_BASIS")"
    sig="$(seal_of "$f")"
    cr peer "$RUN" add --coingecko peera --llama peer-x --basis "重复的 id"
    check_eq "V1 同一个 CoinGecko id 登记第二次是拒绝" 1 "$CR_RC"
    cr peer "$RUN" add --coingecko peerx --llama peer-a --basis "重复的协议标识"
    check_eq "V1 同一个协议标识登记第二次是拒绝" 1 "$CR_RC"
    check_eq "V1 重复登记被拒后账本不变" "$sig" "$(seal_of "$f")"
    # the script part without assumptions: the multiples are there, the two methods are not
    exp4 none "$WORK/exp_v1a.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    calc
    check_val "V1 没有假设时" "$f" "$WORK/exp_v1a.tsv"
    check_eq "V1 脚本部分算过之后 state 记着" "ok" "$(srow "$f" valuation_calc)"
    check_re "V1 写入 compare_30d 同业收入倍数对照" '^[0-9]' "$(ff "$f" compare_30d_peer_median_mult_revenue 2)"
    check_re "V1 写入 compare_90d 同业收入倍数对照" '^[0-9]' "$(ff "$f" compare_90d_peer_median_mult_revenue 2)"
    check_re "V1 写入 compare_30d 同业持币人收入倍数对照" '^[0-9]' "$(ff "$f" compare_30d_peer_median_mult_holders_revenue 2)"
    check_eq "V1 短窗主测仍写入 compare_365d 对照键" "compare_365d_tp_method1" "$(ff "$f" compare_365d_tp_method1 1)"
    check_has "V1 没有 supply_12m 时第一法的理由点名它" "supply_12m" "$(ff "$f" tp_method1 8)"
    check_has "V1 输出给出登记假设的命令" "assumption $RUN add --key supply_12m" "$CR_OUT"
    check_re "V1 输出列出本阶段写的行" "^tp_method1${tab}n\.d\." "$CR_OUT"
    do_next
    check_re "V1 算过之后 next 给估值的闸门" "^NEXT: bash scripts/crypto_research_ctl\\.sh valuation $RUN_ID_RE --done\$" "$NEXT_LAST"
    # the assumptions of the oracle's plan
    exp4 main "$WORK/exp_v1.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    read_plan
    [[ -n "$PL_SUPPLY" && -n "$PL_G" && -n "$PL_HS" && -n "$PL_R" ]] || { notok "V1 oracle 给出了四个假设的取值" "plan: $(xv plan)"; return 1; }
    ok "V1 oracle 给出了四个假设的取值"
    sig="$(seal_of "$f")"
    cr assumption "$RUN" add --key beta --value 1 --basis "随手写的"
    check_eq "V1 假设的键不在四个之内是用法错误" 2 "$CR_RC"
    cr assumption "$RUN" add --key supply_12m --value abc --basis "随手写的"
    check_eq "V1 假设的值不是数是用法错误" 2 "$CR_RC"
    cr assumption "$RUN" add --key supply_12m --value 0 --basis "随手写的"
    check_eq "V1 12 个月后的流通量不大于 0 是用法错误" 2 "$CR_RC"
    cr assumption "$RUN" add --key holder_share --value 101 --basis "随手写的" --tier A
    check_eq "V1 分配比例超出 0 到 100 是用法错误" 2 "$CR_RC"
    cr assumption "$RUN" add --key discount_rate --value 0 --basis "随手写的"
    check_eq "V1 折现率不大于 0 是用法错误" 2 "$CR_RC"
    cr assumption "$RUN" add --key discount_rate --value 8
    check_eq "V1 假设缺依据是拒绝" 1 "$CR_RC"
    cr assumption "$RUN" add --key discount_rate --value 8 --basis "随手写的" --evidence nosuchkey
    check_eq "V1 假设引用不存在的事实是拒绝" 1 "$CR_RC"
    cr assumption "$RUN" add --key discount_rate --value 8 --basis "随手写的" --evidence c99
    check_eq "V1 假设引用不存在的主张是拒绝" 1 "$CR_RC"
    check_eq "V1 被拒的假设一行都没写" "$sig" "$(seal_of "$f")"
    assump supply_12m "$PL_SUPPLY" '按解锁时间表推到 12 个月后（夹具）' circ_supply
    assump revenue_growth "$PL_G" '按近一年的收入趋势（夹具）' c01
    assump holder_share "$PL_HS" '回购用掉全部收入（夹具）' fees_30d
    assump discount_rate "$PL_R" '没有依据的折现率（夹具）'
    check_eq "V1 四条假设的编号" "a01 a02 a03 a04" "$(jrows "$f" assumption | cut -f1 | paste -sd' ' -)"
    check_jrow "V1 a01 这一行照登记的样子入账" "$f" a01 "assumption${tab}-${tab}supply_12m=$PL_SUPPLY（依据：按解锁时间表推到 12 个月后（夹具））${tab}supply_12m${tab}$PL_SUPPLY${tab}-${tab}-${tab}circ_supply${tab}-${tab}circ_supply${tab}-"
    check_jrow "V1 a04 没有证据的假设标着待证据" "$f" a04 "assumption${tab}-${tab}discount_rate=$PL_R（依据：没有依据的折现率（夹具））${tab}discount_rate${tab}$PL_R${tab}-${tab}-${tab}[待证据]${tab}-${tab}-${tab}待证据"
    # scenarios: bear and base with a signpost, bull without
    scen bear '费用与收入都下滑两成' 0.8 0.8 b01
    scen base '延续当前的费用与收入' 1 1 b02
    scen bull '费用与收入各增长两成以上' 1.25 1.2 b03
    check_jrow "V1 b01 这一行照登记的样子入账" "$f" b01 "scenario${tab}-${tab}bear：费用与收入都下滑两成${tab}revenue,multiple${tab}0.8,0.8${tab}12 个月后${tab}-${tab}-${tab}-${tab}tvl${tab}-"
    sp_scen b01
    sp_scen b02
    check_jrow "V1 情景的路标挂在情景上" "$f" s02 "signpost${tab}b01${tab}-${tab}$OBS1${tab}$THR1${tab}$AT1${tab}-${tab}-${tab}-${tab}b01${tab}-"
    sig="$(seal_of "$f")"
    cr valuation "$RUN" --done
    check_eq "V1 没有重算、缺情景路标、缺裁定时闸门退出 3" 3 "$CR_RC"
    check_has "V1 登记改了没有重算时闸门要求先重算" "valuation $RUN" "$CR_OUT"
    check_re "V1 闸门点名缺路标的情景" 'b03.*路标|路标.*b03' "$CR_OUT"
    check_has "V1 闸门给出给情景登记路标的命令" "signpost $RUN add --scenario b03" "$CR_OUT"
    check_has "V1 两法相差两成五时闸门要裁定" "ruling $RUN add --follow" "$CR_OUT"
    check_eq "V1 闸门拒绝时账本不变" "$sig" "$(seal_of "$f")"
    check_eq "V1 闸门拒绝时阶段没有完成" "" "$(srow "$f" valuation)"
    sp_scen b03
    calc
    cr valuation "$RUN" --done
    check_eq "V1 路标补齐、仍没有裁定时闸门退出 3" 3 "$CR_RC"
    check_nore "V1 路标补齐后不再点名 b03" 'b03' "$CR_OUT"
    cr ruling "$RUN" add --follow 3 --reason "随手写的"
    check_eq "V1 裁定跟的不是第一法或第二法是用法错误" 2 "$CR_RC"
    cr ruling "$RUN" add --follow 1
    check_eq "V1 裁定缺原因是拒绝" 1 "$CR_RC"
    cr ruling "$RUN" add --follow 1 --reason '第二法把终点价值压在收入倍数上，没有计入费用端的现金流，偏乐观'
    check_eq "V1 登记裁定退出 0" 0 "$CR_RC"
    check_eq "V1 登记裁定打印编号" "r01" "$(last_line "$CR_OUT")"
    check_jrow "V1 r01 这一行照登记的样子入账" "$f" r01 "ruling${tab}-${tab}目标价跟第 1 法；另一法折价的原因：第二法把终点价值压在收入倍数上，没有计入费用端的现金流，偏乐观${tab}tp_method1,tp_method2${tab}1${tab}30d${tab}-${tab}-${tab}-${tab}tp_method1;tp_method2${tab}-"
    cr valuation "$RUN" --done
    check_eq "V1 登记改了没有重算时闸门退出 3" 3 "$CR_RC"
    check_has "V1 那时闸门要求先重算" "valuation $RUN" "$CR_OUT"
    calc
    cr valuation "$RUN" --done
    check_eq "V1 裁定登记并重算之后闸门退出 0" 0 "$CR_RC"
    check_has "V1 打印估值完成" "估值完成" "$CR_OUT"
    check_has "V1 完成时点名待证据的假设" "a04" "$CR_OUT"
    check_re "V1 完成时印出评级那一行" '^评级: ' "$CR_OUT"
    check_eq "V1 state 记着估值阶段完成" "done" "$(srow "$f" valuation)"
    check_val "V1 完成" "$f" "$WORK/exp_v1.tsv"
    check_num "V1 第一法目标价是夹具设计的 100" 100 "$(ff "$f" tp_method1 2)"
    check_num "V1 第二法目标价是夹具设计的 125" 125 "$(ff "$f" tp_method2 2)"
    check_num "V1 两法的分歧是两成五" 25 "$(ff "$f" tp_divergence 2)"
    check_num "V1 裁定跟第一法，目标价是 100" 100 "$(ff "$f" tp_target 2)"
    check_has "V1 目标价的备注写明跟的是谁" "r01" "$(ff "$f" tp_target 8)"
    check_has "V1 十倍的同业留在表里并标了离群" "离群: p03" "$(ff "$f" peer_median_mult_fees 8)"
    check_num "V1 中位「市值 / 年化费用」是其余两个同业里较大的那个" "$(perl -e 'my ($a, $b) = @ARGV; print $a > $b ? $a : $b' "$(ff "$f" p01_mult_fees 2)" "$(ff "$f" p02_mult_fees 2)")" "$(ff "$f" peer_median_mult_fees 2)"
    check_num "V1 中位数离均值很远（均值会被离群值拉动）" 0 "$(perl -e 'my ($x, @v) = @ARGV; my $m = 0; $m += $_ for @v; $m /= @v; print abs(($x - $m) / $m) > 0.5 ? 0 : 1' "$(ff "$f" peer_median_mult_fees 2)" "$(ff "$f" p01_mult_fees 2)" "$(ff "$f" p02_mult_fees 2)" "$(ff "$f" p03_mult_fees 2)")"
    # spread expectation computed independently here from booked per-peer fee multiples that entered the median
    # (non-n.d., note lacks 未进中位, peer not marked peer_excluded_<pid>=1): warn iff n>=2 and max/min > 10, else '-'.
    check_eq "V1 valuation_peer_spread 与入样费用倍数独立最大最小比一致" \
        "$(perl -e '
            my ($f) = @ARGV;
            open my $fh, "<", $f or die $!;
            my (%ex, @v);
            while (my $l = <$fh>) {
                chomp $l;
                my @c = split /\t/, $l, -1;
                $ex{$1} = 1 if $c[0] =~ /\Apeer_excluded_(p\d+)\z/ && ($c[1] // "") eq "1";
                push @v, [$1, 0 + $c[1], $c[7] // ""] if $c[0] =~ /\A(p\d+)_mult_fees\z/ && $c[1] ne "n.d.";
            }
            close $fh;
            my @s = sort { $a->[1] <=> $b->[1] } grep { !$ex{$_->[0]} && $_->[2] !~ /未进中位/ } @v;
            print (@s >= 2 && $s[0][1] > 0 && $s[-1][1] / $s[0][1] > 10 ? "warn" : "-");
        ' "$f/facts.tsv")" "$(ff "$f" valuation_peer_spread 2)"
    check_eq "V1 无 peer exclude 时 no_exclude_tp_method1 记 '-'（不显示对照、不占 n.d.）" "-" "$(ff "$f" no_exclude_tp_method1 2)"
    check_eq "V1 无 peer exclude 时 5 个 no_exclude_* 键全部在账本且都为 '-'" 5 \
        "$(awk -F'\t' '$1 ~ /^no_exclude_/ && $2 == "-" {n++} END {print n+0}' "$f/facts.tsv")"
    rating_check "V1" "$f"
    check_judgments4 "V1 完成" "$f"
    stop_check "V1"
    # once the stage is done no valuation command writes any more
    sig="$(seal_of "$f")"
    cr peer "$RUN" add --coingecko peerd --llama peer-d --basis "事后加的同业"
    check_eq "V1 估值完成后登记同业退出 3" 3 "$CR_RC"
    cr assumption "$RUN" add --key supply_12m --value "$PL_SUPPLY" --basis "事后改的" --evidence circ_supply
    check_eq "V1 估值完成后登记假设退出 3" 3 "$CR_RC"
    cr scenario "$RUN" add --name bear --text '事后改的' --revenue 0.9 --multiple 0.9 --facts tvl
    check_eq "V1 估值完成后登记情景退出 3" 3 "$CR_RC"
    cr ruling "$RUN" add --follow 2 --reason "事后改的"
    check_eq "V1 估值完成后登记裁定退出 3" 3 "$CR_RC"
    cr signpost "$RUN" add --scenario b01 --observe "$OBS2" --threshold "$THR2" --at "$AT2"
    check_eq "V1 估值完成后给情景登记路标退出 3" 3 "$CR_RC"
    cr valuation "$RUN" --window 30d
    check_eq "V1 估值完成后重算退出 3" 3 "$CR_RC"
    check_eq "V1 估值完成后账本没有被改写" "$sig" "$(seal_of "$f")"
    cr facts "$RUN"
    check_eq "V1 估值完成后 facts 仍退出 0" 0 "$CR_RC"
}

div_case() { # <scenario tag> <home name> <variant> <designed value of the second method>: the gate passes without a ruling; the target price is the lower method
    local tag="$1" f sig
    SCN="$tag"
    prep4 "$WORK/home/$2" ok ok || return 1
    f="$V_F"
    exp4 "$3" "$WORK/exp_$2.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    read_plan
    [[ -n "$PL_SUPPLY" && -n "$PL_G" && -n "$PL_HS" && -n "$PL_R" ]] || { notok "$SCN oracle 给出了四个假设的取值" "plan: $(xv plan)"; return 1; }
    ok "$SCN oracle 给出了四个假设的取值"
    four_assumptions
    three_scenarios
    calc
    sig="$(seal_of "$f")"
    cr valuation "$RUN" --done
    check_eq "$SCN 两法相差不到两成时不用裁定、闸门放行" 0 "$CR_RC"
    check_eq "$SCN 那时账本里没有裁定" 0 "$(jrows "$f" ruling | grep -c .)"
    check_val "$SCN" "$f" "$WORK/exp_$2.tsv"
    check_num "$SCN 第一法目标价是夹具设计的 100" 100 "$(ff "$f" tp_method1 2)"
    check_num "$SCN 第二法目标价是夹具设计的 $4" "$4" "$(ff "$f" tp_method2 2)"
    check_num "$SCN 没有裁定时目标价取两法中较低的 100" 100 "$(ff "$f" tp_target 2)"
    check_num "$SCN 两法的分歧是 $(( ${4%%.*} - 100 ))" "$(( ${4%%.*} - 100 ))" "$(ff "$f" tp_divergence 2)"
    rating_check "$SCN" "$f"
    check_judgments4 "$SCN" "$f"
    stop_check "$SCN"
}

band_case() { # <scenario tag> <home name> <percent of the base target price above the price> <expected band>: only method 1 has a result
    local tag="$1" f
    SCN="$tag"
    prep4 "$WORK/home/$2" ok ok || return 1
    f="$V_F"
    exp4 "band$3" "$WORK/exp_$2.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    read_plan
    [[ -n "$PL_SUPPLY" ]] || { notok "$SCN oracle 给出了 12 个月后的流通量" "plan: $(xv plan)"; return 1; }
    ok "$SCN oracle 给出了 12 个月后的流通量"
    assump supply_12m "$PL_SUPPLY" '按解锁时间表推到 12 个月后（夹具）' circ_supply
    three_scenarios
    calc
    cr valuation "$RUN" --done
    check_eq "$SCN 只有一法有结果、三情景各有路标时闸门放行" 0 "$CR_RC"
    check_eq "$SCN 第二法记 n.d." "n.d." "$(ff "$f" tp_method2 2)"
    check_re "$SCN 第二法的理由是源不可用并点名缺的假设" '^源不可用（缺：.*revenue_growth' "$(ff "$f" tp_method2 8)"
    check_val "$SCN" "$f" "$WORK/exp_$2.tsv"
    check_eq "$SCN 中性情景较现价高 $3%，目标空间是 $(( $3 - 100 ))%" "$(( $3 - 100 ))" "$(plain "$(ff "$f" upside_base 2)")"
    check_eq "$SCN 评级是$4" "$4" "$(xv rating)"
    rating_check "$SCN" "$f"
    check_num "$SCN 目标价跟唯一有结果的第一法" "$(ff "$f" tp_method1 2)" "$(ff "$f" tp_target 2)"
    stop_check "$SCN"
}

v5_no_fees() { # the asset has neither fees nor revenue: both methods are n.d., the gate passes, nothing is rated
    local home="$WORK/home/v5" f
    SCN=V5
    use_home4 "$home" ok short ok
    rm -f "$STUB_FX2/fees_hyperliquid.json" "$STUB_FX2/revenue_hyperliquid.json"
    REG_TXT="$WORK/reg_v5.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    to_thesis_done || return 0
    f="$home/$RUN"
    check_eq "V5 夹具里本资产没有费用" "n.d." "$(ff "$f" fees_30d 2)"
    peer_add peera peer-a p01
    peer_add peerb peer-b p02
    peer_add peerc peer-c p03
    calc
    exp4 nofee "$WORK/exp_v5.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_val "V5" "$f" "$WORK/exp_v5.tsv"
    check_re "V5 第一法的理由是源不可用" '^源不可用（缺：' "$(ff "$f" tp_method1 8)"
    three_scenarios
    calc
    cr valuation "$RUN" --done
    check_eq "V5 两法都源不可用时闸门照常放行" 0 "$CR_RC"
    check_has "V5 打印估值完成" "估值完成" "$CR_OUT"
    check_re "V5 完成时点名源不可用的项" '^源不可用: .*tp_method1' "$CR_OUT"
    check_eq "V5 评级写明无法评级" "无法评级（两法都没有结果）" "$(current_rating "$f" | cut -f4 | sed 's/；.*//')"
    rating_check "V5" "$f"
    check_eq "V5 三档情景的隐含目标价都是 n.d." "n.d. n.d. n.d." "$(ff "$f" tp_bear 2) $(ff "$f" tp_base 2) $(ff "$f" tp_bull 2)"
    check_judgments4 "V5" "$f"
    stop_check "V5"
}

v6_short_peer() { # a fourth peer with twenty days of fees and no revenue endpoint
    local f
    SCN=V6
    use_home4 "$WORK/home/v6" ok ok ok
    REG_TXT="$WORK/reg_v6.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    to_thesis_done || return 0
    f="$WORK/home/v6/$RUN"
    peer_add peera peer-a p01
    peer_add peerb peer-b p02
    peer_add peerc peer-c p03
    peer_add peerd peer-d p04
    calc
    exp4 none "$WORK/exp_v6.tsv" peera:peer-a peerb:peer-b peerc:peer-c peerd:peer-d
    check_val "V6" "$f" "$WORK/exp_v6.tsv"
    check_re "V6 历史不足的同业费用记 n.d. 加历史不足" '^历史不足' "$(ff "$f" p04_fees_30d 8)"
    check_re "V6 依赖它的倍数也是历史不足" '^历史不足' "$(ff "$f" p04_mult_fees 8)"
    check_re "V6 没有收入端点的同业收入记 n.d. 加检索范围内未发现" '^检索范围内未发现' "$(ff "$f" p04_revenue_30d 8)"
    check_eq "V6 中位「市值 / TVL」的样本是四个同业" "4" "$(xv sample_mult_tvl)"
    check_has "V6 那一行的备注写明四个同业" "同业 4 个" "$(ff "$f" peer_median_mult_tvl 8)"
}

v7_tamper() {
    local dir orig="$WORK/tamper4_orig"
    RUN="${V1_RUN:-}"
    dir="$WORK/home/v1/$RUN"
    if [[ -z "$V1_RUN" || ! -d "$dir" ]]; then notok "V7 改同业表一个字节后退出 12" "V1 left no finished run to tamper with"; return 0; fi
    SCN=V7
    use_home4 "$WORK/home/v1" ok ok ok
    if [[ ! -s "$dir/peers.tsv" ]]; then notok "V7 改同业表一个字节后退出 12" "missing or empty: $dir/peers.tsv"; return 0; fi
    cr facts "$RUN"; check_eq "V7 改之前 facts 退出 0" 0 "$CR_RC"
    cp -p "$dir/peers.tsv" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$dir/peers.tsv"
    cr valuation "$RUN" --window 30d
    check_eq "V7 改 peers.tsv 一个字节后 valuation 退出 12" 12 "$CR_RC"
    check_re "V7 改 peers.tsv 一个字节后 valuation 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr next "$RUN"
    check_eq "V7 改 peers.tsv 一个字节后 next 退出 12" 12 "$CR_RC"
    cr peer "$RUN" add --coingecko peerx --llama peer-x --basis "往被改过的账本里写"
    check_eq "V7 改 peers.tsv 一个字节后 peer 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$dir/peers.tsv"
    cr facts "$RUN"; check_eq "V7 恢复之后 facts 又退出 0" 0 "$CR_RC"
}

v8_rest() {
    local skill text out rc
    SCN=V8
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "V8 SKILL.md 写明了估值阶段怎么走" "missing: $skill"; else
        text="$(cat "$skill")"
        closure="$(closure_text "$skill")"
        check_re "V8 闭包写了登记同业的命令" 'crypto_research_ctl\.sh peer |`peer[` ]' "$closure"
        check_re "V8 闭包写了登记假设的命令" 'crypto_research_ctl\.sh assumption |`assumption[` ]' "$closure"
        check_re "V8 闭包写了登记情景的命令" 'crypto_research_ctl\.sh scenario |`scenario[` ]' "$closure"
        check_re "V8 闭包写了估值脚本部分与闸门的命令" 'crypto_research_ctl\.sh valuation |`valuation[` ]' "$closure"
        check_nore "V8 SKILL.md 阶段表里估值这一行不再是未实现" '^\|[^|]*估值[^|]*\|.*未实现' "$text"
        check_re "V8 SKILL.md 阶段表里仍有估值这一行" '^\|[^|]*估值' "$text"
        check_re "V8 闭包写了估值完成这个停点" '估值完成' "$closure"
        check_nore "V8 SKILL.md 不再把论点完成写成流水线的终点" '论点完成后停在' "$text"
        check_re "V8 SKILL.md 仍写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "V8 SKILL.md 仍写了联网冒烟命令" '冒烟' "$text"
        check_re "V8 SKILL.md 仍写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
    fi
    text="$(cat "$CR_ROOT/references/valuation.md" 2>/dev/null)"
    check_re "V8 references/valuation.md 写了同业怎么选" '同业' "$text"
    check_re "V8 references/valuation.md 写了假设与它的证据" '证据' "$text"
    check_re "V8 references/valuation.md 写了三档情景与路标" '情景.*路标|路标.*情景' "$text"
    check_re "V8 references/valuation.md 写了分歧与裁定" '裁定' "$text"
    text="$(cat "$CR_ROOT/references/thesis.md" 2>/dev/null)"
    check_re "V8 references/thesis.md 写了论点完成后 verify 不再改写" '论点阶段完成.*再跑 `verify` 退出 3' "$text"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "V8 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）"
    else
        notok "V8 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    cr version
    check_eq "V8 version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R4_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r4_valuation.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
build_kit4
if [[ "${1:-}" == --selftest ]]; then
    selftest4
else
    v1_main; V1_RUN="$RUN"
    div_case V2 v2 d11 110
    div_case V3 v3 d20 120
    band_case V4a v4a 120 买入
    band_case V4b v4b 115 增持
    band_case V4c v4c 105 增持
    band_case V4d v4d 95 中性
    band_case V4e v4e 94 减持
    v5_no_fees
    v6_short_peer
    v7_tamper
    v8_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
