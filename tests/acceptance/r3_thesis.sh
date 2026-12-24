#!/usr/bin/env bash
# tests/acceptance/r3_thesis.sh — the acceptance probe of roadmap stage R3 (论点阶段).
#   bash tests/acceptance/r3_thesis.sh              run from any directory
#   bash tests/acceptance/r3_thesis.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 and R2 probes read-only: sourcing tests/acceptance/r2_fundamentals.sh with CR_R2_LIB=1
# gives their assertion helpers, entry runners, ledger readers, fixtures, fetch stubs and oracles. On top of
# those this file carries:
#   - fixture_refs: the export of one real research run, four confirmed claims exactly as research_ctl.sh
#     export-refs printed them (sha256 below). How it was produced is written next to it.
#   - stub3.sh: the stand-in for research_ctl.sh. It answers init, run and export-refs the way the entry
#     does; STUB3_MODE chooses what export-refs does (ok: the fixture | empty | gate | crash).
#   - oracle3.pl: it matches the claims the probe registered to the fixture rows by their text and computes
#     the rows the import must leave behind. It shares nothing with scripts/.
# The research entry is replaced through the variable the design names (CRYPTO_RESEARCH_RESEARCH); the real
# ~/.agents/skills is never read (HOME is the probe's temporary directory).
# Scenarios (one research home each; the scope, market and fundamentals stages run first every time):
#   T1 happy path          after 基本面完成 next gives verify; verify opens a light research run under the run
#                          directory and imports the confirmed claims with their research reference, keeps the
#                          quote check and independence values and flags the unchecked and the non-attested;
#                          next gives the thesis gate; theses, signposts and catalysts land in judgments.tsv
#                          as registered; the gate passes once every thesis has a signpost and cites confirmed
#                          claims; next gives DONE or a later stage's command
#   T2 gates               --done before verify; a thesis that cites nothing, an unknown claim or fact, an empty
#                          or tab-bearing text; a signpost missing its observable, threshold or timing, or under
#                          an unknown thesis; a catalyst without date, source or text, with an unknown impact
#                          or a malformed date; a drop without a reason or of an unknown thesis: refused,
#                          nothing written; verify lists the rows it could not match; a thesis citing only
#                          unverified claims cannot pass; nothing active cannot pass either
#   T3 research absent     the entry the variable names does not exist, then the default path: verify exits 0,
#                          the ledger says 核验源不可用 with the reason, claims stay 未核验, a thesis citing
#                          them passes the gate, and the gate writes 检索范围内未发现 for the catalysts
#   T4 export fails        research's VERIFY GATE (exit 3), then a crash (exit 2): verify exits 0, the ledger
#                          says 核验源不可用 with the exit code and research's own first line, the gate passes
#   T5 nothing confirmed   research answers but exports no row: verify exits 3, next still gives verify, the
#                          gate refuses; with no unverified claim at all verify exits 3 and calls nobody
#   T6 tamper              one byte changed in judgments.tsv: facts, verify and every write exit 12
#   T7 rest                SKILL.md, references/thesis.md, the design's variable, unit cases, version
shopt -s nullglob
export LC_ALL=C
# CR_R2_LIB=1 makes the R2 probe (and through it the R1 probe) define its functions and stop before its scenarios
# shellcheck source=r2_fundamentals.sh
CR_R2_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r2_fundamentals.sh"
unset CR_R2_LIB

# ---------------------------------------------------------------- the fixture: the export of a real research run

RID='r9346897fdc46391b'
FIXTURE_SHA='51aced17d8c1b851600b4136bd7ab1a5a9c696c9e433a12e24be11699fab0d53'

# How the fixture was produced (2026-12-08T17:18Z to 17:40Z UTC): in an empty git repository,
# `research_ctl.sh init <dir> "<question>" light`, two angles, three real sources (the HIP-1 page of the
# official docs, the OKX Learn article on the buyback, the BuyHype page on the Assistance Fund), four
# central claims, then `verify done` and `export-refs`. Research records who cast the votes: c01, c02 and
# c04 carry two votes each, cast by two independent subagents that each checked the original page (so
# attested); the two votes on c03 were cast by the driver (RESEARCH_VOTER=self, so self); c04 was
# registered with RESEARCH_NO_FETCH=1, so its quote is unchecked. The columns are the nine of export-refs:
# run id, claim id, source id, URL, source quality, quote check, independence, claim, quote.
fixture_refs() { # the bytes of that export, unchanged
    cat <<'FIXTURE'
r9346897fdc46391b	c01	s01	https://hyperliquid.gitbook.io/hyperliquid-docs/hyperliquid-improvement-proposals-hips/hip-1-native-token-standard	primary	ok	attested	HIP-1 是一个供应量有上限的同质化代币标准	HIP-1 is a capped supply fungible token standard.
r9346897fdc46391b	c02	s01	https://hyperliquid.gitbook.io/hyperliquid-docs/hyperliquid-improvement-proposals-hips/hip-1-native-token-standard	primary	ok	attested	使用 USDC 以外的报价代币时，手续费发给 Assistance Fund	For other quote tokens besides USDC, the fees are sent to the Assistance Fund.
r9346897fdc46391b	c03	s02	https://www.okx.com/learn/hype-token-buyback-strategy-crypto	secondary	ok	self	OKX 称 Hyperliquid 把 97% 的交易手续费用于系统性回购，形成通缩机制	By allocating an impressive 97% of trading fees toward systematic buybacks, Hyperliquid has created a deflationary mechanism that reduces the circulating supply of HYPE tokens.
r9346897fdc46391b	c04	s03	https://buyhype.org/hyperliquid-assistance-fund	secondary	unchecked	attested	Hyperliquid 的协议收入来自永续合约与现货交易的手续费	Hyperliquid earns real protocol revenue from perpetual and spot trading fees.
FIXTURE
}

# The claims the probe registers, in the order that gives them ids unlike the fixture's (c01 is research
# c03, …): four are rows of the fixture, one is in no row and must stay 未核验.
T_OKX='OKX 称 Hyperliquid 把 97% 的交易手续费用于系统性回购，形成通缩机制'  # research c03, independence self
T_HIP='HIP-1 是一个供应量有上限的同质化代币标准'                            # research c01
T_OFF='回购开关存在，2026 年没有开启'                                        # in no row of the fixture
T_REV='Hyperliquid 的协议收入来自永续合约与现货交易的手续费'                  # research c04, quote unchecked
T_AF='使用 USDC 以外的报价代币时，手续费发给 Assistance Fund'                # research c02
TH1='HYPE 的供应有上限，协议又把交易手续费持续用于回购，持有者面对的是通缩而不是通胀'
TH2='协议收入来自永续与现货的手续费，随交易活跃度起落'
TH3='回购开关即将开启'
OBS1='DefiLlama 上 hyperliquid 的近 30 天协议费用'; THR1='低于 1 亿美元'; AT1='每月 5 日公布后'
OBS2='hyperliquid 的近 30 天协议收入'; THR2='低于 9000 万美元'; AT2='每月 5 日公布后'
EV1='团队份额首次解锁 860 万枚'; EV2='美联储 12 月议息会议'

# ---------------------------------------------------------------- this stage's own readers

TAB=$'\t'
check_has() { # <name> <fixed string> <text>: the text contains the string somewhere
    if [[ "$3" == *"$2"* ]]; then ok "$1"; else notok "$1" "want somewhere: $2"; excerpt "$3"; fi
}
check_hasnt() { # <name> <fixed string> <text>: the text does not contain the string
    if [[ "$3" == *"$2"* ]]; then notok "$1" "want nowhere: $2"; excerpt "$3"; else ok "$1"; fi
}
jrow() { awk -F'\t' -v k="$2" '$1 == k { print; exit }' "$1/judgments.tsv" 2>/dev/null; }               # <run dir> <id>
jcol() { awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/judgments.tsv" 2>/dev/null; }  # <run dir> <id> <column>
jrows() { awk -F'\t' -v t="$2" '$2 == t' "$1/judgments.tsv" 2>/dev/null; }                               # <run dir> <type>
cid() { awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/claims.tsv" 2>/dev/null; }      # <run dir> <claim id> <column>
srow() { awk -F'\t' -v k="$2" '$1 == k { print $2; exit }' "$1/state.tsv" 2>/dev/null; }                # <run dir> <state key>
stub_calls() { awk -F'\t' -v s="$1" '$1 == s' "$STUB3_LOG" 2>/dev/null; }                                 # <subcommand>
sha256_of() { perl -MDigest::SHA -e 'open my $h, "<:raw", $ARGV[0] or exit 2; local $/; my $t = <$h> // ""; print Digest::SHA::sha256_hex($t)' -- "$1"; }
oracle3() { # <registered texts> [output file]: the rows the import must leave, one a claim: id, status, reference, quote check, independence, flag
    local out="${2:-$WORK/exp3.tsv}"
    perl "$WORK/oracle3.pl" "$WORK/fixture/export-refs.tsv" "$1" "$out" 2>&1 && cat "$out"
}

check_claims3() { # <tag> <run dir> <expected>: ten columns; every registered claim exactly as the oracle expects
    local tag="$1" dir="$2" exp="$3" f="$2/claims.tsv" id a b c d e
    if [[ ! -s "$f" ]]; then notok "$tag claims.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag claims.tsv 有行"
    check_eq "$tag verify 之后 claims.tsv 每行十列" "" "$(awk -F'\t' 'NF != 10 { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag claims.tsv 的编号不重复" "" "$(awk -F'\t' '{ n[$1]++ } END { for (k in n) if (n[k] > 1) print k }' "$f" | sort | paste -sd, -)"
    while IFS=$'\t' read -r id a b c d e; do
        [[ -n "$id" ]] || continue
        check_eq "$tag 主张 $id 的核验状态" "$a" "$(cid "$dir" "$id" 6)"
        check_eq "$tag 主张 $id 的核验引用" "$b" "$(cid "$dir" "$id" 7)"
        check_eq "$tag 主张 $id 的引句核对" "$c" "$(cid "$dir" "$id" 8)"
        check_eq "$tag 主张 $id 的独立性" "$d" "$(cid "$dir" "$id" 9)"
        check_eq "$tag 主张 $id 的标注" "$e" "$(cid "$dir" "$id" 10)"
    done < "$exp"
}

check_judgments() { # <tag> <run dir>: thirteen columns, ids of their kind, unique; every signpost under a registered thesis; every cited claim present
    local tag="$1" f="$2/judgments.tsv" bad
    if [[ ! -s "$f" ]]; then notok "$tag judgments.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag judgments.tsv 有行"
    check_eq "$tag judgments.tsv 每行十三列" "" "$(awk -F'\t' 'NF != 13 { print $1 }' "$f" | paste -sd, -)"
    bad="$(awk -F'\t' '($2 == "thesis" && $1 !~ /^t[0-9][0-9]$/) || ($2 == "signpost" && $1 !~ /^s[0-9][0-9]$/) || ($2 == "catalyst" && $1 !~ /^e[0-9][0-9]$/) || $2 !~ /^(thesis|signpost|catalyst)$/ { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag judgments.tsv 的编号跟着类型走" "" "$bad"
    check_eq "$tag judgments.tsv 的编号不重复" "" "$(awk -F'\t' '{ n[$1]++ } END { for (k in n) if (n[k] > 1) print k }' "$f" | sort | paste -sd, -)"
    bad="$(awk -F'\t' 'NR == FNR { if ($2 == "thesis") t[$1] = 1; next } $2 == "signpost" && !t[$3] { print $1 }' "$f" "$f" | paste -sd, -)"
    check_eq "$tag 每个路标挂在一条已登记的论点上" "" "$bad"
    bad="$(awk -F'\t' 'NR == FNR { c[$1] = 1; next } $2 == "thesis" { n = split($11, a, ";"); for (i = 1; i <= n; i++) if (a[i] ~ /^c[0-9][0-9]$/ && !c[a[i]]) print $1 ":" a[i] }' "$2/claims.tsv" "$f" | paste -sd, -)"
    check_eq "$tag 论点引用的主张编号都在主张表里" "" "$bad"
}

check_jrow() { # <name> <run dir> <id> <expected columns 3 to 12, tab separated>: one judgment row as registered
    check_eq "$1" "$3$TAB$4" "$(jrow "$2" "$3" | cut -f1-12)"
}

# ---------------------------------------------------------------- this stage's own machinery

build_kit3() { # the research export fixture, the stand-in for research_ctl.sh and the oracle of this stage
    mkdir -p "$WORK/fixture"
    fixture_refs > "$WORK/fixture/export-refs.tsv"
    cat > "$WORK/stub3.sh" <<'STUB3'
#!/usr/bin/env bash
# stub3.sh — the stand-in for research_ctl.sh, the entry of the research skill. The arguments are the ones
# crypto-research hands over: <subcommand> <dir> [more]. STUB3_MODE picks what export-refs does: ok (default:
# the fixture) | empty (exit 0, no rows) | gate (exit 3, the VERIFY GATE of research) | crash (exit 2).
# STUB3_FIXTURE is the file ok replays. Every call is noted in STUB3_LOG, one line a call, tab separated
# (subcommand, dir, question, profile); a line break inside the question becomes the two characters \n.
set -u
sub="${1:-}"; dir="${2:-}"
note() { printf '%s\t%s\t%s\t%s\n' "$sub" "$dir" "${1//$'\n'/\\n}" "${2:-}" >> "$STUB3_LOG"; }
# the entry of research refuses a directory that does not exist, before it looks at anything else
[[ -n "$sub" && -d "$dir" ]] || { echo "error: directory '${dir:-}' not found" >&2; exit 2; }
base="$dir/docs/.local/research"
case "$sub" in
    init) # research_ctl.sh init <dir> "<question>" light: a run id, the question sealed with it
        note "${3:-}" "${4:-}"
        mkdir -p "$base" || exit 2
        printf '%s\n' 'r9346897fdc46391b' > "$base/run.id" || exit 2
        printf '%s\n' "${3:-}" > "$base/question.txt" || exit 2
        printf 'started: 2026-12-08T17:18:00Z\nrun id: r9346897fdc46391b\nquestion: %s\n' "${3:-}"
        exit 0 ;;
    export-refs)
        note "" ""
        [[ -f "$base/run.id" ]] || { echo "error: no research run in $dir (init first)" >&2; exit 2; }
        case "${STUB3_MODE:-ok}" in
            ok) cat "$STUB3_FIXTURE"; exit 0 ;;
            empty) exit 0 ;;
            gate) echo "VERIFY GATE: 2 claim(s) on the verify list lack a verdict: nothing is exported until research_ctl.sh verify done passes" >&2; exit 3 ;;
            crash) echo "stub: export exploded" >&2; exit 2 ;;
            *) echo "stub: unknown STUB3_MODE ${STUB3_MODE:-}" >&2; exit 2 ;;
        esac ;;
    run)
        note "" ""
        if [[ -f "$base/run.id" ]]; then cat "$base/run.id"; exit 0; fi
        echo "error: no research run in $dir" >&2; exit 1 ;;
    status|resume) note "" ""; echo "stub: $sub"; exit 0 ;;
    *) echo "usage: stub3.sh init <dir> \"<question>\" light | export-refs <dir> | run <dir>" >&2; exit 2 ;;
esac
STUB3
    cat > "$WORK/oracle3.pl" <<'PERL_ORACLE3'
#!/usr/bin/perl
# oracle3.pl <fixture> <registered texts> <out> — what the import must leave in claims.tsv, computed here and
# nowhere else. <registered texts> holds the text of each claim the probe registered, one a line, in
# registration order (their ids are c01, c02, ...). A claim matches a fixture row when its text equals the
# row's claim (column 8) byte for byte. Output, one line a claim: id, status, reference, quote check,
# independence, flag. The flag names what is not clean: a quote that was not checked, votes that were not
# cast independently; a claim with nothing to flag has "-".
use strict; use warnings;
my ($fx, $reg, $out) = @ARGV;
open my $h, '<', $fx or die "oracle3: $fx: $!\n";
my @rows = map { chomp; [split /\t/, $_, -1] } <$h>;
close $h;
open $h, '<', $reg or die "oracle3: $reg: $!\n";
my @texts = map { chomp; $_ } <$h>;
close $h;
my @exp;
for my $i (0 .. $#texts) {
    my ($id, $text) = (sprintf('c%02d', $i + 1), $texts[$i]);
    my ($m) = grep { $_->[7] eq $text } @rows;
    if (!$m) { push @exp, [$id, '未核验', '-', '-', '-', '-']; next }
    my @flag;
    push @flag, '引句未核对' unless $m->[5] eq 'ok';
    push @flag, '非独立核验（' . $m->[6] . '）' unless $m->[6] eq 'attested';
    push @exp, [$id, '已确认', 'research:' . $m->[0] . '/' . $m->[1], $m->[5], $m->[6], @flag ? join('；', @flag) : '-'];
}
open my $o, '>', $out or die "oracle3: $out: $!\n";
print {$o} join("\t", @$_), "\n" for @exp;
close $o;
PERL_ORACLE3
    # the fixture is this probe's ground truth: a byte that drifted stops the probe, it does not soften it
    [[ "$(sha256_of "$WORK/fixture/export-refs.tsv")" == "$FIXTURE_SHA" ]] || { echo "cannot run: the research export fixture in this file is not the recorded one (sha256)" >&2; exit 2; }
}

use_home3() { # <home> <market variant> <fundamentals variant> [what export-refs does]: the R2 home plus this stage's kit
    use_home2 "$1" "$2" "$3"
    export STUB3_MODE="${4:-ok}" STUB3_FIXTURE="$WORK/fixture/export-refs.tsv" STUB3_LOG="$WORK/stub3.log"
    : > "$STUB3_LOG"
    export CRYPTO_RESEARCH_RESEARCH="bash $WORK/stub3.sh"
}

to_fundamentals_done() { # after do_init: scope, market and the script part of fundamentals; exit 1 when one of them failed
    to_market_done || return 1
    do_next
    check_re "$SCN next 的第三条指令进基本面阶段" '^NEXT: .* fundamentals ' "$NEXT_LAST"
    do_cmd
    check_eq "$SCN 没给协议标识时基本面退出 3" 3 "$CMD_RC"
    cr fundamentals "$RUN" --llama hyperliquid --basis "defillama.com/protocol/hyperliquid 的地址栏"
    check_eq "$SCN 基本面脚本部分退出 0" 0 "$CR_RC"
}
fund_gate() { # fundamentals --done; fill any missing topic with an explicit 检索范围内未发现 claim
    local f="$CRYPTO_RESEARCH_HOME/$RUN" t
    for t in inflation unlocks value_capture; do
        if ! awk -F'\t' -v topic="$t" '$2 == topic { found = 1 } END { exit !found }' "$f/claims.tsv" 2>/dev/null; then
            cr claim "$RUN" add --topic "$t" --text "检索范围内未发现" --source "https://docs.example/missing-$t"
            check_eq "$SCN 补登记 $t 主张退出 0" 0 "$CR_RC"
        fi
    done
    cr fundamentals "$RUN" --done
    check_eq "$SCN 基本面闸门退出 0" 0 "$CR_RC"
}
reg() { # <topic> <text> <source path>: registers one claim and notes its text for the oracle, in registration order
    cr claim "$RUN" add --topic "$1" --text "$2" --source "https://docs.example/$3"
    check_eq "$SCN 登记主张退出 0" 0 "$CR_RC"
    printf '%s\n' "$2" >> "$REG_TXT"
}
last_line() { printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | tail -n 1; }

selftest3() { # this probe's own machinery must be right before its red can mean anything
    local out rc d="$WORK/self3" fx="$WORK/fixture/export-refs.tsv" exp="$WORK/self3_exp.tsv" tab=$'\t' t
    check_eq "自检：夹具的 sha256 与文件里记的一致" "$FIXTURE_SHA" "$(sha256_of "$fx")"
    check_eq "自检：夹具有四行" 4 "$(grep -c . "$fx")"
    check_eq "自检：夹具每行九列" "" "$(awk -F'\t' 'NF != 9 { print NR }' "$fx" | paste -sd, -)"
    check_eq "自检：夹具的运行编号都是那一个" "$RID" "$(cut -f1 "$fx" | sort -u | paste -sd, -)"
    check_eq "自检：夹具的主张编号是 c01 到 c04" "c01,c02,c03,c04" "$(cut -f2 "$fx" | paste -sd, -)"
    for t in "$T_HIP" "$T_AF" "$T_OKX" "$T_REV"; do
        check_eq "自检：探针登记的主张文本与夹具里的逐字相同（${t:0:12}…）" 1 "$(awk -F'\t' -v t="$t" '$8 == t { n++ } END { print n + 0 }' "$fx")"
    done
    check_eq "自检：探针留着一条不在夹具里的主张文本" 0 "$(awk -F'\t' -v t="$T_OFF" '$8 == t { n++ } END { print n + 0 }' "$fx")"
    # the stand-in
    export STUB3_LOG="$WORK/self3_stub.log" STUB3_FIXTURE="$fx"
    : > "$STUB3_LOG"
    rm -rf "$d"; mkdir -p "$d"
    out="$(STUB3_MODE=ok bash "$WORK/stub3.sh" export-refs "$d/nowhere" 2>&1 )"; rc=$?
    check_eq "自检：替身对不存在的目录退出 2（与 research 的入口一致）" 2 "$rc"
    out="$(STUB3_MODE=ok bash "$WORK/stub3.sh" export-refs "$d" 2>&1 )"; rc=$?
    check_nore "自检：替身在没有 research 运行时导出失败（退出非 0）" '^0$' "$rc"
    out="$(bash "$WORK/stub3.sh" init "$d" "问题一行
问题两行" light 2>&1 )"; rc=$?
    check_eq "自检：替身 init 退出 0" 0 "$rc"
    check_has "自检：替身 init 打印运行编号" "run id: $RID" "$out"
    check_eq "自检：替身 init 写下 research 的运行编号" "$RID" "$(tr -d '[:space:]' < "$d/docs/.local/research/run.id" 2>/dev/null)"
    check_eq "自检：替身把调用记进了日志（换行转义成两个字符）" "init${tab}$d${tab}问题一行\\n问题两行${tab}light" "$(sed -n 2p "$STUB3_LOG")"
    STUB3_MODE=ok bash "$WORK/stub3.sh" export-refs "$d" > "$WORK/self3_out.tsv" 2>&1; rc=$?
    check_eq "自检：替身在 ok 时导出退出 0" 0 "$rc"
    cmp -s "$WORK/self3_out.tsv" "$fx"; check_eq "自检：替身回放的正是夹具（逐字节）" 0 "$?"
    out="$(STUB3_MODE=empty bash "$WORK/stub3.sh" export-refs "$d" 2>&1 )"; rc=$?
    check_eq "自检：替身在 empty 时退出 0 且没有行" "0 " "$rc $out"
    out="$(STUB3_MODE=gate bash "$WORK/stub3.sh" export-refs "$d" 2>&1 )"; rc=$?
    check_eq "自检：替身在 gate 时退出 3" 3 "$rc"
    check_re "自检：gate 的输出是 research 的核验门禁" 'VERIFY GATE' "$out"
    out="$(STUB3_MODE=crash bash "$WORK/stub3.sh" export-refs "$d" 2>&1 )"; rc=$?
    check_eq "自检：替身在 crash 时退出 2" 2 "$rc"
    check_re "自检：crash 的输出带着原因" 'exploded' "$out"
    out="$(bash "$WORK/stub3.sh" verify "done" "$d" 2>&1 )"; rc=$?
    check_eq "自检：替身不认识的子命令退出 2" 2 "$rc"
    check_eq "自检：替身把六次认识的调用各记了一行" 6 "$(grep -c . "$STUB3_LOG")"
    # the oracle against a result written by hand
    printf '%s\n' "$T_OKX" "$T_OFF" "$T_HIP" "$T_REV" > "$WORK/self3_reg.txt"
    check_eq "自检：oracle3 跑得通" 0 "$(oracle3 "$WORK/self3_reg.txt" "$exp" >/dev/null; echo $?)"
    printf '%s\n' "c01${tab}已确认${tab}research:$RID/c03${tab}ok${tab}self${tab}非独立核验（self）" \
        "c02${tab}未核验${tab}-${tab}-${tab}-${tab}-" \
        "c03${tab}已确认${tab}research:$RID/c01${tab}ok${tab}attested${tab}-" \
        "c04${tab}已确认${tab}research:$RID/c04${tab}unchecked${tab}attested${tab}引句未核对" > "$WORK/self3_want.tsv"
    cmp -s "$exp" "$WORK/self3_want.tsv"; check_eq "自检：oracle3 的结果与手写的期望逐字节相同" 0 "$?"
    # the readers against ledgers written by hand: one right, each wrong one in one way
    mkdir -p "$d/ok" "$d/w1" "$d/w2" "$d/w3" "$d/j_ok" "$d/j_w1" "$d/j_w2" "$d/j_w3"
    awk -F'\t' -v OFS='\t' '{ print $1, "inflation", "text-" $1, "https://docs.example/x", "-", $2, $3, $4, $5, $6 }' "$WORK/self3_want.tsv" > "$d/ok/claims.tsv"
    sed 's/非独立核验（self）/-/' "$d/ok/claims.tsv" > "$d/w1/claims.tsv"
    perl -pe 's{/c03\t}{/c02\t}' "$d/ok/claims.tsv" > "$d/w2/claims.tsv"
    awk -F'\t' 'BEGIN { OFS = "\t" } { NF = 9; print }' "$d/ok/claims.tsv" > "$d/w3/claims.tsv"
    out="$( ( check_claims3 自检 "$d/ok" "$exp" ) 2>&1 )"; check_nore "自检：check_claims3 放过一份对的账本" '^not ok' "$out"
    for t in w1 w2 w3; do
        out="$( ( check_claims3 自检 "$d/$t" "$exp" ) 2>&1 )"
        check_re "自检：check_claims3 查出 $t 这份错的账本" '^not ok' "$out"
    done
    cp "$d/ok/claims.tsv" "$d/j_ok/claims.tsv"; cp "$d/ok/claims.tsv" "$d/j_w1/claims.tsv"; cp "$d/ok/claims.tsv" "$d/j_w2/claims.tsv"; cp "$d/ok/claims.tsv" "$d/j_w3/claims.tsv"
    printf '%s\n' "t01${tab}thesis${tab}-${tab}论点一${tab}-${tab}-${tab}-${tab}-${tab}-${tab}-${tab}c03;c01${tab}-${tab}2026-12-09T00:00:00Z" \
        "s01${tab}signpost${tab}t01${tab}-${tab}近 30 天费用${tab}低于 1 亿${tab}每月 5 日${tab}-${tab}-${tab}-${tab}t01${tab}-${tab}2026-12-09T00:00:01Z" \
        "e01${tab}catalyst${tab}-${tab}解锁${tab}-${tab}-${tab}-${tab}2027-01-15${tab}https://docs.example/u${tab}high${tab}-${tab}-${tab}2026-12-09T00:00:02Z" > "$d/j_ok/judgments.tsv"
    awk -F'\t' 'BEGIN { OFS = "\t" } { NF = 12; print }' "$d/j_ok/judgments.tsv" > "$d/j_w1/judgments.tsv"
    sed 's/signpost\tt01\t/signpost\tt09\t/' "$d/j_ok/judgments.tsv" > "$d/j_w2/judgments.tsv"
    sed 's/c03;c01/c03;c99/' "$d/j_ok/judgments.tsv" > "$d/j_w3/judgments.tsv"
    out="$( ( check_judgments 自检 "$d/j_ok" ) 2>&1 )"; check_nore "自检：check_judgments 放过一份对的账本" '^not ok' "$out"
    for t in j_w1 j_w2 j_w3; do
        out="$( ( check_judgments 自检 "$d/$t" ) 2>&1 )"
        check_re "自检：check_judgments 查出 $t 这份错的账本" '^not ok' "$out"
    done
    out="$( ( check_jrow 自检 "$d/j_ok" t01 "thesis${tab}-${tab}论点一${tab}-${tab}-${tab}-${tab}-${tab}-${tab}-${tab}c03;c01${tab}-" ) 2>&1 )"
    check_nore "自检：check_jrow 放过一行照登记入账的论点" '^not ok' "$out"
    out="$( ( check_jrow 自检 "$d/j_ok" t01 "thesis${tab}-${tab}论点二${tab}-${tab}-${tab}-${tab}-${tab}-${tab}-${tab}c03;c01${tab}-" ) 2>&1 )"
    check_re "自检：check_jrow 查出内容被改过的论点" '^not ok' "$out"
}

# ---------------------------------------------------------------- scenarios

t1_happy_path() {
    local home="$WORK/home/t1" f exp q t id
    SCN=T1
    use_home3 "$home" ok ok ok
    REG_TXT="$WORK/reg_t1.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$home/$RUN"
    reg value_capture "$T_OKX" okx     # c01: research c03, its votes cast by the driver
    reg inflation "$T_HIP" hip         # c02: research c01
    reg value_capture "$T_OFF" switch  # c03: in no row of the fixture, so it stays 未核验
    reg value_capture "$T_REV" buyhype # c04: research c04, its quote unchecked
    reg value_capture "$T_AF" hip      # c05: research c02
    fund_gate
    check_eq "T1 核验之前 claims.tsv 每行六列" "" "$(awk -F'\t' 'NF != 6 { print $1 }' "$f/claims.tsv" | paste -sd, -)"
    check_eq "T1 核验之前账本里没有 judgments.tsv" "" "$(ls "$f/judgments.tsv" 2>/dev/null)"
    do_next
    check_re "T1 基本面完成后 next 给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T1 verify 退出 0" 0 "$CMD_RC"
    # check_claims3 reads the expected rows from a file: the oracle's output as text would be taken for a file name
    exp="$WORK/exp3_t1.tsv"; oracle3 "$REG_TXT" "$exp" >/dev/null
    check_claims3 "T1 核验之后" "$f" "$exp"
    check_eq "T1 已确认的主张带 research 引用" "research:$RID/c03" "$(cid "$f" c01 7)"
    check_eq "T1 引句核对一栏的原值保留" "unchecked" "$(cid "$f" c04 8)"
    check_eq "T1 独立性一栏的原值保留" "self" "$(cid "$f" c01 9)"
    check_eq "T1 引句未核对的主张在账本里有标注" "引句未核对" "$(cid "$f" c04 10)"
    check_eq "T1 独立性不是 attested 的主张在账本里有标注" "非独立核验（self）" "$(cid "$f" c01 10)"
    check_eq "T1 两条都过的主张没有标注" "-" "$(cid "$f" c02 10)"
    check_eq "T1 不在夹具里的主张仍是未核验" "未核验" "$(cid "$f" c03 6)"
    check_eq "T1 research 被调用了一次 init" 1 "$(stub_calls init | grep -c .)"
    check_eq "T1 research 被调用了一次 export-refs" 1 "$(stub_calls export-refs | grep -c .)"
    check_eq "T1 开的是轻档" "light" "$(stub_calls init | cut -f4)"
    check_eq "T1 research 的运行目录是本运行目录下的 research/" "$f/research" "$(stub_calls init | cut -f2)"
    q="$(stub_calls init | cut -f3)"
    for t in "$T_OKX" "$T_HIP" "$T_OFF" "$T_REV" "$T_AF"; do
        check_has "T1 research 的问题列出了待核验的主张：${t:0:12}…" "$t" "$q"
    done
    # unlocks was filled by fund_gate as 检索范围内未发现; verify question lists all 未核验 rows including it
    check_eq "T1 state.tsv 记着核验结果" "ok（非独立）" "$(srow "$f" thesis_verify)"
    check_has "T1 verify 的输出点名 research 的运行编号" "$RID" "$CMD_OUT"
    check_re "T1 verify 的输出列出了导入的主张与引用" "c01.*research:$RID/c03|research:$RID/c03.*c01" "$CMD_OUT"
    cr facts "$RUN"
    check_eq "T1 开了 research 子运行之后 facts 仍退出 0" 0 "$CR_RC"
    cr verify "$RUN"
    check_eq "T1 verify 重复执行退出 0" 0 "$CR_RC"
    check_eq "T1 重复执行不再 init" 1 "$(stub_calls init | grep -c .)"
    check_claims3 "T1 重复核验之后" "$f" "$exp"
    cr claim "$RUN" add --topic unlocks --text "2027 年 1 月解锁 860 万枚" --source "https://docs.example/unlock" --date 2027-01
    check_eq "T1 核验之后登记的主张退出 0" 0 "$CR_RC"
    check_eq "T1 核验之后登记的主张也带十列" 10 "$(awk -F'\t' '$3 == "2027 年 1 月解锁 860 万枚" { print NF; exit }' "$f/claims.tsv")"
    check_eq "T1 核验之后登记的主张是未核验" "未核验" "$(awk -F'\t' '$3 == "2027 年 1 月解锁 860 万枚" { print $6; exit }' "$f/claims.tsv")"
    do_next
    check_re "T1 核验之后 next 给论点阶段的闸门" '^NEXT: .* thesis .* --done' "$NEXT_LAST"
    cr thesis "$RUN" --done
    check_eq "T1 一条论点都没有时闸门退出 3" 3 "$CR_RC"
    check_has "T1 没有论点时闸门说明缺什么" "论点" "$CR_OUT"
    cr thesis "$RUN" add --text "$TH1" --claims c02,c01,c05 --facts fees_30d,tvl
    check_eq "T1 登记第一条论点退出 0" 0 "$CR_RC"
    check_eq "T1 登记论点打印编号" "t01" "$(last_line "$CR_OUT")"
    cr thesis "$RUN" add --text "$TH2" --claims c04,c03
    check_eq "T1 登记第二条论点退出 0" 0 "$CR_RC"
    cr thesis "$RUN" add --text "$TH3" --claims c03
    check_eq "T1 只引用未核验主张的论点可以登记" 0 "$CR_RC"
    check_eq "T1 第三条论点的编号是 t03" "t03" "$(last_line "$CR_OUT")"
    cr thesis "$RUN" list
    check_eq "T1 thesis list 退出 0" 0 "$CR_RC"
    for t in "$TH1" "$TH2" "$TH3"; do
        check_has "T1 thesis list 列出了登记的论点：${t:0:9}…" "$t" "$CR_OUT"
    done
    check_judgments "T1 登记" "$f"
    check_jrow "T1 t01 这一行照登记的样子入账" "$f" t01 "thesis${TAB}-${TAB}$TH1${TAB}-${TAB}-${TAB}-${TAB}-${TAB}-${TAB}-${TAB}c02;c01;c05;fees_30d;tvl${TAB}-"
    check_re "T1 t01 的登记时间是 UTC 时间戳" "^$TS_RE\$" "$(jcol "$f" t01 13)"
    cr thesis "$RUN" --done
    check_eq "T1 有论点缺路标时闸门退出 3" 3 "$CR_RC"
    for id in t01 t02 t03; do
        check_re "T1 闸门点名 $id 缺路标" "$id.*路标|路标.*$id" "$CR_OUT"
    done
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "T1 登记路标退出 0" 0 "$CR_RC"
    check_eq "T1 登记路标打印编号" "s01" "$(last_line "$CR_OUT")"
    cr signpost "$RUN" add --thesis t02 --observe "$OBS2" --threshold "$THR2" --at "$AT2"
    check_eq "T1 给第二条论点登记路标退出 0" 0 "$CR_RC"
    check_jrow "T1 s01 这一行照登记的样子入账" "$f" s01 "signpost${TAB}t01${TAB}-${TAB}$OBS1${TAB}$THR1${TAB}$AT1${TAB}-${TAB}-${TAB}-${TAB}t01${TAB}-"
    cr thesis "$RUN" --done
    check_eq "T1 还有论点只引用未核验主张时闸门退出 3" 3 "$CR_RC"
    check_re "T1 闸门点名只引用未核验主张的 t03" 't03.*未核验|未核验.*t03' "$CR_OUT"
    check_nore "T1 路标补齐的 t01 不再被点名" 't01' "$CR_OUT"
    check_nore "T1 路标补齐的 t02 不再被点名" 't02' "$CR_OUT"
    cr catalyst "$RUN" add --date 2027-01-15 --source "https://docs.example/unlock" --text "$EV1" --impact high
    check_eq "T1 登记催化退出 0" 0 "$CR_RC"
    check_eq "T1 登记催化打印编号" "e01" "$(last_line "$CR_OUT")"
    cr catalyst "$RUN" add --date 2026-12-18 --source "https://docs.example/fomc" --text "$EV2" --impact medium
    check_eq "T1 登记第二条催化退出 0" 0 "$CR_RC"
    check_jrow "T1 e01 这一行照登记的样子入账" "$f" e01 "catalyst${TAB}-${TAB}$EV1${TAB}-${TAB}unknown${TAB}-${TAB}2027-01-15${TAB}https://docs.example/unlock${TAB}high${TAB}-${TAB}-"
    cr thesis "$RUN" drop --thesis t03 --reason "引用的主张没有核验通过"
    check_eq "T1 撤回论点退出 0" 0 "$CR_RC"
    check_eq "T1 撤回的论点留在账本里，状态写明原因" "已撤回（引用的主张没有核验通过）" "$(jcol "$f" t03 12)"
    cr thesis "$RUN" --done
    check_eq "T1 撤回之后闸门退出 0" 0 "$CR_RC"
    check_has "T1 打印论点完成" "论点完成" "$CR_OUT"
    check_hasnt "T1 核验成功时完成输出不提源不可用" "源不可用" "$CR_OUT"
    check_eq "T1 state.tsv 记着论点阶段完成" "done" "$(srow "$f" thesis)"
    check_eq "T1 有催化时不代写" 0 "$(jrows "$f" catalyst | grep -c '检索范围内未发现')"
    check_judgments "T1 完成" "$f"
    do_next
    check_re "T1 之后 next 给 DONE 或后续阶段的命令" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$NEXT_LAST"
    case "$NEXT_LAST" in DONE:*) check_has "T1 DONE 写明论点完成" "论点完成" "$NEXT_OUT" ;; esac
    cr facts "$RUN"
    check_eq "T1 facts 仍退出 0" 0 "$CR_RC"
}

t2_gates() {
    local home="$WORK/home/t2" f before
    SCN=T2
    use_home3 "$home" ok ok ok
    REG_TXT="$WORK/reg_t2.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$home/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    cr thesis "$RUN" --done
    check_eq "T2 还没核验就 --done 退出 3" 3 "$CR_RC"
    check_has "T2 还没核验时闸门要先核验" "verify" "$CR_OUT"
    do_next
    check_re "T2 next 给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T2 verify 退出 0" 0 "$CMD_RC"
    oracle3 "$REG_TXT" "$WORK/exp3_t2.tsv" >/dev/null
    check_claims3 "T2 只登记了一条主张" "$f" "$WORK/exp3_t2.tsv"
    check_has "T2 verify 的输出说明有没匹配上的导出行" "未匹配" "$CMD_OUT"
    for t in c02 c03 c04; do
        check_has "T2 verify 的输出列出没匹配上的 research:$RID/$t" "research:$RID/$t" "$CMD_OUT"
    done
    cr thesis "$RUN" add --text "$TH1"
    check_eq "T2 既不引用主张也不引用事实是用法错误" 2 "$CR_RC"
    cr thesis "$RUN" add --text "$TH1" --claims c99
    check_eq "T2 引用不存在的主张编号退出 1" 1 "$CR_RC"
    cr thesis "$RUN" add --text "$TH1" --facts nosuchkey
    check_eq "T2 引用不存在的事实退出 1" 1 "$CR_RC"
    cr thesis "$RUN" add --text "" --claims c01
    check_eq "T2 空论点退出 1" 1 "$CR_RC"
    cr thesis "$RUN" add --text "$(printf 'a\tb')" --claims c01
    check_eq "T2 带制表符的论点退出 1" 1 "$CR_RC"
    check_eq "T2 被拒的论点一行都没写" "" "$(ls "$f/judgments.tsv" 2>/dev/null)"
    cr thesis "$RUN" add --text "$TH1" --claims c01
    check_eq "T2 合规的论点退出 0" 0 "$CR_RC"
    check_eq "T2 登记论点打印编号" "t01" "$(last_line "$CR_OUT")"
    before="$(cat "$f/judgments.tsv")"
    cr signpost "$RUN" add --thesis t01 --threshold "$THR1" --at "$AT1"
    check_eq "T2 缺观测量的路标退出 1" 1 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --at "$AT1"
    check_eq "T2 缺阈值的路标退出 1" 1 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1"
    check_eq "T2 缺时点的路标退出 1" 1 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "" --threshold "$THR1" --at "$AT1"
    check_eq "T2 观测量为空的路标退出 1" 1 "$CR_RC"
    cr signpost "$RUN" add --thesis t09 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "T2 路标引用不存在的论点退出 1" 1 "$CR_RC"
    cr catalyst "$RUN" add --source "https://docs.example/x" --text "升级" --impact high
    check_eq "T2 缺日期的催化退出 1" 1 "$CR_RC"
    cr catalyst "$RUN" add --date 2027-01-15 --text "升级" --impact high
    check_eq "T2 缺来源的催化退出 1" 1 "$CR_RC"
    cr catalyst "$RUN" add --date 2027-01-15 --source "https://docs.example/x" --impact high
    check_eq "T2 缺事件文本的催化退出 1" 1 "$CR_RC"
    cr catalyst "$RUN" add --date 2027-01-15 --source "https://docs.example/x" --text "升级" --impact urgent
    check_eq "T2 影响不在三档之内是用法错误" 2 "$CR_RC"
    cr catalyst "$RUN" add --date 2027/01/15 --source "https://docs.example/x" --text "升级" --impact high
    check_eq "T2 日期不是 YYYY-MM-DD 是用法错误" 2 "$CR_RC"
    cr thesis "$RUN" drop --thesis t09 --reason "写错了"
    check_eq "T2 撤回不存在的论点退出 1" 1 "$CR_RC"
    cr thesis "$RUN" drop --thesis t01
    check_eq "T2 撤回缺原因退出 1" 1 "$CR_RC"
    check_eq "T2 被拒的登记一行都没写" "$before" "$(cat "$f/judgments.tsv")"
    cr thesis "$RUN" drop --thesis t01 --reason "写错了"
    check_eq "T2 撤回论点退出 0" 0 "$CR_RC"
    cr thesis "$RUN" --done
    check_eq "T2 撤回之后一条论点都不剩，闸门退出 3" 3 "$CR_RC"
}

t3_absent() {
    local home="$WORK/home/t3" f tv
    SCN=T3
    use_home3 "$home" ok ok ok
    export CRYPTO_RESEARCH_RESEARCH="$WORK/absent/research_ctl.sh" # nobody installed research there
    REG_TXT="$WORK/reg_t3.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$home/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    do_next
    check_re "T3 没装 research 时 next 同样给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T3 入口命令不存在时 verify 退出 0" 0 "$CMD_RC"
    check_has "T3 verify 的输出写明源不可用" "源不可用" "$CMD_OUT"
    tv="$(srow "$f" thesis_verify)"
    check_re "T3 账本里写着核验源不可用" '^源不可用（未装 research：.+）$' "$tv"
    check_has "T3 原因里带着找不到的命令" "absent/research_ctl.sh" "$tv"
    check_eq "T3 没装 research 时主张保持未核验" "未核验" "$(cid "$f" c01 6)"
    check_eq "T3 没装 research 时没有核验引用" "-" "$(cid "$f" c01 7)"
    check_eq "T3 没装 research 时主张标未独立核验" "未独立核验" "$(cid "$f" c01 10)"
    check_has "T3 verify 的输出提示装上 research" "装上 research skill" "$CMD_OUT"
    check_eq "T3 verify 之后 claims.tsv 每行十列" "" "$(awk -F'\t' 'NF != 10 { print $1 }' "$f/claims.tsv" | paste -sd, -)"
    check_eq "T3 没装 research 时没有去调用它" 0 "$(grep -c . "$STUB3_LOG")"
    do_next
    check_re "T3 核验源不可用时 next 给论点阶段的闸门" '^NEXT: .* thesis .* --done' "$NEXT_LAST"
    cr thesis "$RUN" add --text "$TH1" --claims c01
    check_eq "T3 核验源不可用时引用未核验主张的论点可以登记" 0 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "T3 登记路标退出 0" 0 "$CR_RC"
    cr thesis "$RUN" --done
    check_eq "T3 核验源不可用时闸门放行" 0 "$CR_RC"
    check_has "T3 打印论点完成" "论点完成" "$CR_OUT"
    check_has "T3 完成时连同原因再打印核验源不可用" "核验源不可用" "$CR_OUT"
    check_has "T3 完成时的原因写明未装" "未装 research" "$CR_OUT"
    check_eq "T3 state.tsv 记着论点阶段完成" "done" "$(srow "$f" thesis)"
    check_eq "T3 未登记催化时不冒充检索结果" "未登记催化（不代表已检索）" "$(jrows "$f" catalyst | cut -f4)"
    check_eq "T3 代写的催化只有一行" 1 "$(jrows "$f" catalyst | grep -c .)"
    check_judgments "T3" "$f"
    do_next
    check_re "T3 核验源不可用也走到 DONE 或后续阶段" "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$NEXT_LAST"
    # the default entry: the variable is not set and ~/.agents/skills/research is not there
    use_home3 "$WORK/home/t3b" ok ok ok
    unset CRYPTO_RESEARCH_RESEARCH
    REG_TXT="$WORK/reg_t3b.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/t3b/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    do_next
    check_re "T3b 没设环境变量时 next 同样给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T3 没设环境变量、默认路径上也没有 research 时 verify 退出 0" 0 "$CMD_RC"
    check_re "T3 那时账本里同样写着未装 research" '^源不可用（未装 research：.+research_ctl\.sh）$' "$(srow "$f" thesis_verify)"
}

t4_export_fails() {
    local f tv
    SCN=T4
    use_home3 "$WORK/home/t4" ok ok gate
    REG_TXT="$WORK/reg_t4.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/t4/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    do_next
    check_re "T4 next 给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T4 research 的核验门禁没过时 verify 退出 0" 0 "$CMD_RC"
    tv="$(srow "$f" thesis_verify)"
    check_re "T4 账本里写着导出失败、退出码与 research 自己的话" '^源不可用（导出失败：退出码 3：.*VERIFY GATE[^）]*）$' "$tv"
    check_eq "T4 导出失败时主张保持未核验" "未核验" "$(cid "$f" c01 6)"
    do_next
    check_re "T4 导出失败时 next 给论点阶段的闸门" '^NEXT: .* thesis .* --done' "$NEXT_LAST"
    cr thesis "$RUN" add --text "$TH1" --claims c01
    check_eq "T4 导出失败时引用未核验主张的论点可以登记" 0 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "T4 登记路标退出 0" 0 "$CR_RC"
    cr thesis "$RUN" --done
    check_eq "T4 导出失败时闸门放行" 0 "$CR_RC"
    check_has "T4 打印论点完成" "论点完成" "$CR_OUT"
    check_has "T4 完成时写明核验源不可用" "核验源不可用" "$CR_OUT"
    check_has "T4 完成时的原因写明导出失败" "导出失败" "$CR_OUT"
    # research itself breaks
    use_home3 "$WORK/home/t4b" ok ok crash
    REG_TXT="$WORK/reg_t4b.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/t4b/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    do_next; do_cmd
    check_eq "T4 research 自己崩掉时 verify 退出 0" 0 "$CMD_RC"
    check_re "T4 那时原因里的退出码与首行跟着变" '^源不可用（导出失败：退出码 2：.*exploded[^）]*）$' "$(srow "$f" thesis_verify)"
}

t5_nothing_confirmed() {
    local f
    SCN=T5
    use_home3 "$WORK/home/t5" ok ok empty
    REG_TXT="$WORK/reg_t5.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/t5/$RUN"
    reg inflation "$T_HIP" hip
    fund_gate
    do_next
    check_re "T5 next 给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    # empty export after init is 核验未完成 (exit 0), not a hard fail — driver must gather+vote then re-verify
    check_eq "T5 research 在场、导出为空时 verify 退出 0（核验未完成）" 0 "$CMD_RC"
    check_re "T5 账本里写明核验未完成" '^核验未完成（.+）$' "$(srow "$f" thesis_verify)"
    check_has "T5 verify 的输出说明核验未完成" "核验未完成" "$CMD_OUT"
    check_eq "T5 主张保持未核验" "未核验" "$(cid "$f" c01 6)"
    do_next
    check_re "T5 next 仍给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    cr thesis "$RUN" add --text "$TH1" --claims c01
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    cr thesis "$RUN" --done
    check_eq "T5 核验未完成时闸门拒绝" 3 "$CR_RC"
    check_has "T5 闸门说明核验尚未完成" "核验尚未完成" "$CR_OUT"
    check_hasnt "T5 没有放行" "论点完成" "$CR_OUT"
    check_nore "T5 state.tsv 里论点阶段没有完成" '^done$' "$(srow "$f" thesis)"
    # nothing to verify at all: fundamentals done with zero claim rows (gate normally refuses;
    # seed state so next offers verify against an empty open set)
    use_home3 "$WORK/home/t5b" ok ok ok
    REG_TXT="$WORK/reg_t5b.txt"; : > "$REG_TXT"
    do_init "HYPE 现在能不能买" HYPE || return 0
    to_fundamentals_done || return 0
    f="$WORK/home/t5b/$RUN"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(state_set reseal);
        my ($run) = @ARGV;
        state_set($run, "fundamentals", "done");
        reseal($run);
    ' "$f"
    : > "$STUB3_LOG"
    do_next
    check_re "T5 一条主张都没登记时 next 同样给核验" '^NEXT: .* verify ' "$NEXT_LAST"
    do_cmd
    check_eq "T5 没有待核验的主张时 verify 退出 3" 3 "$CMD_RC"
    check_eq "T5 那时没有去调用 research" 0 "$(grep -c . "$STUB3_LOG")"
}

t6_tamper() {
    local dir f orig="$WORK/tamper3_orig"
    RUN="${T1_RUN:-}"
    dir="$WORK/home/t1/$RUN"
    if [[ -z "$T1_RUN" || ! -d "$dir" ]]; then notok "T6 改判断表一个字节后退出 12" "T1 left no finished run to tamper with"; return 0; fi
    use_home3 "$WORK/home/t1" ok ok ok
    f="$dir/judgments.tsv"
    if [[ ! -s "$f" ]]; then notok "T6 改判断表一个字节后退出 12" "missing or empty: $f"; return 0; fi
    cr facts "$RUN"; check_eq "T6 改之前 facts 退出 0" 0 "$CR_RC"
    cp -p "$f" "$orig"
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$f"
    cr facts "$RUN"
    check_eq "T6 改 judgments.tsv 一个字节后 facts 退出 12" 12 "$CR_RC"
    check_re "T6 改 judgments.tsv 一个字节后 facts 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
    cr thesis "$RUN" add --text "往被改过的账本里写" --claims c01
    check_eq "T6 改 judgments.tsv 一个字节后 thesis 退出 12" 12 "$CR_RC"
    cr signpost "$RUN" add --thesis t01 --observe "$OBS1" --threshold "$THR1" --at "$AT1"
    check_eq "T6 改 judgments.tsv 一个字节后 signpost 退出 12" 12 "$CR_RC"
    cr catalyst "$RUN" add --date 2027-02-01 --source "https://docs.example/z" --text "往被改过的账本里写" --impact low
    check_eq "T6 改 judgments.tsv 一个字节后 catalyst 退出 12" 12 "$CR_RC"
    cr verify "$RUN"
    check_eq "T6 改 judgments.tsv 一个字节后 verify 退出 12" 12 "$CR_RC"
    cp -p "$orig" "$f"
    cr facts "$RUN"; check_eq "T6 恢复之后 facts 又退出 0" 0 "$CR_RC"
}

t7_rest() {
    local skill text out rc
    SCN=T7
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "T7 SKILL.md 写明了论点阶段怎么走" "missing: $skill"; else
        text="$(cat "$skill")"
        closure="$(closure_text "$skill")"
        check_re "T7 闭包写了核验的命令" 'crypto_research_ctl\.sh verify |`verify[` ]' "$closure"
        check_re "T7 闭包写了登记论点的命令" 'crypto_research_ctl\.sh thesis |`thesis[` ]' "$closure"
        check_re "T7 闭包写了登记路标的命令" 'crypto_research_ctl\.sh signpost |`signpost[` ]' "$closure"
        check_re "T7 闭包写了登记催化的命令" 'crypto_research_ctl\.sh catalyst |`catalyst[` ]' "$closure"
        check_nore "T7 SKILL.md 阶段表里论点这一行不再是未实现" '^\|[^|]*论点[^|]*\|.*未实现' "$text"
        check_re "T7 SKILL.md 阶段表里仍有论点这一行" '^\|[^|]*论点' "$text"
        check_re "T7 闭包写了论点完成这个停点" '论点完成' "$closure"
        check_re "T7 SKILL.md 仍写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "T7 SKILL.md 仍写了联网冒烟命令" '冒烟' "$text"
        check_re "T7 SKILL.md 仍写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
    fi
    text="$(cat "$CR_ROOT/references/thesis.md" 2>/dev/null)"
    check_re "T7 references/thesis.md 写了路标三件套" '观测量.*阈值.*时点' "$text"
    check_re "T7 references/thesis.md 写了核验走 research" 'research' "$text"
    check_re "T7 references/thesis.md 写了核验前先 verify plan 预留派发 id" 'verify plan' "$text"
    check_re "T7 入口脚本的文件头写了替换 research 入口命令的环境变量" 'CRYPTO_RESEARCH_RESEARCH' "$(cat "$CR_ROOT/scripts/crypto_research_ctl.sh" 2>/dev/null)"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "T7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）"
    else
        notok "T7 单元用例（含脚手架用例 00_scaffold）仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    cr version
    check_eq "T7 version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R3_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r3_thesis.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
if [[ "${1:-}" == --selftest ]]; then
    selftest3
else
    t1_happy_path; T1_RUN="$RUN"
    t2_gates
    t3_absent
    t4_export_fails
    t5_nothing_confirmed
    t6_tamper
    t7_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
