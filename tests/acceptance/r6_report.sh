#!/usr/bin/env bash
# tests/acceptance/r6_report.sh — the acceptance probe of roadmap stage R6 (报告阶段).
#   bash tests/acceptance/r6_report.sh              run from any directory
#   bash tests/acceptance/r6_report.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 to R5 probes read-only (CR_R5_LIB=1) and with them the walk through the risk stage. This file adds:
#   - what a placeholder must render to, worked out from the ledger tables alone (facts.tsv, claims.tsv, judgments.tsv,
#     sources.tsv): the rendering is the contract, the probe never reads scripts/
#   - reseal.pl: the seal algorithm of scripts/ledger/Ledger.pm written again, to forge ledger states no command can
#     reach (a scenario without its signpost, a rating word that contradicts its own space)
#   - solve_z.pl: the last close that puts the one-day z score of the fixture on a chosen value
#   - reprice: the fixture's current price multiplied in all four price sources
# Scenarios (scope … risk run first every time):
#   P1 main path          the gate refuses with no chapter text and names the fix; refusals and usage errors of
#                         narrative and execution leave the ledger alone; chapters and the card land as registered;
#                         a number the ledger does not hold (目标价 99 美元) is listed with the fix and a placeholder
#                         replaces it; a causal sentence in chapter 4 is refused while |z_1d| < 2 and passes once the
#                         paragraph is marked [推断]; --done passes, prints 报告完成, the stage is done, next ends
#                         with DONE: 报告完成…; after that nothing writes; --check catches a hand-edited file
#                         (the coverage line removed, one number changed)
#   P2 z score 2.5        the same causal sentence passes when the fixture's z score is 2.5
#   P3 another price      the current price multiplied by 1.1: the rendered price follows (only rendered, not done)
#   P4 forged ledgers     a scenario without its signpost, a rating word off its band: --done refuses both
#   P5 tamper             one byte changed in narrative.tsv: report, --check, next and the write commands exit 12
#   P6 rest               SKILL.md, references/report.md, references/ledger.md, unit cases, version
shopt -s nullglob
export LC_ALL=C
# CR_R5_LIB=1 makes the R5 probe (and through it the earlier ones) define its functions and stop before its scenarios
# shellcheck source=r5_risk.sh
CR_R5_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r5_risk.sh"
unset CR_R5_LIB

# ---------------------------------------------------------------- this stage's own readers

R6_F=""; P1_RUN=""; P3_RUN=""; P3_HOME=""; Z_WANT=""; PRICE_WANT=""
HEADINGS=('## 1. 投资摘要' '## 2. 资产与商业模式' '## 3. 代币经济学' '## 4. 行情与市场结构' '## 5. 估值与目标价' '## 6. 情景与路标' '## 7. 风险扫描' '## 8. 执行卡' '## 9. 覆盖范围与局限' '## 10. 来源')

chap() { awk -v h="## $2. " 'index($0, h) == 1 { on = 1; next } on && /^## / { exit } on' "$1"; }   # <REPORT.md> <n>
refs_of() { grep -o '\[n[0-9][0-9]\]' | sort -u | paste -sd' ' -; }                            # the [nNN] of a text, once each
body_refs() { # <REPORT.md>: the [nNN] of chapters 1 to 9
    for n in 1 2 3 4 5 6 7 8 9; do chap "$1" "$n"; done | refs_of
}
unit_of() { case "$1" in USD) printf '美元' ;; 枚) printf '枚' ;; '%'|倍|点) printf '%s' "$1" ;; *) printf '' ;; esac; }
display_num() { # <value> <unit> -> display-rounded value (same rules as report_calc.pl)
    # -- so a leading '-' on the value is never taken as a perl switch
    perl -e '
        my ($v, $u) = @ARGV;
        exit 0 if $v eq "" || $v eq "n.d.";
        exit 0 unless $v =~ /\A-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?\z/;
        my $n = $v + 0;
        if ($u eq "倍" || $u eq "%" || $u eq "点") { printf "%.2f", $n }
        elsif ($u eq "USD") { printf +(abs($n) >= 1000 ? "%.0f" : "%.2f"), $n }
        elsif ($u eq "枚") { printf +(($n == int($n)) ? "%.0f" : "%.2f"), $n }
        else {
            my $s = sprintf("%.4f", $n);
            $s =~ s/0+\z// if $s =~ /\./;
            $s =~ s/\.\z//;
            $s = 0 if $s eq "-0";
            print $s;
        }
    ' -- "$1" "$2"
}
render_num() { # <value as the ledger holds it> <unit>
    local shown; shown="$(display_num "$1" "$2")"
    if [[ "$2" == "%" ]]; then printf '%s%%' "$shown"
    elif [[ -n "$(unit_of "$2")" ]]; then printf '%s %s' "$shown" "$(unit_of "$2")"
    else printf '%s' "$shown"; fi
}
fact_render() { # <run dir> <key> -> what {{facts:key}} must render to
    # Independent oracle from report.md display rule: n.d. notes keep their text inside n.d.（…）, except
    # a redundant outer 源不可用（…） or 检索范围内未发现（…） wrapper which becomes <类别>：… (inner leading 缺： -> 缺 );
    # an empty note defaults to 源不可用. Notes without those two outer wrappers are NOT unwrapped.
    local r v u s e id note
    r="$(awk -F'\t' -v k="$2" '$1 == k' "$1/facts.tsv" | head -n 1)"
    v="$(printf '%s\n' "$r" | cut -f2)"; u="$(printf '%s\n' "$r" | cut -f3)"
    s="$(printf '%s\n' "$r" | cut -f4)"; e="$(printf '%s\n' "$r" | cut -f5)"
    if [[ "$v" == "n.d." ]]; then
        note="$(printf '%s\n' "$r" | cut -f8)"
        if [[ -z "$note" ]]; then
            note="源不可用"
        elif [[ "$note" == 源不可用（*） || "$note" == 检索范围内未发现（*） ]]; then
            case "$note" in
                源不可用（*）) note="${note#源不可用（}"; note="${note%）}"; note="源不可用：$note" ;;
                *) note="${note#检索范围内未发现（}"; note="${note%）}"; note="检索范围内未发现：$note" ;;
            esac
            if [[ "$note" == *：缺：* ]]; then note="${note/：缺：/：缺 }"; fi
        fi
        printf 'n.d.（%s）\n' "$note"
    elif [[ "$s" == "测算" ]]; then render_num "$v" "$u"; printf ' [测算]\n'
    else
        id="$(awk -F'\t' -v s="$s" -v e="$e" '$2 == "一手" && $3 == s && $4 == e { print $1; exit }' "$1/sources.tsv")"
        render_num "$v" "$u"; printf ' [披露][%s]\n' "$id"
    fi
}
claim_render() { # <run dir> <claim id> -> short label cNN（状态…）[披露|媒体][nNN]
    local r id st flag sid tag
    id="$2"
    r="$(awk -F'\t' -v k="$id" '$1 == k' "$1/claims.tsv" | head -n 1)"
    st="$(printf '%s\n' "$r" | cut -f6)"; flag="$(printf '%s\n' "$r" | cut -f10)"
    sid="$(awk -F'\t' -v d="$(printf '%s\n' "$r" | cut -f4)" '$2 == "二手" && $4 == d { print $1; exit }' "$1/sources.tsv")"
    if [[ "$st" == "已确认" && "$flag" == "-" ]]; then tag='[披露]'; else tag='[媒体]'; fi
    if [[ "$flag" == "-" || -z "$flag" ]]; then printf '%s（%s）%s[%s]\n' "$id" "$st" "$tag" "$sid"
    else printf '%s（%s；%s）%s[%s]\n' "$id" "$st" "$flag" "$tag" "$sid"; fi
}
sign_render() { # <run dir> <signpost id> -> 观测量 → 阈值（时点）
    printf '%s → %s（%s）\n' "$(jcol "$1" "$2" 5)" "$(jcol "$1" "$2" 6)" "$(jcol "$1" "$2" 7)"
}
scen_render() { # <run dir> <scenario id> -> 名称：经营假设（收入 r、倍数 m）— the ratios come from the row's threshold column
    local c rm
    c="$(jcol "$1" "$2" 4)"; rm="$(jcol "$1" "$2" 6)"
    printf '%s（收入 %s、倍数 %s）\n' "$c" "${rm%%,*}" "${rm##*,}"
}
check_report() { # <tag> <run dir>: ten headings, the placeholders the probe wrote rendered as the ledger says, [n] sound, coverage block, closing line
    local tag="$1" f="$2/REPORT.md" n want got bad
    if [[ ! -s "$f" ]]; then notok "$tag REPORT.md 已渲染" "missing or empty: $f"; return 1; fi
    ok "$tag REPORT.md 已渲染"
    for n in "${!HEADINGS[@]}"; do
        if grep -qxF -- "${HEADINGS[$n]}" "$f"; then ok "$tag 有标题「${HEADINGS[$n]}」"
        else notok "$tag 有标题「${HEADINGS[$n]}」" "missing"; fi
    done
    check_eq "$tag 十个标题各出现一次，顺序固定" "$(printf '%s\n' "${HEADINGS[@]}" | paste -sd' ' -)" "$(grep -E '^## [0-9]+\. ' "$f" | paste -sd' ' -)"
    for n in 1 2 3 4 5 6 7 8 9; do
        bad="$(for r in $(chap "$f" "$n" | refs_of); do awk -F'\t' -v k="${r#[n}" -v k2="${r%]}" '$1 == k2' "$2/sources.tsv" | grep -c .; done | awk '$1 == 0 { n++ } END { print n + 0 }')"
        check_eq "$tag 第 $n 章没有悬空的 [n]" 0 "$bad"
    done
    check_eq "$tag 第 10 章列出的恰好是正文引用过的来源" "$(body_refs "$f")" "$(chap "$f" 10 | refs_of)"
    check_has "$tag 第 9 章有覆盖范围那一行" '覆盖范围：' "$(chap "$f" 9)"
    check_eq "$tag 第 9 章有七类覆盖表的表头" 1 "$(chap "$f" 9 | grep -c '^| 类别 | 状态 | 说明 |$')"
    check_eq "$tag 第 9 章覆盖表没有空占位" 0 "$(chap "$f" 9 | awk -F'|' '
        /^\| 类别 \|/ { on = 1; next } on && /^[[:space:]]*$/ { on = 0 }
        on { for (i = 2; i < NF; i++) if ($i ~ /^[[:space:]]*-[[:space:]]*$/) n++ }
        END { print n + 0 }')"
    check_eq "$tag 末行是「研究记录，不构成投资建议」" '研究记录，不构成投资建议' "$(grep -v '^[[:space:]]*$' "$f" | tail -n 1)"
}
check_placeholders() { # <tag> <run dir> <chapter> <rendered strings...>: each appears in that chapter's text
    local tag="$1" f="$2/REPORT.md" c="$3" want got; shift 3
    got="$(chap "$f" "$c")"
    for want in "$@"; do
        [[ -n "$want" ]] || continue
        check_has "$tag 第 $c 章里的占位引用渲染成「${want:0:40}」" "$want" "$got"
    done
}

# ---------------------------------------------------------------- this stage's own machinery

build_kit6() { # the seal forged the way the ledger computes it, the z solver
    cat > "$WORK/reseal.pl" <<'PERL_RESEAL'
#!/usr/bin/perl
# reseal.pl <run dir> [write] -> the digest of the files as they are now, the algorithm of scripts/ledger/Ledger.pm
# written again (pipeline.md §1: every table file in the fixed order, each fed as [name], length: and bytes).
use strict; use warnings; use Digest::SHA;
my ($run, $write) = @ARGV;
my (@root, @series);
opendir my $d, $run or die "$run: $!"; for (readdir $d) { next if /\A\./; push @root, $_ if /\.tsv\z/ } closedir $d;
if (-d "$run/series") { opendir my $s, "$run/series" or die; for (readdir $s) { next if /\A\./; push @series, "series/$_" if /\.tsv\z/ } closedir $s }
my $m = Digest::SHA->new(256);
for my $f ('run.id', 'question.txt', sort(@root), sort(@series)) {
    open my $h, '<:raw', "$run/$f" or die "$f: $!"; my $t = do { local $/; <$h> // '' }; close $h;
    $m->add("[$f]"); $m->add(length($t) . ':'); $m->add($t);
}
my $digest = 'v2:' . $m->hexdigest;
if (defined $write && $write eq 'write') { open my $o, '>', "$run/seal" or die; print {$o} "$digest\n"; close $o }
print "$digest\n";
PERL_RESEAL
    cat > "$WORK/solve_z.pl" <<'PERL_Z'
#!/usr/bin/perl
# solve_z.pl <closes file> <target> -> the last close that puts the one-day z score on <target>: the last of the last
# 90 log returns minus their mean, over their population standard deviation (docs/design/pipeline.md §4).
use strict; use warnings;
my ($f, $t) = @ARGV;
open my $h, '<', $f or die "$f: $!\n"; my @c = map { chomp; (split /\t/)[1] + 0 } <$h>; close $h;
sub z_of { my ($x) = @_; my @cl = @c; $cl[-1] = $x; my @lr = map { log($cl[$_] / $cl[$_ - 1]) } 1 .. $#cl; my @r = @lr[-90 .. -1];
    my $m = 0; $m += $_ for @r; $m /= @r; my $v = 0; $v += ($_ - $m) ** 2 for @r; return ($r[-1] - $m) / sqrt($v / @r) }
my ($lo, $hi) = ($c[-2] * 0.02, $c[-2] * 50);
for (1 .. 300) { my $mid = ($lo + $hi) / 2; z_of($mid) < $t ? ($lo = $mid) : ($hi = $mid) }
printf "%.10g\n", ($lo + $hi) / 2;
PERL_Z
}
retune_z() { # <target>: the market fixture's last close is moved so that the one-day z score is on <target>; the R1 oracle confirms
    local x
    oracle ok > /dev/null
    x="$(perl "$WORK/solve_z.pl" "$WORK/exp_closes.tsv" "$1")"
    perl -MJSON::PP -e 'my ($f, $x) = @ARGV; open my $h, "<", $f or die; my $j = JSON::PP->new->decode(do { local $/; <$h> }); close $h;
        $j->{prices}[-1][1] = $x + 0; open my $o, ">", $f or die; print {$o} JSON::PP->new->canonical->encode($j);' "$STUB_FX/chart_hyperliquid.json" "$x"
    oracle ok > /dev/null
    Z_WANT="$(awk -F'\t' '$1 == "z_1d" { print $2 }' "$WORK/exp.tsv")"
}
reprice() { # <factor>: the subject's current price multiplied in the four price sources of the fixture; the R1 oracle confirms
    perl -MJSON::PP -e 'my ($fx, $k) = @ARGV; my $j = JSON::PP->new;
        sub rw { my ($n, $s) = @_; open my $h, "<", "$fx/$n" or die; my $d = $j->decode(do { local $/; <$h> }); close $h; $s->($d);
                open my $o, ">", "$fx/$n" or die; print {$o} $j->canonical->encode($d); }
        rw("ticker_hypeusdt.json", sub { $_[0]{lastPrice} = sprintf("%.8f", $_[0]{lastPrice} * $k) });
        rw("coin_hyperliquid.json", sub { $_[0]{market_data}{current_price}{usd} *= $k });
        rw("simple_price.json", sub { $_[0]{hyperliquid}{usd} *= $k });
        rw("llama_coingecko_hyperliquid.json", sub { for (values %{$_[0]{coins}}) { $_->{price} *= $k } });' "$STUB_FX" "$1"
    oracle ok > /dev/null
    PRICE_WANT="$(awk -F'\t' '$1 == "price" { print $2 }' "$WORK/exp.tsv")"
}
to_report_gate() { # <home> <market variant>: a run taken through 风险完成; exit 1 when a step failed. R6_F is its run directory
    to_risk_gate "$1" "$2" || return 1
    cr thesis "$RUN" add --text "$TH2" --claims c01
    check_eq "$SCN 登记第二条论点退出 0" 0 "$CR_RC"
    finding contracts; finding regulatory; finding concentration; finding unlocks; finding dependency; finding correlation; finding liquidity
    cr risk "$RUN" --done
    check_eq "$SCN 风险闸门退出 0" 0 "$CR_RC"
    do_next
    check_re "$SCN 风险完成后 next 给报告闸门" "^NEXT: bash scripts/crypto_research_ctl\\.sh report $RUN_ID_RE --done\$" "$NEXT_LAST"
    R6_F="$R_F"
}
narr() { # <chapter> <text>
    cr narrative "$RUN" set --chapter "$1" --text "$2"
    check_eq "$SCN 写第 $1 章退出 0" 0 "$CR_RC"
    check_eq "$SCN 写第 $1 章打印已写入" "已写入第 $1 章" "$(last_line "$CR_OUT")"
}
card() { # the execution card of the happy path; anchored to high_55d (= 58 in the ok market fixture, within +-3% of 57 and 58)
    cr execution "$RUN" set --thesis t01 --entry "57-58" --entry-facts high_55d --stop 45 --stop-facts s01 --recheck e01
    check_eq "$SCN 登记执行卡退出 0" 0 "$CR_RC"
    check_eq "$SCN 登记执行卡打印编号" "x01" "$(last_line "$CR_OUT")"
}
# the chapters the probe writes. Every number is either inside a placeholder or one the ledger holds (the current
# price 55 美元): the causal sentence must survive the number check so that P2 can show it passing on z = 2.5.
CH1_A='核心逻辑：{{judgments:t01}}；{{judgments:t02}}。'
CH1_99='核心逻辑：{{judgments:t01}}；{{judgments:t02}}。目标价 99 美元。'
CH1_B='核心逻辑：{{judgments:t01}}；{{judgments:t02}}。目标价见 {{facts:tp_target}}。'
CH2='商业模式：{{claims:c01}}。'
CH3='代币经济学：{{claims:c04}}；供应量差额 {{facts:non_circulating}}。'
CH4_A='行情测算项见下表。现价 {{facts:price}}。今日因为资金流入，价格收报 55 美元。'
CH4_B='行情测算项见下表。现价 {{facts:price}}。[推断] 今日因为资金流入，价格收报 55 美元。'
CH5='估值见下表，目标价跟 {{judgments:r01}}。'
CH6='情景与路标：{{judgments:b01}}；路标 {{judgments:s02}}。'
CH7='七类风险见下表。对 BTC 的 beta 为 {{facts:beta_90d}}。'
CAUSAL='今日因为资金流入，价格收报 55 美元。'

selftest6() { # this probe's own machinery must be right before its red can mean anything
    local d="$WORK/self6" out rc f ts='2026-12-09T00:00:00Z' p
    use_home4 "$WORK/home/self6" ok ok ok
    # the seal: the tool's digest equals the ledger's own on a run the entry made
    out="$( cd "$CR_ROOT" && bash "$CTL" init "自检" --asset HYPE 2>&1 )"; rc=$?
    check_eq "自检：建一个运行给封条比对用" 0 "$rc"
    d="$WORK/home/self6/$(printf '%s\n' "$out" | tail -n 1)"
    check_eq "自检：探针重算的封条与账本自己的封条相同" "$(cat "$d/seal")" "$(perl "$WORK/reseal.pl" "$d")"
    # the z solver against the oracle
    check_num "自检：夹具原来的一日标准分小于 2" 0 "$(oracle ok > /dev/null; awk -F'\t' '$1 == "z_1d" { v = ($2 < 0 ? -$2 : $2); print (v < 2 ? 0 : 1) }' "$WORK/exp.tsv")"
    retune_z 0.5
    check_num "自检：解出的最后一根收盘让标准分落在 0.5（R1 oracle 复核）" 0.5 "$Z_WANT"
    use_home "$WORK/home/self6" ok   # a clean fixture again
    retune_z 2.5
    check_num "自检：解出的最后一根收盘让标准分落在 2.5（R1 oracle 复核）" 2.5 "$Z_WANT"
    use_home "$WORK/home/self6" ok
    reprice 1.1
    check_num "自检：四个价源同乘 1.1 之后现价是 60.5（R1 oracle 复核）" 60.5 "$PRICE_WANT"
    use_home "$WORK/home/self6" ok
    # the readers against ledgers written by hand
    rm -rf "$d"; mkdir -p "$d"
    printf 'price\t55\tUSD\t测算\t-\t%s\t%s\tinputs: price_binance,price_coingecko,price_llama\ntvl\t735421096.75\tUSD\tDefiLlama\t/tvl/hyperliquid\t%s\t%s\tinputs: x\nmax_supply\tn.d.\t枚\tCoinGecko\t/api/v3/coins/{id}\t%s\t%s\t检索范围内未发现（响应无 max_supply）\n' "$ts" "$ts" "$ts" "$ts" "$ts" "$ts" > "$d/facts.tsv"
    printf 'c01\tinflation\tHIP-1 是有上限的代币标准\thttps://docs.example/hip\t-\t已确认\tresearch:r1/c01\tok\tattested\t-\nc02\tinflation\t回购开关存在\thttps://docs.example/switch\t-\t未核验\t-\t-\t-\t-\n' > "$d/claims.tsv"
    printf 'n01\t一手\tDefiLlama\t/tvl/hyperliquid\t-\t2026-12-09\t-\nn02\t二手\t-\thttps://docs.example/hip\t-\t2026-12-09\thttps://docs.example/hip\nn03\t二手\t-\thttps://docs.example/switch\t-\t2026-12-09\thttps://docs.example/switch\n' > "$d/sources.tsv"
    printf 's01\tsignpost\tt01\t-\t近 30 天协议费用\t低于 1 亿美元\t每月 5 日公布后\t-\t-\t-\t-\tt01\t-\t%s\n' "$ts" > "$d/judgments.tsv"
    check_eq "自检：测算行的事实渲染成「值 单位 [测算]」" "55.00 美元 [测算]" "$(fact_render "$d" price)"
    check_eq "自检：原始行的事实渲染成「值 单位 [披露][n]」" "735421097 美元 [披露][n01]" "$(fact_render "$d" tvl)"
    check_eq "自检：n.d. 的检索范围内未发现 note 压平成「n.d.（检索范围内未发现：理由）」" "n.d.（检索范围内未发现：响应无 max_supply）" "$(fact_render "$d" max_supply)"
    printf 'nd_src\tn.d.\t-\t测算\t-\t%s\t%s\t源不可用（HTTP 429）\nnd_miss\tn.d.\t-\t测算\t-\t%s\t%s\t源不可用（缺：circ_supply）\nnd_empty\tn.d.\t-\t测算\t-\t%s\t%s\t\n' "$ts" "$ts" "$ts" "$ts" "$ts" "$ts" >> "$d/facts.tsv"
    check_eq "自检：oracle 把 源不可用（HTTP 429） 压平成 n.d.（源不可用：HTTP 429）" "n.d.（源不可用：HTTP 429）" "$(fact_render "$d" nd_src)"
    check_eq "自检：oracle 把 源不可用（缺：circ_supply） 压平成 n.d.（源不可用：缺 circ_supply）" "n.d.（源不可用：缺 circ_supply）" "$(fact_render "$d" nd_miss)"
    check_eq "自检：oracle 把空 n.d. note 写成 n.d.（源不可用）" "n.d.（源不可用）" "$(fact_render "$d" nd_empty)"
    check_eq "自检：已确认且无标注的主张短标签带 [披露]" "c01（已确认）[披露][n02]" "$(claim_render "$d" c01)"
    check_eq "自检：未核验的主张短标签带 [媒体]" "c02（未核验）[媒体][n03]" "$(claim_render "$d" c02)"
    check_eq "自检：路标渲染成「观测量 → 阈值（时点）」" "近 30 天协议费用 → 低于 1 亿美元（每月 5 日公布后）" "$(sign_render "$d" s01)"
    printf 'b01\tscenario\t-\tbear：费用与收入都下滑两成\trevenue,multiple\t0.8,0.8\t12 个月后\t-\t-\t-\t-\ttvl\t-\t%s\n' "$ts" >> "$d/judgments.tsv"
    check_eq "自检：情景渲染成「内容（收入 r、倍数 m）」" "bear：费用与收入都下滑两成（收入 0.8、倍数 0.8）" "$(scen_render "$d" b01)"
    # a report that satisfies check_report, then one wrong a line
    printf '# t\n\n## 1. 投资摘要\n\n第一段 [n02]。\n\n## 2. 资产与商业模式\n\n第二段 [n02][n01]。\n\n## 3. 代币经济学\n\n## 4. 行情与市场结构\n\n## 5. 估值与目标价\n\n## 6. 情景与路标\n\n## 7. 风险扫描\n\n## 8. 执行卡\n\n## 9. 覆盖范围与局限\n\n覆盖范围：核验 ok\n\n| 类别 | 状态 | 说明 |\n|---|---|---|\n| contracts | 有记录 | 已登记发现 |\n\n## 10. 来源\n\n[n02] 二手\n[n01] 一手\n\n研究记录，不构成投资建议\n' > "$WORK/self6_report.md"
    cp "$WORK/self6_report.md" "$d/REPORT.md"
    out="$( ( check_report 自检 "$d" ) 2>&1 )"; check_nore "自检：check_report 放过一份对的报告" '^not ok' "$out"
    grep -v '^## 5\. 估值与目标价$' "$WORK/self6_report.md" > "$WORK/self6_r2.md"
    perl -0pe 's/第一段 \[n02\]。/第一段 [n99]。/' "$WORK/self6_report.md" > "$WORK/self6_r3.md"
    perl -0pe 's/\[n01\] 一手\n//' "$WORK/self6_report.md" > "$WORK/self6_r4.md"
    grep -v '^覆盖范围：' "$WORK/self6_report.md" > "$WORK/self6_r5.md"
    perl -0pe 's/研究记录，不构成投资建议/仅供参考/' "$WORK/self6_report.md" > "$WORK/self6_r6.md"
    for p in r2 r3 r4 r5 r6; do
        cp "$WORK/self6_$p.md" "$d/REPORT.md"
        out="$( ( check_report 自检 "$d" ) 2>&1 )"
        check_re "自检：check_report 查出 $p 这份错的报告" '^not ok' "$out"
    done
    out="$( ( check_placeholders 自检 "$d" 1 "第一段 [n02]。" ) 2>&1 )"; check_nore "自检：check_placeholders 放过渲染对的章" '^not ok' "$out"
    out="$( ( check_placeholders 自检 "$d" 1 "第一段不在。" ) 2>&1 )"; check_re "自检：check_placeholders 查出渲染错的章" '^not ok' "$out"
    # no dollar figure of the fixtures rounds to 99: the number the probe plants is not in the ledger by accident
    # (both fixture variants the scenarios use: none and main; the oracle is refreshed on the clean fixture first)
    oracle ok > /dev/null
    exp4 none "$WORK/self6_none.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    exp4 main "$WORK/self6_main.tsv" peera:peer-a peerb:peer-b peerc:peer-c
    check_eq "自检：夹具里没有哪个美元数字按整数会渲染成 99 美元" "" "$(cat "$WORK/exp.tsv" "$WORK/exp2.tsv" "$WORK/self6_none.tsv" "$WORK/self6_main.tsv" | awk -F'\t' '$2 ~ /^-?[0-9]/ { v = $2 + 0; if (int(v + 0.5) == 99 || int(v / 10000 + 0.5) == 99 || int(v / 100000000 + 0.5) == 99) print $1 }' | paste -sd, -)"
}

# ---------------------------------------------------------------- scenarios

p1_main() {
    local home="$WORK/home/p1" f sig out
    SCN=P1
    to_report_gate "$home" ok || return 0
    f="$R6_F"
    # nothing written yet: --check says render first (before any --done, which renders even when it refuses)
    cr report "$RUN" --check
    check_eq "P1 还没渲染时 --check 退出 3" 3 "$CR_RC"
    check_re "P1 那时 --check 说先渲染" '还没渲染' "$CR_OUT"
    sig="$(seal_of "$f")"
    cr report "$RUN" --done
    check_eq "P1 没写章文字时 --done 退出 3" 3 "$CR_RC"
    check_re "P1 闸门点名第 1 章没有文字" '第 1 章没有文字' "$CR_OUT"
    check_has "P1 闸门给出写第 1 章的命令" "narrative $RUN set --chapter 1 --text" "$CR_OUT"
    check_eq "P1 拒绝时账本不变" "$sig" "$(seal_of "$f")"
    check_eq "P1 拒绝时阶段没有完成" "" "$(srow "$f" report)"
    # usage errors and refusals of narrative: nothing is written
    cr narrative "$RUN" set --chapter 8 --text "第 8 章由脚本渲染"
    check_eq "P1 narrative 写第 8 章是用法错误" 2 "$CR_RC"
    cr narrative "$RUN" set --chapter 9 --text "第 9 章由脚本渲染"
    check_eq "P1 narrative 写第 9 章是用法错误" 2 "$CR_RC"
    cr narrative "$RUN" set --chapter 10 --text "第 10 章由脚本渲染"
    check_eq "P1 narrative 写第 10 章是用法错误" 2 "$CR_RC"
    cr narrative "$RUN" set --chapter 0 --text "没有第 0 章"
    check_eq "P1 chapter 0 是用法错误" 2 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text ""
    check_eq "P1 章文字为空是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "$(printf 'a\tb')"
    check_eq "P1 章文字带制表符是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "$(printf 'a\nb')"
    check_eq "P1 章文字带换行是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "{{sources:n01}}"
    check_eq "P1 占位引用的写法不在三种之内是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "{{facts:nosuchkey}}"
    check_eq "P1 占位引用指向不存在的事实是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "{{claims:c99}}"
    check_eq "P1 占位引用指向不存在的主张是拒绝" 1 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "{{judgments:t99}}"
    check_eq "P1 占位引用指向不存在的判断是拒绝" 1 "$CR_RC"
    check_eq "P1 被拒的章文字一行都没写（没有 narrative.tsv）" "" "$(ls "$f/narrative.tsv" 2>/dev/null)"
    check_eq "P1 被拒的登记不改账本" "$sig" "$(seal_of "$f")"
    # the seven chapters land as registered, one row each, the last write wins
    narr 1 "$CH1_A"
    narr 2 "$CH2"
    narr 3 "$CH3"
    narr 4 "$CH4_A"
    narr 5 "$CH5"
    narr 6 "$CH6"
    narr 7 "$CH7"
    check_eq "P1 narrative.tsv 一章一行共七行" 7 "$(grep -c . "$f/narrative.tsv")"
    narr 1 "$CH1_A"
    check_eq "P1 同一章再写仍是七行" 7 "$(grep -c . "$f/narrative.tsv")"
    cr narrative "$RUN"
    check_eq "P1 narrative list 退出 0" 0 "$CR_RC"
    check_has "P1 narrative list 打印第 1 章的原文" '{{judgments:t01}}' "$CR_OUT"
    # usage errors and refusals of the execution card: nothing is written
    sig="$(seal_of "$f")"
    cr execution "$RUN" set --thesis t01 --entry "abc" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 入场区不是数或区间是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 入场区区间没写全是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop high --stop-facts s01 --recheck e01
    check_eq "P1 证伪位不是数是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 缺入场依据清单是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --recheck e01
    check_eq "P1 缺证伪依据清单是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01
    check_eq "P1 缺再评估是用法错误" 2 "$CR_RC"
    cr execution "$RUN" set --thesis t09 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 执行卡点名不存在的论点是拒绝" 1 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts "low_55d," --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 执行卡清单里有空项是拒绝" 1 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts nosuchkey --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 入场依据点名不存在的事实是拒绝" 1 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s99 --recheck e01
    check_eq "P1 证伪依据点名不存在的路标是拒绝" 1 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e99
    check_eq "P1 再评估点名不存在的催化是拒绝" 1 "$CR_RC"
    # rule change (r034 lesson): level facts must anchor points within +-3%; unanchored 50-52 citing low_55d=21/low_20d=31 is refused
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d,low_20d --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 入场区与所引价格水平事实不符是拒绝" 1 "$CR_RC"
    check_re "P1 点位拒绝列出所引价格水平事实" '入场点位.*low_55d|low_55d=21' "$CR_OUT"
    cr execution "$RUN" set --thesis t01 --entry "57-58" --entry-facts high_55d --stop 45 --stop-facts s01,low_200d --recheck e01
    check_eq "P1 证伪位与所引价格水平事实不符是拒绝" 1 "$CR_RC"
    check_eq "P1 被拒的执行卡一行都没写" "$sig" "$(seal_of "$f")"
    card
    check_jrow "P1 x01 这一行照登记的样子入账" "$f" x01 "execution${TAB}t01${TAB}入场 57-58；证伪位 45；再评估 e01${TAB}57-58${TAB}45${TAB}-${TAB}-${TAB}-${TAB}-${TAB}high_55d;s01;e01${TAB}-"
    # the causal sentence while |z_1d| < 2
    cr report "$RUN" --done
    check_eq "P1 行情章有因果句时 --done 退出 3" 3 "$CR_RC"
    check_re "P1 闸门点名常态离散内编原因" '常态离散' "$CR_OUT"
    check_has "P1 闸门引用了那句因果句" "$CAUSAL" "$CR_OUT"
    check_re "P1 因果句那条给出改法" '删掉因果句|标为 \[推断\]' "$CR_OUT"
    check_eq "P1 那时阶段没有完成" "" "$(srow "$f" report)"
    # a number the ledger does not hold: named with the fix, then replaced by a placeholder
    narr 1 "$CH1_99"
    cr report "$RUN" --done
    check_eq "P1 第 1 章写了账本里没有的 99 美元时 --done 退出 3" 3 "$CR_RC"
    check_re "P1 闸门逐处指出 99 美元对不上账本" '99 美元.*对不上账本|对不上账本.*99 美元' "$CR_OUT"
    check_re "P1 那条改法给出占位引用或推断" '占位引用|\[推断\]' "$CR_OUT"
    narr 1 "$CH1_B"
    cr report "$RUN" --done
    check_eq "P1 换成占位引用后闸门仍因因果句退出 3" 3 "$CR_RC"
    check_nore "P1 第 1 章的 99 不再被点名" '99 美元' "$CR_OUT"
    narr 4 "$CH4_B"
    cr report "$RUN" --done
    check_eq "P1 因果句标了推断之后 --done 退出 0" 0 "$CR_RC"
    check_has "P1 打印报告完成" "报告完成" "$CR_OUT"
    check_eq "P1 state 记着报告阶段完成" "done" "$(srow "$f" report)"
    check_eq "P1 BRIEF.md 已写出" "1" "$([[ -s "$f/BRIEF.md" ]] && echo 1 || echo 0)"
    check_re "P1 BRIEF 有标题行" '^# ' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有结论节" '## 结论' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有为何如此节" '## 为何如此' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有同业对照节" '## 同业对照' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 同业对照表含持币人收入倍数列" '| 资产 | 市值 | 费用倍数 | 收入倍数 | 持币人收入倍数 | TVL倍数 |' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 同业对照口径行含持币人收入分母" '- 口径：市值 ÷ 近一年费用 / 收入 / 持币人收入 / TVL（主窗）。' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 同业表有费用倍数列" '费用倍数' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有情景敏感度节" '## 情景敏感度' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 情景表有隐含目标价" '隐含目标价' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有证伪条件节" '## 证伪条件' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 证伪开场写撤回主结论" '不再成立' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有必须知道节" '## 必须知道' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有主结论默认窗" '主结论（默认窗' "$(cat "$f/BRIEF.md")"
    check_has "P1 BRIEF 有业绩窗口对照表" '| 业绩窗口 |' "$(cat "$f/BRIEF.md")"
    check_re "P1 BRIEF 末有详读 REPORT.md" '详读：.*REPORT\.md' "$(cat "$f/BRIEF.md")"
    # the rendered report: ten chapters, the placeholders as the ledger says, the card, the coverage block
    check_report "P1" "$f"
    check_placeholders "P1" "$f" 1 "$(jcol "$f" t01 4)" "$(jcol "$f" t02 4)" "$(fact_render "$f" tp_target)"
    check_placeholders "P1" "$f" 2 "$(claim_render "$f" c01)"
    check_placeholders "P1" "$f" 3 "$(claim_render "$f" c04)" "$(fact_render "$f" non_circulating)"
    check_placeholders "P1" "$f" 4 "$(fact_render "$f" price)"
    check_placeholders "P1" "$f" 5 "$(jcol "$f" r01 4)"
    check_placeholders "P1" "$f" 6 "$(scen_render "$f" b01)" "$(sign_render "$f" s02)"
    check_placeholders "P1" "$f" 7 "$(fact_render "$f" beta_90d)"
    check_has "P1 第 8 章有执行卡" "入场 57-58；证伪位 45；再评估 e01" "$(chap "$f/REPORT.md" 8)"
    cr report "$RUN" --check
    check_eq "P1 刚渲染完 --check 退出 0" 0 "$CR_RC"
    # once the stage is done nothing writes any more, reading stays allowed
    sig="$(seal_of "$f")"
    cr narrative "$RUN" set --chapter 1 --text "事后改的第 1 章"
    check_eq "P1 报告完成后 narrative set 退出 3" 3 "$CR_RC"
    cr execution "$RUN" set --thesis t01 --entry "50-52" --entry-facts low_55d --stop 45 --stop-facts s01 --recheck e01
    check_eq "P1 报告完成后 execution set 退出 3" 3 "$CR_RC"
    cr report "$RUN" --done
    check_eq "P1 报告完成后 --done 退出 3" 3 "$CR_RC"
    check_re "P1 完成后的拒绝说明另起新运行" '另起一个新运行' "$CR_OUT"
    cr report "$RUN"
    check_eq "P1 报告完成后只渲染仍退出 0" 0 "$CR_RC"
    cr report "$RUN" --check
    check_eq "P1 报告完成后 --check 仍退出 0" 0 "$CR_RC"
    check_eq "P1 完成后的写命令没有改账本" "$sig" "$(seal_of "$f")"
    # a hand-edited REPORT.md: --check names the failed item
    cp -p "$f/REPORT.md" "$WORK/p1_report.md"
    grep -v '^覆盖范围：' "$WORK/p1_report.md" > "$f/REPORT.md"
    cr report "$RUN" --check
    check_eq "P1 去掉覆盖范围那一行后 --check 退出 3" 3 "$CR_RC"
    check_re "P1 --check 说出是覆盖范围块" '缺覆盖范围块' "$CR_OUT"
    cp -p "$WORK/p1_report.md" "$f/REPORT.md"
    perl -0pi -e 's/55\.00 美元/56.00 美元/' "$f/REPORT.md"
    cr report "$RUN" --check
    check_eq "P1 手改一个数字后 --check 退出 3" 3 "$CR_RC"
    check_re "P1 --check 说出是哪一行不一致" '不一致（第 [0-9]+ 行）' "$CR_OUT"
    cr report "$RUN"
    check_eq "P1 重渲染退出 0" 0 "$CR_RC"
    cr report "$RUN" --check
    check_eq "P1 重渲染之后 --check 又退出 0" 0 "$CR_RC"
    do_next
    check_eq "P1 next 停在报告完成" "DONE: 报告完成，七个阶段都已过闸" "$NEXT_LAST"
    P1_RUN="$RUN"
}

p2_z_high() {
    local home="$WORK/home/p2" f
    SCN=P2
    # shellcheck disable=SC2034  # FIX_HOOK is read by the sourced r5 probe (to_risk_gate)
    FIX_HOOK='retune_z 2.5'
    to_report_gate "$home" ok || return 0
    # shellcheck disable=SC2034  # FIX_HOOK is read by the sourced r5 probe (to_risk_gate)
    FIX_HOOK=""
    f="$R6_F"
    check_num "P2 夹具解出的一日标准分是 2.5" 2.5 "$(ff "$f" z_1d 2)"
    narr 1 "$CH1_B"
    narr 4 "$CH4_A"
    cr report "$RUN" --done
    check_eq "P2 z 是 2.5 时同样的因果句放行" 0 "$CR_RC"
    check_has "P2 打印报告完成" "报告完成" "$CR_OUT"
    check_nore "P2 那时没有常态离散的闸门行" '常态离散' "$CR_OUT"
    check_eq "P2 state 记着报告阶段完成" "done" "$(srow "$f" report)"
    check_report "P2" "$f"
}

p3_other_price() {
    local home="$WORK/home/p3" f
    SCN=P3
    # shellcheck disable=SC2034  # FIX_HOOK is read by the sourced r5 probe (to_risk_gate)
    FIX_HOOK='reprice 1.1'
    to_report_gate "$home" ok || return 0
    # shellcheck disable=SC2034  # FIX_HOOK is read by the sourced r5 probe (to_risk_gate)
    FIX_HOOK=""
    f="$R6_F"
    check_num "P3 夹具现价是原来的 1.1 倍（R1 oracle 复核）" 60.5 "$PRICE_WANT"
    check_num "P3 账本里的现价跟着夹具走" 60.5 "$(ff "$f" price 2)"
    narr 1 "$CH1_B"
    narr 4 '行情测算项见下表。现价 {{facts:price}}。'
    cr report "$RUN"
    check_eq "P3 只渲染退出 0" 0 "$CR_RC"
    check_placeholders "P3" "$f" 4 "$(fact_render "$f" price)"
    check_nore "P3 渲染出的现价不再是原来的 55" '55\.00 美元 \[测算\]' "$(chap "$f/REPORT.md" 4)"
    check_eq "P3 只渲染不置完成" "" "$(srow "$f" report)"
    P3_RUN="$RUN"; P3_HOME="$home"
}

p4_forged() {
    local dir f orig_j
    if [[ -z "${P3_RUN:-}" ]]; then notok "P4 伪造的账本过不了闸门" "P3 left no unfinished run to forge"; return 0; fi
    SCN=P4
    use_home4 "$P3_HOME" ok ok ok
    RUN="$P3_RUN"; dir="$P3_HOME/$P3_RUN"; f="$dir/judgments.tsv"
    cr report "$RUN" --check
    check_eq "P4 动手之前 --check 退出 0" 0 "$CR_RC"
    orig_j="$WORK/p4_judgments.tsv"; cp -p "$f" "$orig_j"
    # a scenario without its signpost, resealed the way the ledger computes the seal
    awk -F'\t' 'BEGIN { OFS = "\t" } $1 != "s04"' "$f" > "$WORK/p4_drop.tsv" && mv "$WORK/p4_drop.tsv" "$f"
    perl "$WORK/reseal.pl" "$dir" write > /dev/null
    cr report "$RUN" --done
    check_eq "P4 去掉情景路标后 --done 退出 3" 3 "$CR_RC"
    check_re "P4 闸门点名缺路标的情景" '情景 b03 没有路标' "$CR_OUT"
    cp -p "$orig_j" "$f"
    # a rating word that contradicts its own space: the current rating row is the one nothing superseded
    # (its 状态 cell is '-') — the walk superseded earlier ratings, so neither the id nor the row's
    # position in the table is stable
    perl -pi -e 'if (/^v[0-9][0-9]\trating\t/ && (split /\t/)[11] eq "-") { s/(买入|增持|中性|减持)（目标空间 ([^%）]+)%）/ my $x = $2 + 0; my $band = $x > 15 ? "买入" : $x >= 5 ? "增持" : $x >= -5 ? "中性" : "减持"; my $w = $band eq "买入" ? "减持" : "买入"; "$w（目标空间 $2%）" /e }' "$f"
    perl "$WORK/reseal.pl" "$dir" write > /dev/null
    cr report "$RUN" --done
    check_eq "P4 评级档位与目标空间不一致时 --done 退出 3" 3 "$CR_RC"
    check_re "P4 闸门点名评级与评级带不一致" '评级与评级带不一致' "$CR_OUT"
    cp -p "$orig_j" "$f"
    perl "$WORK/reseal.pl" "$dir" write > /dev/null
    cr report "$RUN"
    check_eq "P4 恢复之后重渲染退出 0" 0 "$CR_RC"
    cr report "$RUN" --check
    check_eq "P4 恢复之后 --check 又退出 0" 0 "$CR_RC"
}

p5_tamper() {
    local dir f orig
    if [[ -z "${P1_RUN:-}" ]]; then notok "P5 改章文字表一个字节后退出 12" "P1 left no finished run to tamper with"; return 0; fi
    SCN=P5
    use_home4 "$WORK/home/p1" ok ok ok
    RUN="$P1_RUN"; dir="$WORK/home/p1/$P1_RUN"; f="$dir/narrative.tsv"
    if [[ ! -s "$f" ]]; then notok "P5 改章文字表一个字节后退出 12" "missing or empty: $f"; return 0; fi
    cr report "$RUN"; check_eq "P5 改之前 report 退出 0" 0 "$CR_RC"
    orig="$WORK/p5_narr.tsv"; cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "1" ? "2" : "1")' "$f"
    cr report "$RUN"
    check_eq "P5 改 narrative.tsv 一个字节后 report 退出 12" 12 "$CR_RC"
    check_re "P5 改 narrative.tsv 一个字节后 report 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr report "$RUN" --check
    check_eq "P5 改 narrative.tsv 一个字节后 --check 退出 12" 12 "$CR_RC"
    cr next "$RUN"
    check_eq "P5 改 narrative.tsv 一个字节后 next 退出 12" 12 "$CR_RC"
    cr narrative "$RUN" set --chapter 1 --text "往被改过的账本里写"
    check_eq "P5 改 narrative.tsv 一个字节后写命令退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    cr report "$RUN"; check_eq "P5 恢复之后 report 又退出 0" 0 "$CR_RC"
}

p6_rest() {
    local skill text out rc
    SCN=P6
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "P6 SKILL.md 写明了报告阶段怎么走" "missing: $skill"; else
        text="$(cat "$skill")"
        closure="$(closure_text "$skill")"
        check_re "P6 闭包写了渲染报告的命令" 'crypto_research_ctl\.sh report |`report[` ]' "$closure"
        check_re "P6 闭包写了登记章文字的命令" 'crypto_research_ctl\.sh narrative |`narrative[` ]' "$closure"
        check_re "P6 闭包写了登记执行卡的命令" 'crypto_research_ctl\.sh execution |`execution[` ]' "$closure"
        check_nore "P6 SKILL.md 阶段表里报告这一行不再是未实现" '^\|[^|]*报告[^|]*\|.*未实现' "$text"
        check_re "P6 闭包写了报告完成这个停点" '报告完成' "$closure"
        check_re "P6 SKILL.md 仍写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "P6 SKILL.md 仍写了联网冒烟命令" '冒烟' "$text"
        check_re "P6 SKILL.md 仍写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
    fi
    text="$(cat "$CR_ROOT/references/report.md" 2>/dev/null)"
    check_re "P6 references/report.md 写了占位引用怎么写" '占位引用' "$text"
    check_re "P6 references/report.md 写了报告闸门" '报告闸门' "$text"
    text="$(cat "$CR_ROOT/references/ledger.md" 2>/dev/null)"
    check_has "P6 references/ledger.md 写了 narrative.tsv" "narrative.tsv" "$text"
    check_has "P6 references/ledger.md 写了执行卡行" "execution" "$text"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "P6 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）"
    else
        notok "P6 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    cr version
    check_eq "P6 version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R6_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r6_report.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
build_kit4
build_kit6
if [[ "${1:-}" == --selftest ]]; then
    selftest6
else
    p1_main; P1_RUN="$RUN"
    p2_z_high
    p3_other_price
    p4_forged
    p5_tamper
    p6_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
