#!/usr/bin/env bash
# tests/acceptance/r2_fundamentals.sh — the acceptance probe of roadmap stage R2 (基本面阶段).
#   bash tests/acceptance/r2_fundamentals.sh              run from any directory
#   bash tests/acceptance/r2_fundamentals.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 probe read-only: sourcing tests/acceptance/r1_pipeline.sh with CR_R1_LIB=1 gives the
# assertion helpers, the entry runners, the ledger readers and the market stage's fixture generator, fetch
# stub and oracle. On top of those this file carries a generator for the DefiLlama fundamentals endpoints
# (live shapes of 2026-12-08: /tvl/{slug} is a bare number; /summary/fees/{slug}?dataType=… is an object whose
# totalDataChart is a list of [unix seconds, value] points, one a day), a stub that answers them and hands
# every other URL to the R1 stub, and an oracle that sums the charts on its own. The provider's own
# aggregates (total30d, total1y) are deliberately wrong numbers in the fixtures: the pipeline sums the chart.
# Scenarios:
#   F1 happy path        after 行情完成 next gives fundamentals; without a slug exit 3; with --llama the
#                        script part books tvl, fees, revenue and non_circulating as the oracle expects and
#                        leaves the market stage's supply rows untouched; two claims get registered; the done
#                        gate refuses missing claim topics (no auto-write); next gives DONE or the
#                        command of a later stage (the thesis stage, added by R3)
#   F2 DefiLlama down    tvl, fees and revenue are n.d. + 源不可用, the slug is still registered, the gate
#                        lets the stage complete and names the items
#   F3 short history     fees_1y and revenue_1y are n.d. + 历史不足; the 30-day sums are booked
#   F4 wrong slug        /tvl/{slug} answers 404: exit 3, no slug registered
#   F5 gates             --done before the script part, a claim without a source, an unlock without a month,
#                        a tab in the text, an unknown topic: refused, nothing written
#   F6 tamper            one byte changed in claims.tsv: facts exits 12 + LEDGER TAMPER
#   F7 rest              the BTC price rows R1's probe left unpinned, SKILL.md, the smoke record
shopt -s nullglob
export LC_ALL=C
# CR_R1_LIB=1 makes the R1 probe define its functions and stop before its own scenarios
# shellcheck source=r1_pipeline.sh
CR_R1_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r1_pipeline.sh"
unset CR_R1_LIB

# ---------------------------------------------------------------- this stage's own readers

R2_KEYS="tvl fees_30d fees_1y revenue_30d revenue_1y non_circulating"
TOPICS="inflation unlocks value_capture"

crow() { awk -F'\t' -v t="$2" -v c="$3" '$2 == t { print $c; exit }' "$1/claims.tsv" 2>/dev/null; } # <run dir> <topic> <column>
crows() { awk -F'\t' -v t="$2" '$2 == t' "$1/claims.tsv" 2>/dev/null; }                            # <run dir> <topic>
nclaims() { awk -F'\t' 'END { print NR + 0 }' "$1/claims.tsv" 2>/dev/null; }                        # <run dir>
tcol3() { awk -F'\t' -v k="$2" '$1 == k { print $3; exit }' "$1" 2>/dev/null; }                      # <tsv> <key>
supply_rows() { awk -F'\t' '$1 ~ /^(circ_supply|total_supply|max_supply)$/ { print }' "$1/facts.tsv" 2>/dev/null; }
oracle2() { # <fundamentals variant> [output file]: this stage's expectations as "key<TAB>value" lines
    local out="${2:-"$WORK/exp2.tsv"}"
    perl "$WORK/oracle2.pl" "$WORK/fx2/$1" "$WORK/fx/${3:-ok}" "$out" 2>&1 && cat "$out"
}

check_facts2() { # <tag> <run dir> <expected>: the six rows of this stage, each with source, endpoint and timestamps
    local tag="$1" dir="$2" exp="$3" k want got bad
    bad="$(awk -F'\t' -v re="^($(alt "$R2_KEYS"))\$" -v ts="^$TS_RE\$" '$1 ~ re && (NF != 8 || $4 == "" || $5 == "" || $6 !~ ts || $7 !~ ts) { print $1 }' "$dir/facts.tsv" 2>/dev/null | paste -sd, -)"
    check_eq "$tag 本阶段的每行八列，带来源、端点、as_of 与 fetched_at" "" "$bad"
    bad="$(awk -F'\t' '$1 == "non_circulating" && $2 != "n.d." && ($4 != "测算" || $5 != "-") { print $1 }' "$dir/facts.tsv" 2>/dev/null | paste -sd, -)"
    check_eq "$tag non_circulating 是测算行" "" "$bad"
    bad="$(awk -F'\t' -v re="^(tvl|fees_30d|fees_1y|revenue_30d|revenue_1y)\$" '$1 ~ re && $2 != "n.d." && ($4 == "测算" || $5 == "-") { print $1 }' "$dir/facts.tsv" 2>/dev/null | paste -sd, -)"
    check_eq "$tag 取数行的来源是数据提供方，端点不是占位" "" "$bad"
    bad="$(awk -F'\t' '$2 != "n.d." && $3 != "USD" && $3 != "枚" { print $1 ":" $3 }' "$dir/facts.tsv" 2>/dev/null | awk -F: -v re="^($(alt "$R2_KEYS"))" '$1 ~ re' | paste -sd, -)"
    check_eq "$tag 本阶段的行单位是 USD 或枚" "" "$bad"
    for k in $R2_KEYS; do
        want="$(printf '%s\n' "$exp" | awk -F'\t' -v k="$k" '$1 == k { print $2; exit }')"
        if [[ -z "$want" ]]; then notok "$tag facts[$k] 有期望值" "the oracle gave none"; continue; fi
        got="$(ff "$dir" "$k" 2)"
        if [[ -z "$got" ]]; then notok "$tag facts 有 $k 这一行" "want: $want" "got:  no row"; continue; fi
        if [[ "$want" == "n.d." ]]; then
            check_eq "$tag facts[$k] 是 n.d." "n.d." "$got"
            check_re "$tag facts[$k] 的 note 写着理由" '源不可用|检索范围内未发现|历史不足' "$(ff "$dir" "$k" 8)"
        elif [[ "$k" == "tvl" || "$k" == "non_circulating" ]]; then
            check_exact "$tag facts[$k] = $want" "$want" "$got"
        else
            check_num "$tag facts[$k] = $want" "$want" "$got"
        fi
    done
}

check_claims() { # <tag> <run dir>: six columns, unique cNN ids, known topics
    local tag="$1" f="$2/claims.tsv" bad
    if [[ ! -s "$f" ]]; then notok "$tag claims.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag claims.tsv 有行"
    check_eq "$tag claims.tsv 每行六列" "" "$(awk -F'\t' 'NF != 6 { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag claims.tsv 的编号是 c 加两位数字" "" "$(awk -F'\t' '$1 !~ /^c[0-9][0-9]$/ { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag claims.tsv 的编号不重复" "" "$(awk -F'\t' '{ n[$1]++ } END { for (k in n) if (n[k] > 1) print k }' "$f" | sort | paste -sd, -)"
    check_eq "$tag claims.tsv 的主题只有三个" "" "$(awk -F'\t' -v re="^($(alt "$TOPICS"))\$" '$2 !~ re { print $2 }' "$f" | paste -sd, -)"
}

check_coverage() { # <tag> <run dir>: every item of docs/design/pipeline.md §5 is a facts row or a claims row
    local tag="$1" dir="$2" t k n miss=""
    for k in circ_supply total_supply max_supply tvl fees_30d revenue_30d non_circulating; do
        [[ -n "$(ff "$dir" "$k" 2)" ]] || miss="$miss $k"
    done
    for t in $TOPICS; do
        n="$(nclaims "$dir")"; n="${n:-0}"
        [[ "$n" -gt 0 && -n "$(crows "$dir" "$t")" ]] || miss="$miss claims:$t"
    done
    check_eq "$tag 第 5 节的每一项都有事实行或主张行" "" "$miss"
}

use_home2() { # <home> <market variant> <fundamentals variant> [endpoints that are down]: the R1 home plus this stage's fixtures
    use_home "$1" "$2" "${4:-}"
    export STUB_FX2="$WORK/fx2/$3"
    perl "$WORK/gen2.pl" "$STUB_FX2" "$3" || { echo "cannot run: the fixture generator failed for the $3 variant" >&2; exit 2; }
    export CRYPTO_RESEARCH_FETCH="bash $WORK/stub2.sh"
}

to_market_done() { # after do_init: follows next through the scope and market stages; exit 1 when one of them failed.
                  # After scope, next may also offer fundamentals in parallel — this helper only runs market.
    local market_line
    do_next
    check_re "$SCN next 的第一条指令进范围阶段" '^NEXT: .* scope ' "$NEXT_LAST"
    do_cmd
    if [[ "$CMD_RC" -ne 0 ]]; then notok "$SCN 范围阶段退出 0" "got:  exit $CMD_RC"; excerpt "$CMD_OUT"; return 1; fi
    ok "$SCN 范围阶段退出 0"
    do_next
    market_line="$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1)"
    check_re "$SCN next 在范围后给出行情（可与基本面并行）" '^NEXT: .* market ' "$market_line"
    check_re "$SCN next 在范围后同时给出基本面脚本" '^NEXT: .* fundamentals ' \
        "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* fundamentals ' | head -n 1)"
    CMD_OUT="$( cd "$CR_ROOT" && eval "${market_line#NEXT:}" 2>&1 )"; CMD_RC=$?
    if [[ "$CMD_RC" -ne 0 ]]; then notok "$SCN 行情阶段退出 0" "got:  exit $CMD_RC"; excerpt "$CMD_OUT"; return 1; fi
    ok "$SCN 行情阶段退出 0"
}

# ---------------------------------------------------------------- this stage's own machinery

build_kit2() { # the fundamentals fixture generator, the oracle and the fetch stub, next to the R1 kit
    cat > "$WORK/gen2.pl" <<'PERL_GEN2'
#!/usr/bin/perl
# gen2.pl <out dir> <variant> — the DefiLlama fundamentals responses of one scenario (ok | short), shaped like
# the live endpoints of 2026-12-08. Run by tests/acceptance/r2_fundamentals.sh, never by scripts/.
use strict; use warnings; use JSON::PP; use Time::Local; use File::Path qw(make_path);

my ($dir, $v) = @ARGV;
make_path($dir) unless -d $dir;
die "gen2: $dir: $!\n" unless -d $dir;
my %days = (ok => 400, short => 200);
die "gen2: unknown variant $v\n" unless exists $days{$v};
my ($slug, $tvl) = ('hyperliquid', 735_421_096.75);
my $DAY = 86_400;
my $d_last = timegm(0, 0, 0, 7, 11, 2026); # the last completed UTC day
my $n = $days{$v};
# Every point differs from its neighbours, so a window that is off by one point changes every sum.
my @fees = map { 1_000_000 + 1_000 * (($_ * 37) % 101) } 0 .. $n - 1;
my @rev = map { 640_000 + 700 * (($_ * 53) % 97) } 0 .. $n - 1;

sub put {
    my ($name, $doc) = @_;
    open my $h, '>', "$dir/$name" or die "gen2: $name: $!\n";
    print {$h} $doc;
    close $h or die "gen2: $name: $!\n";
}
put("tvl_$slug.json", "$tvl\n");
for my $k (['fees', \@fees], ['revenue', \@rev]) {
    my $chart = [map { [$d_last - ($n - 1 - $_) * $DAY, $k->[1][$_]] } 0 .. $n - 1];
    # The provider's own aggregates are deliberately wrong: the pipeline sums the chart itself.
    put("$k->[0]_$slug.json", JSON::PP->new->canonical->encode(
        {slug => $slug, name => 'Hyperliquid', total24h => $k->[1][-1], total30d => 1, total1y => 2, totalDataChart => $chart}) . "\n");
}
PERL_GEN2
    cat > "$WORK/oracle2.pl" <<'PERL_ORACLE2'
#!/usr/bin/perl
# oracle2.pl <fundamentals fixture dir> <market fixture dir> <expectations out> — the expected value of every
# row the fundamentals stage books, computed here from the fixture files alone and sharing no code with scripts/.
# Expectations are "key<TAB>value" a line; a window that does not fit is n.d.
use strict; use warnings; use JSON::PP;

my ($dir, $dir1, $exp_f) = @ARGV;
die "usage: oracle2.pl <fundamentals fixture dir> <market fixture dir> <expectations out>\n" unless $exp_f;
sub load {
    open my $h, '<', "$dir/$_[0]" or die "oracle2: cannot read $_[0]\n";
    local $/;
    return JSON::PP->new->decode(<$h>);
}
sub sum { my $t = 0; $t += $_ for @_; return $t }

my $slug = 'hyperliquid';
my %e;
$e{tvl} = load("tvl_$slug.json") + 0;
for my $name (qw(fees revenue)) {
    my @v = map { $_->[1] + 0 } @{load("${name}_$slug.json")->{totalDataChart}};
    $e{"${name}_30d"} = @v >= 30 ? sum(@v[-30 .. -1]) : 'n.d.';
    $e{"${name}_1y"} = @v >= 365 ? sum(@v[-365 .. -1]) : 'n.d.';
}
{
    open my $h, '<', "$dir1/coin_hyperliquid.json" or die "oracle2: cannot read coin_hyperliquid.json\n";
    local $/;
    my $md = JSON::PP->new->decode(<$h>)->{market_data};
    $e{non_circulating} = $md->{total_supply} - $md->{circulating_supply};
}
open my $o, '>', $exp_f or die "oracle2: $exp_f: $!\n";
print {$o} "$_\t$e{$_}\n" for sort keys %e;
close $o or die "oracle2: $exp_f: $!\n";
PERL_ORACLE2
    cat > "$WORK/stub2.sh" <<STUB2
#!/usr/bin/env bash
# R2 fetch stub: <url> <outfile>. Answers the DefiLlama fundamentals endpoints from \$STUB_FX2 (a slug or a
# dataType without a fixture is 404) and hands every other URL to the R1 stub. \$STUB_FAIL token apillama takes
# api.llama.fi down (no response); the R1 tokens keep their meaning through the R1 stub.
set -u
url="\$1"; out="\$2"
case " \${STUB_FAIL:-} " in *" apillama "*) case "\$url" in *://api.llama.fi/*) echo "stub2: api.llama.fi is down (\$url)" >&2; exit 1 ;; esac ;; esac
rest="\${url#*://}"; host="\${rest%%/*}"; rest="\${rest#*/}"
q=""; case "\$rest" in *\\?*) q="\${rest#*\\?}"; rest="\${rest%%\\?*}" ;; esac
path="/\$rest"
if [[ "\$host" == api.llama.fi ]]; then
    f=""
    case "\$path" in
        /tvl/*) f="\$STUB_FX2/tvl_\${path#/tvl/}.json" ;;
        /summary/fees/*)
            slug="\${path#/summary/fees/}"
            case "\$q" in dataType=dailyFees) f="\$STUB_FX2/fees_\$slug.json" ;; dataType=dailyRevenue) f="\$STUB_FX2/revenue_\$slug.json" ;; dataType=dailyHoldersRevenue) f="\$STUB_FX2/holders_revenue_\$slug.json" ;; esac ;;
    esac
    if [[ -n "\$f" && -f "\$f" ]]; then printf '%s\\n' 200; cat "\$f" > "\$out"; exit 0; fi
    printf '%s\\n' 404
    printf '%s' '{"error":"the stub has no fixture for this URL"}' > "\$out"
    exit 0
fi
exec bash "$WORK/stub.sh" "\$url" "\$out"
STUB2
}

selftest2() { # this stage's own machinery must be right before its red can mean anything
    local v out rc n exp="$WORK/selftest2.tsv" url body="$WORK/stub2_body.json"
    export STUB_FX2="$WORK/fx2/ok"
    for v in ok short; do
        out="$(perl "$WORK/gen2.pl" "$WORK/fx2/$v" "$v" 2>&1 )"; rc=$?
        check_eq "自检：基本面夹具生成器写出 $v 这一组" 0 "$rc"
        n="$(ls "$WORK/fx2/$v" 2>/dev/null | wc -l | tr -d ' ')"
        check_eq "自检：$v 这一组有 3 个响应文件" 3 "$n"
    done
    check_eq "自检：ok 这一组有 400 个日点" 400 "$(perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->decode(<STDIN>); print scalar @{$d->{totalDataChart}}' < "$STUB_FX2/fees_hyperliquid.json" 2>/dev/null)"
    check_eq "自检：short 这一组有 200 个日点" 200 "$(perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->decode(<STDIN>); print scalar @{$d->{totalDataChart}}' < "$WORK/fx2/short/fees_hyperliquid.json" 2>/dev/null)"
    export STUB_FAIL="" STUB_FX="$WORK/fx/ok"
    perl "$WORK/gen.pl" "$WORK/fx/ok" ok
    for url in 'https://api.llama.fi/tvl/hyperliquid' \
               'https://api.llama.fi/summary/fees/hyperliquid?dataType=dailyFees' \
               'https://api.llama.fi/summary/fees/hyperliquid?dataType=dailyRevenue'; do
        out="$(bash "$WORK/stub2.sh" "$url" "$body" 2>/dev/null )"; rc=$?
        check_eq "自检：取数桩对基本面的端点有响应" "0 200" "$rc $(printf '%s\n' "$out" | head -n 1)"
        check_re "自检：响应体不是空的" '[A-Za-z0-9]' "$(cat "$body" 2>/dev/null)"
    done
    out="$(bash "$WORK/stub2.sh" 'https://api.llama.fi/tvl/hyperliquid' "$body" 2>/dev/null )"; rc=$?
    check_eq "自检：TVL 端点有响应" "0 200" "$rc $(printf '%s\n' "$out" | head -n 1)"
    check_exact "自检：TVL 的响应是夹具里的那个数" 735421096.75 "$(cat "$body" 2>/dev/null)"
    out="$(bash "$WORK/stub2.sh" 'https://api.coingecko.com/api/v3/search?query=hype' "$body" 2>/dev/null )"; rc=$?
    check_eq "自检：其他地址交给 R1 的取数桩" "0 200" "$rc $(printf '%s\n' "$out" | head -n 1)"
    check_re "自检：交给 R1 取数桩的响应是 R1 的夹具" 'hyperliquid' "$(cat "$body" 2>/dev/null)"
    for url in 'https://api.llama.fi/tvl/nosuch' 'https://api.llama.fi/summary/fees/hyperliquid?dataType=dailyOther' 'https://api.llama.fi/nothing'; do
        out="$(bash "$WORK/stub2.sh" "$url" "$body" 2>/dev/null )"; rc=$?
        check_eq "自检：没有夹具的 DefiLlama 地址回 404" "0 404" "$rc $(printf '%s\n' "$out" | head -n 1)"
    done
    out="$(STUB_FAIL="apillama" bash "$WORK/stub2.sh" 'https://api.llama.fi/tvl/hyperliquid' "$body" 2>/dev/null )"; rc=$?
    check_nore "自检：apillama 报故障时基本面端点没有响应（退出非 0）" '^0$' "$rc"
    out="$(STUB_FAIL="apillama" bash "$WORK/stub2.sh" 'https://api.coingecko.com/api/v3/search?query=hype' "$body" 2>/dev/null )"; rc=$?
    check_eq "自检：apillama 报故障不影响别的地址" "0 200" "$rc $(printf '%s\n' "$out" | head -n 1)"
    check_eq "自检：oracle2 对 ok 跑得通" 0 "$(oracle2 ok "$exp" >/dev/null; echo $?)"
    sx() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$exp" 2>/dev/null; }
    check_exact "自检：oracle2 的 tvl 是夹具里的那个数" 735421096.75 "$(sx tvl)"
    check_exact "自检：oracle2 的 non_circulating 是总量减流通量" 666130000 "$(sx non_circulating)"
    # an independent second computation of the two sums, straight from the chart
    for name in fees revenue; do
        check_num "自检：oracle2 的 ${name}_30d 等于逐日序列末尾 30 个点之和" \
            "$(perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->decode(<STDIN>); my $t = 0; $t += $_->[1] for @{$d->{totalDataChart}}[-30 .. -1]; printf "%.10g", $t' < "$WORK/fx2/ok/${name}_hyperliquid.json")" "$(sx ${name}_30d)"
        check_num "自检：oracle2 的 ${name}_1y 等于逐日序列末尾 365 个点之和" \
            "$(perl -MJSON::PP -e 'local $/; my $d = JSON::PP->new->decode(<STDIN>); my $t = 0; $t += $_->[1] for @{$d->{totalDataChart}}[-365 .. -1]; printf "%.10g", $t' < "$WORK/fx2/ok/${name}_hyperliquid.json")" "$(sx ${name}_1y)"
    done
    check_nore "自检：ok 这一组没有 n.d." 'n\.d\.' "$(cat "$exp")"
    check_eq "自检：oracle2 对 short 跑得通" 0 "$(oracle2 short "$WORK/selftest2_short.tsv" >/dev/null; echo $?)"
    ss() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$WORK/selftest2_short.tsv" 2>/dev/null; }
    for k in fees_1y revenue_1y; do check_eq "自检：short 这一组窗口不够的 $k 是 n.d." "n.d." "$(ss "$k")"; done
    for k in fees_30d revenue_30d; do check_nore "自检：short 这一组窗口够的 $k 是数值" 'n\.d\.' "$(ss "$k")"; done
}

# ---------------------------------------------------------------- scenarios

f1_happy_path() {
    local home="$WORK/home/f1" f exp r_circ r_total r_max
    SCN=F1
    use_home2 "$home" ok ok
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_market_done || return 0
    f="$home/$RUN"
    exp="$(oracle ok)"
    check_facts "F1 行情" "$f" "$exp"
    check_series "F1 行情" "$f"
    check_exact "F1 facts[btc_price_binance] = 夹具里 Binance 的 BTC 价" 97123.45 "$(ff "$f" btc_price_binance 2)"
    check_exact "F1 facts[btc_price_coingecko] = 夹具里 CoinGecko 的 BTC 价" 97100.12 "$(ff "$f" btc_price_coingecko 2)"
    check_exact "F1 facts[btc_price_llama] = 夹具里 DefiLlama 的 BTC 价" 97110 "$(ff "$f" btc_price_llama 2)"
    check_eq "F1 btc_price_binance 的来源是 Binance" "Binance" "$(ff "$f" btc_price_binance 4)"
    check_eq "F1 btc_price_coingecko 的来源是 CoinGecko" "CoinGecko" "$(ff "$f" btc_price_coingecko 4)"
    check_eq "F1 btc_price_llama 的来源是 DefiLlama" "DefiLlama" "$(ff "$f" btc_price_llama 4)"
    r_circ="$(supply_rows "$f" | sed -n 1p)"; r_total="$(supply_rows "$f" | sed -n 2p)"; r_max="$(supply_rows "$f" | sed -n 3p)"
    check_eq "F1 行情之后账本里有流通量、总量、上限三行" 3 "$(supply_rows "$f" | grep -c .)"
    do_next
    check_re "F1 行情完成后 next 给基本面阶段" '^NEXT: .* fundamentals ' "$NEXT_LAST"
    do_cmd; check_eq "F1 还没有协议标识时 fundamentals 退出 3" 3 "$CMD_RC"
    check_re "F1 退出 3 时说明怎么给协议标识" '--llama' "$CMD_OUT"
    check_eq "F1 被拒后 scope 里没有协议标识" "" "$(tcol "$f/scope.tsv" llama_slug)"
    check_eq "F1 被拒后没有 TVL 行" "" "$(ff "$f" tvl 2)"
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama.com/protocol/hyperliquid 的地址栏"
    check_eq "F1 给了协议标识之后脚本部分退出 0" 0 "$CR_RC"
    check_eq "F1 scope 里登记了协议标识" "hyperliquid" "$(tcol "$f/scope.tsv" llama_slug)"
    check_re "F1 协议标识带依据" 'defillama' "$(tcol3 "$f/scope.tsv" llama_slug)"
    export CR_SCOPE_EXTRA_KEYS=llama_slug # a key this stage adds to scope.tsv; R1's check_scope reads it
    check_scope "F1" "$f"
    unset CR_SCOPE_EXTRA_KEYS
    check_facts2 "F1" "$f" "$(oracle2 ok)"
    check_eq "F1 流通量那一行原样沿用行情阶段的" "$r_circ" "$(supply_rows "$f" | sed -n 1p)"
    check_eq "F1 总量那一行原样沿用行情阶段的" "$r_total" "$(supply_rows "$f" | sed -n 2p)"
    check_eq "F1 上限那一行原样沿用行情阶段的" "$r_max" "$(supply_rows "$f" | sed -n 3p)"
    check_re "F1 non_circulating 的 note 写了两边的值" '333870000.*1000000000|1000000000.*333870000' "$(ff "$f" non_circulating 8)"
    cr claim "$RUN" add --topic inflation --text "年化排放约 2.7%，2025 年下半年起逐月递减" --source "https://docs.example/hyperliquid/tokenomics"
    check_eq "F1 登记一条通胀主张退出 0" 0 "$CR_RC"
    check_re "F1 登记成功打印编号" 'c0[0-9]' "$CR_OUT"
    cr claim "$RUN" add --topic unlocks --text "2027 年 1 月解锁 860 万枚，属于团队份额" --source "https://blog.example/unlock-2027-01" --date 2027-01
    check_eq "F1 登记一条解锁主张退出 0" 0 "$CR_RC"
    cr claim "$RUN" add --topic value_capture --text "回购开关存在，2026 年未开启" --source "https://docs.example/buyback"
    check_eq "F1 登记一条价值捕获主张退出 0" 0 "$CR_RC"
    cr claim "$RUN" list
    check_eq "F1 claim list 退出 0" 0 "$CR_RC"
    check_re "F1 claim list 列出了登记的主张" '年化排放' "$CR_OUT"
    check_claims "F1 登记" "$f"
    check_eq "F1 登记的主张核验状态是未核验" "未核验" "$(crow "$f" inflation 6)"
    check_eq "F1 解锁主张带着月份" "2027-01" "$(crow "$f" unlocks 5)"
    check_re "F1 主张带着来源" 'https://' "$(crow "$f" unlocks 4)"
    do_next
    check_re "F1 脚本部分做完后 next 给完成闸门" '^NEXT: .* fundamentals .* --done' "$NEXT_LAST"
    do_cmd; check_eq "F1 完成闸门退出 0" 0 "$CMD_RC"
    check_re "F1 打印基本面完成" '基本面完成' "$CMD_OUT"
    check_claims "F1 完成" "$f"
    check_eq "F1 价值捕获主张仍在账本" "回购开关存在，2026 年未开启" "$(crow "$f" value_capture 3)"
    check_eq "F1 已登记的主张没有被闸门改写" "未核验" "$(crow "$f" inflation 6)"
    check_coverage "F1" "$f"
    do_next
    check_re "F1 之后 next 给 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$NEXT_LAST"
    cr facts "$RUN"
    check_eq "F1 facts 仍退出 0" 0 "$CR_RC"
    bad="$(for k in $R2_KEYS; do printf '%s\n' "$CR_OUT" | grep -q -- "$k" || printf '%s ' "$k"; done)"
    check_eq "F1 facts 的输出列出了本阶段的数据项" "" "$bad"
    cr next "$RUN"
    check_eq "F1 next 仍退出 0" 0 "$CR_RC"
}

f2_llama_down() {
    local home="$WORK/home/f2" f
    SCN=F2
    use_home2 "$home" ok ok "apillama"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_market_done || return 0
    f="$home/$RUN"
    do_next; do_cmd
    check_re "F2 没给协议标识时同样退出 3" '^3$' "$CMD_RC"
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama 上的协议页"
    check_eq "F2 DefiLlama 没有响应时脚本部分仍退出 0" 0 "$CR_RC"
    check_eq "F2 DefiLlama 没有响应时协议标识照常登记" "hyperliquid" "$(tcol "$f/scope.tsv" llama_slug)"
    check_eq "F2 TVL 记 n.d." "n.d." "$(ff "$f" tvl 2)"
    check_re "F2 TVL 的理由是源不可用" '源不可用' "$(ff "$f" tvl 8)"
    check_eq "F2 费用记 n.d." "n.d." "$(ff "$f" fees_30d 2)"
    check_eq "F2 收入记 n.d." "n.d." "$(ff "$f" revenue_30d 2)"
    check_re "F2 费用的理由是源不可用" '源不可用' "$(ff "$f" fees_30d 8)"
    check_exact "F2 DefiLlama 没有响应时差额照常算出" 666130000 "$(ff "$f" non_circulating 2)"
    do_next; do_cmd
    check_eq "F2 一条主张都没登记时完成闸门拒绝" 3 "$CMD_RC"
    check_re "F2 拒绝点名缺主张" '基本面主题还缺主张' "$CMD_OUT"
    for t in $TOPICS; do
        cr claim "$RUN" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/$t"
        check_eq "F2 登记 $t 主张退出 0" 0 "$CR_RC"
    done
    do_next; do_cmd
    check_eq "F2 补主张后完成闸门放行" 0 "$CMD_RC"
    check_re "F2 完成时点名源不可用的项" 'tvl' "$CMD_OUT"
    check_re "F2 完成时写明源不可用" '源不可用' "$CMD_OUT"
    check_claims "F2" "$f"
    check_coverage "F2" "$f"
    check_re "F2 DefiLlama 不可用时闸门照样打印基本面完成" '基本面完成' "$CMD_OUT"
    do_next
    check_re "F2 DefiLlama 不可用也走到 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$NEXT_LAST"
}

f3_short_history() {
    local home="$WORK/home/f3" f
    SCN=F3
    use_home2 "$home" ok short
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_market_done || return 0
    f="$home/$RUN"
    do_next; do_cmd
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama 上的协议页"
    check_eq "F3 历史不够长时脚本部分退出 0" 0 "$CR_RC"
    check_facts2 "F3" "$f" "$(oracle2 short)"
    check_re "F3 费用一年的理由写明现有与需要的天数" '历史不足（现有 200 天，需要 365 天）' "$(ff "$f" fees_1y 8)"
    check_re "F3 收入一年的理由写明现有与需要的天数" '历史不足（现有 200 天，需要 365 天）' "$(ff "$f" revenue_1y 8)"
    for t in $TOPICS; do
        cr claim "$RUN" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/f3-$t"
    done
    do_next; do_cmd
    check_eq "F3 历史不够长时完成闸门照常放行" 0 "$CMD_RC"
    check_re "F3 历史不够长时闸门照样打印基本面完成" '基本面完成' "$CMD_OUT"
    do_next
    check_re "F3 历史不够长也走到 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$NEXT_LAST"
}

f4_wrong_slug() {
    local home="$WORK/home/f4" f
    SCN=F4
    use_home2 "$home" ok ok
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_market_done || return 0
    f="$home/$RUN"
    cr fundamentals "$RUN" --llama nosuchprotocol --basis "随手写的"
    check_eq "F4 协议标识没有对应的 TVL 时退出 3" 3 "$CR_RC"
    check_re "F4 退出 3 时点出这个标识" 'nosuchprotocol' "$CR_OUT"
    check_eq "F4 标识不对时不登记" "" "$(tcol "$f/scope.tsv" llama_slug)"
    check_eq "F4 标识不对时没有 TVL 行" "" "$(ff "$f" tvl 2)"
    do_next
    check_re "F4 被拒后 next 仍给基本面的脚本部分" '^NEXT: .* fundamentals ' "$NEXT_LAST"
}

f5_gates() {
    local home="$WORK/home/f5" f
    SCN=F5
    use_home2 "$home" ok ok
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_market_done || return 0
    f="$home/$RUN"
    cr fundamentals "$RUN" --done
    check_eq "F5 脚本部分还没做就 --done 退出 3" 3 "$CR_RC"
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama 上的协议页"
    check_eq "F5 脚本部分退出 0" 0 "$CR_RC"
    cr claim "$RUN" add --topic inflation --text "没有来源的主张"
    check_eq "F5 缺来源的主张退出 1" 1 "$CR_RC"
    cr claim "$RUN" add --topic unlocks --text "没有月份的解锁" --source "https://docs.example/x"
    check_eq "F5 缺月份的解锁主张退出 1" 1 "$CR_RC"
    cr claim "$RUN" add --topic inflation --text "$(printf 'a\tb')" --source "https://docs.example/x"
    check_eq "F5 带制表符的主张退出 1" 1 "$CR_RC"
    cr claim "$RUN" add --topic inflation --text "" --source "https://docs.example/x"
    check_eq "F5 空主张退出 1" 1 "$CR_RC"
    cr claim "$RUN" add --topic rumour --text "主题不在三个之内" --source "https://docs.example/x"
    check_eq "F5 主题不在三个之内退出 2" 2 "$CR_RC"
    check_eq "F5 被拒的主张一行都没写" 0 "$(nclaims "$f")"
    cr claim "$RUN" add --topic value_capture --text "回购开关存在，2026 年未开启" --source "https://docs.example/x" --date 2026-11-30
    check_eq "F5 合规的主张退出 0" 0 "$CR_RC"
    check_eq "F5 合规的主张写进账本" 1 "$(nclaims "$f")"
    cr claim "$RUN" add --topic value_capture --text "合法质押有奖励" --source "https://docs.example/y"
    check_eq "F5 同一主题可以登记第二条" 0 "$CR_RC"
    do_next; do_cmd
    check_eq "F5 缺通胀/解锁主张时完成闸门拒绝" 3 "$CMD_RC"
    check_re "F5 拒绝点名缺主张" '基本面主题还缺主张' "$CMD_OUT"
    cr claim "$RUN" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/inf"
    cr claim "$RUN" add --topic unlocks --text "2027 年 1 月解锁 860 万枚" --source "https://docs.example/un" --date 2027-01
    do_next; do_cmd
    check_eq "F5 三主题齐后完成闸门退出 0" 0 "$CMD_RC"
    check_claims "F5" "$f"
    check_eq "F5 价值捕获仍是两条主张" 2 "$(crows "$f" value_capture | grep -c .)"
    check_eq "F5 通胀主题一条主张" 1 "$(crows "$f" inflation | grep -c .)"
}

f6_tamper() {
    local dir f orig="$WORK/tamper2_orig"
    RUN="${F1_RUN:-}"
    dir="$WORK/home/f1/$RUN"
    if [[ -z "$F1_RUN" || ! -d "$dir" ]]; then notok "F6 改主张表一个字节后退出 12" "F1 left no finished run to tamper with"; return 0; fi
    use_home2 "$WORK/home/f1" ok ok
    f="$dir/claims.tsv"
    if [[ ! -s "$f" ]]; then notok "F6 改主张表一个字节后退出 12" "missing or empty: $f"; return 0; fi
    cr facts "$RUN"; check_eq "F6 改之前 facts 退出 0" 0 "$CR_RC"
    cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$f"
    cr facts "$RUN"
    check_eq "F6 改 claims.tsv 一个字节后 facts 退出 12" 12 "$CR_RC"
    check_re "F6 改 claims.tsv 一个字节后 facts 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr claim "$RUN" add --topic inflation --text "往被改过的账本里写" --source "https://docs.example/z"
    check_eq "F6 改 claims.tsv 一个字节后写操作 claim 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    cr facts "$RUN"; check_eq "F6 恢复之后 facts 又退出 0" 0 "$CR_RC"
}

f7_rest() {
    local skill text ds sec out rc
    SCN=F7
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "F7 SKILL.md 写明了基本面阶段怎么走" "missing: $skill"; else
        text="$(cat "$skill")"
        closure="$(closure_text "$skill")"
        check_re "F7 闭包写了基本面的脚本命令" 'crypto_research_ctl\.sh fundamentals |`fundamentals[` ]' "$closure"
        check_re "F7 闭包写了登记主张的命令" 'crypto_research_ctl\.sh claim |`claim[` ]' "$closure"
        check_nore "F7 SKILL.md 阶段表里基本面这一行不再是未实现" '^\|[^|]*基本面[^|]*\|.*未实现' "$text"
        check_re "F7 SKILL.md 阶段表里仍有基本面这一行" '^\|[^|]*基本面' "$text"
        check_re "F7 闭包写了基本面完成这个停点" '基本面完成' "$closure"
        check_re "F7 SKILL.md 的 description 写了改走去哪" '^description: .*改走' "$text"
        check_re "F7 SKILL.md 仍写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "F7 SKILL.md 仍写了联网冒烟命令" '冒烟' "$text"
        check_re "F7 SKILL.md 仍写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
    fi
    ds="$CR_ROOT/SMOKE.md"
    sec="$(cat "$ds" 2>/dev/null)"
    check_re "F7 SMOKE.md 记着带日期的基本面冒烟结果" '20[0-9][0-9]-[0-9][0-9]-[0-9][0-9].*基本面' "$sec"
    check_re "F7 基本面的冒烟记录带着 TVL 或费用的实际来源" 'TVL|费用' "$sec"
    check_nore "F7 联网冒烟不在验证链里（Makefile 与 tests/run.sh 都不提它）" 'smoke|冒烟' "$(cat "$CR_ROOT/Makefile" "$CR_ROOT/tests/run.sh" 2>/dev/null)"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "F7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）"
    else
        notok "F7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    cr version
    check_eq "F7 version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R2_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r2_fundamentals.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
if [[ "${1:-}" == --selftest ]]; then
    selftest2
else
    f1_happy_path; F1_RUN="$RUN"
    f2_llama_down
    f3_short_history
    f4_wrong_slug
    f5_gates
    f6_tamper
    f7_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
