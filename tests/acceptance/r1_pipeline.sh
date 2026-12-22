#!/usr/bin/env bash
# tests/acceptance/r1_pipeline.sh — the acceptance probe of roadmap stage R1 (运行骨架、范围与行情).
#   bash tests/acceptance/r1_pipeline.sh              run from any directory
#   bash tests/acceptance/r1_pipeline.sh --selftest   only the probe's own machinery: fixtures, stub, oracle
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# The roadmap pins the hash of this file, so everything the probe needs is in it: the fixture generator, the
# fetch stub and the oracle that computes the expected values. Sourcing it with CR_R1_LIB=1 defines the functions
# without running the scenarios.
#
# Fixtures and expected values (AGENTS.md "Verify before done"):
#   - gen.pl writes synthetic API responses shaped like the endpoints of docs/design/data-sources.md §1. Prices,
#     supplies and moments are constants of this file. The daily series are a deterministic LCG walk with planted
#     extremes one bar outside the windows the pipeline computes (index 0, 145, 180), so a window that is off by one
#     bar changes the result.
#   - oracle.pl reads those files back and recomputes every item of docs/design/pipeline.md §4 with its own code. It
#     shares nothing with scripts/ and never reads the implementation's output.
#   - The stub replaces the fetch command (CRYPTO_RESEARCH_FETCH). A dead proxy is exported behind it, so an
#     implementation that bypassed the fetch command cannot reach the network by accident.
# Scenarios:
#   S1 happy path          init, then next until 「行情完成」; every data item with source, endpoint, as_of,
#                          fetched_at and the value the oracle expects
#   S2 first source down   the source column names the provider that answered; the item with no other source is
#                          n.d. + 源不可用; the stage completes and names it
#   S3 no max supply       n.d. + 检索范围内未发现; the stage completes
#   S4 disagreement        the source 7% off the median is flagged DISAGREE, the one 0.1% off is not
#   S5 no price at all     every price source fails: not released, exit 3, names the missing price
#   S6 short history       windows that do not fit are n.d. + 历史不足; the stage completes
#   S7 ambiguous           two candidates share the ticker: scope refuses (exit 3), lists them, guesses nothing
#   S8 tamper              one byte changed in any ledger table, series file, run.id or question.txt: exit 12 + LEDGER TAMPER
#   S9 rest                concurrent init, kept behaviour, SKILL.md, smoke record
set -u
shopt -s nullglob
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"

CR_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd -P)"
CTL="$CR_ROOT/scripts/crypto_research_ctl.sh"
[[ -f "$CTL" ]] || { echo "cannot run: $CTL is missing" >&2; exit 2; }
WORK="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-r1.XXXXXX")" || exit 2
# A probe that sources this one as a library (CR_R1_LIB=1) keeps its own EXIT trap: chain the old one instead
# of replacing it, or the caller's cleanup never runs and both directories leak. trap -p prints the old
# commands shell-quoted, so eval runs them as they were; the directory is baked into the text, so a second
# source in the same shell cannot make an older trap remove the newer directory.
cr_r1_prev="$(trap -p EXIT)"
cr_r1_rm="rm -rf '$WORK'"
# shellcheck disable=SC2064 # the text is expanded before it is set on purpose: it must not read $WORK at exit
if [[ -n "$cr_r1_prev" ]]; then
    cr_r1_prev="${cr_r1_prev#trap -- }"; cr_r1_prev="${cr_r1_prev% EXIT}"
    cr_r1_trap="$cr_r1_rm; eval $cr_r1_prev"
    trap "$cr_r1_trap" EXIT
else
    trap "$cr_r1_rm" EXIT
fi
# shellcheck disable=SC2064 # as above
trap "$cr_r1_rm; exit 130" INT TERM
mkdir -p "$WORK/fx" "$WORK/home"
export HOME="$WORK/home" CRYPTO_RESEARCH_FETCH="bash $WORK/stub.sh"
export http_proxy=http://127.0.0.1:9 https_proxy=http://127.0.0.1:9 HTTP_PROXY=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9
export all_proxy=http://127.0.0.1:9 ALL_PROXY=http://127.0.0.1:9 no_proxy='' NO_PROXY=''
TS_RE='[0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]T[0-9][0-9]:[0-9][0-9]:[0-9][0-9]Z'
RUN_ID_RE='r[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]'

# ---------------------------------------------------------------- assertions (TAP lines on stdout)

N=0; FAILED=0
ok() { N=$((N + 1)); printf 'ok %d - %s\n' "$N" "$1"; }
notok() { # <name> <diagnostic lines...>
    N=$((N + 1)); FAILED=$((FAILED + 1)); printf 'not ok %d - %s\n' "$N" "$1"; shift
    local d; for d in "$@"; do printf '  # %s\n' "$d"; done
}
excerpt() { # <text>: the last lines of an output, indented under a failed assertion (at most 8 lines, 200 characters each)
    local l; l="$(printf '%s\n' "$1" | cut -c1-200 | tail -n 8)"
    [[ -n "$l" ]] && printf '%s\n' "$l" | sed 's/^/       | /'
    return 0
}
check_eq() { # <name> <want> <got>
    if [[ "$2" == "$3" ]]; then ok "$1"; else notok "$1" "want: $2" "got:  $3"; fi
}
check_re() { # <name> <ERE> <text>: some line of the text matches
    if printf '%s\n' "$3" | grep -Eq -- "$2"; then ok "$1"
    else notok "$1" "want a line matching: $2"; excerpt "$3"; fi
}
check_nore() { # <name> <ERE> <text>: no line of the text matches
    if printf '%s\n' "$3" | grep -Eq -- "$2"; then notok "$1" "want no line matching: $2"; excerpt "$3"; else ok "$1"; fi
}
num_close() { # <want> <got> <relative> <absolute slack>: exit 0 when got is a number within the tolerance of want
    perl -e 'my ($w, $g, $rel, $abs) = @ARGV;
             exit 1 unless defined $g && $g =~ /^-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?$/;
             exit((abs($w - $g) <= $rel * abs($w) || abs($w - $g) <= $abs) ? 0 : 1)' -- "$1" "$2" "$3" "$4"
}
check_num() { # <name> <want> <got>: a derived value, within 0.1% or 0.005 of the unit
    if num_close "$2" "$3" 0.001 0.005; then ok "$1"
    else notok "$1" "want: $2 (within 0.1% or 0.005)" "got:  $3"; fi
}
check_exact() { # <name> <want> <got>: a value copied from a fixture
    if num_close "$2" "$3" 1e-9 0; then ok "$1"; else notok "$1" "want: $2" "got:  $3"; fi
}

# ---------------------------------------------------------------- running the entry

CR_OUT=""; CR_RC=0; RUN=""; NEXT_OUT=""; NEXT_LAST=""; CMD_OUT=""; CMD_RC=0
WALK_LOG=""; WALK_FINAL=""; WALK_CMDS=""; WALK_ERR=""; WALK_ERR_CMD=""; WALK_MARKET_OUT=""
STUB_FX=""; STUB_FAIL=""; S1_RUN=""; SCN=""

use_home() { # <research home> <fixture variant> [endpoints that are down]: one scenario gets one empty home
    export CRYPTO_RESEARCH_HOME="$1" STUB_FX="$WORK/fx/$2" STUB_FAIL="${3:-}"
    mkdir -p "$1"
    perl "$WORK/gen.pl" "$STUB_FX" "$2" || { echo "cannot run: the fixture generator failed for the $2 variant" >&2; exit 2; }
}
cr() { # <entry arguments...>: runs the entry from the skill directory; CR_OUT and CR_RC hold what came back
    CR_OUT="$( cd "$CR_ROOT" && bash "$CTL" "$@" 2>&1 )"; CR_RC=$?
    return 0
}
do_init() { # <question> <ticker>: asserts what init leaves behind and sets RUN; exit 1 when init did not work ($SCN names the scenario)
    local out rc last found
    out="$( cd "$CR_ROOT" && bash "$CTL" init "$1" --asset "$2" 2>&1 )"; rc=$?
    if [[ "$rc" -ne 0 ]]; then
        notok "$SCN init 建运行目录，退出 0" "want: exit 0" "got:  exit $rc"; excerpt "$out"; return 1
    fi
    ok "$SCN init 建运行目录，退出 0"
    last="$(printf '%s\n' "$out" | grep -v '^[[:space:]]*$' | tail -n 1)"
    if ! printf '%s\n' "$last" | grep -Eqx "$RUN_ID_RE"; then
        notok "$SCN init 的标准输出末行是运行编号" "want: $RUN_ID_RE" "got:  $last"; return 1
    fi
    ok "$SCN init 的标准输出末行是运行编号"
    RUN="$last"
    found="$(ls -d "$CRYPTO_RESEARCH_HOME"/r[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9] 2>/dev/null | sed 's#.*/##' | paste -sd' ' -)"
    check_eq "$SCN init 建的正是它点名的那个运行目录" "$RUN" "$found"
    [[ -d "$CRYPTO_RESEARCH_HOME/$RUN" ]] || { notok "$SCN 运行目录存在" "missing: $CRYPTO_RESEARCH_HOME/$RUN"; return 1; }
    ok "$SCN 运行目录存在"
    check_eq "$SCN run.id 写着运行编号" "$RUN" "$(cat "$CRYPTO_RESEARCH_HOME/$RUN/run.id" 2>/dev/null)"
    check_eq "$SCN question.txt 原样写着问题" "$1" "$(cat "$CRYPTO_RESEARCH_HOME/$RUN/question.txt" 2>/dev/null)"
}
do_next() { # runs `next`; NEXT_OUT is its output, NEXT_LAST its last non-empty line
    local rc
    NEXT_OUT="$( cd "$CR_ROOT" && bash "$CTL" next "$RUN" 2>&1 )"; rc=$?
    NEXT_LAST="$(printf '%s\n' "$NEXT_OUT" | grep -v '^[[:space:]]*$' | tail -n 1)"
    return "$rc"
}
do_cmd() { # runs the command of the last NEXT line; CMD_OUT and CMD_RC hold what came back
    CMD_OUT=""; CMD_RC=125
    [[ "$NEXT_LAST" == NEXT:* ]] || { CMD_OUT="next did not end with a NEXT: line"; return 0; }
    CMD_OUT="$( cd "$CR_ROOT" && eval "${NEXT_LAST#NEXT:}" 2>&1 )"; CMD_RC=$?
    return 0
}
walk() { # <max steps>: follows next through the stages this probe owns (scope, then market). Exit 0 when next no
         # longer offers one of them — DONE, or the command of a stage a later feature added — once the market stage
         # has run | 1 a command next gave failed | 2 next failed, offered anything else, or stopped before the market
         # stage ran | 3 out of steps. After scope, next may also offer fundamentals in parallel; this probe runs
         # only scope/market lines and treats a fundamentals-only offer as the hand-off (WALK_FINAL).
    local i rc line has_owned owned_cmd
    WALK_LOG=""; WALK_FINAL=""; WALK_CMDS=""; WALK_MARKET_OUT=""
    for ((i = 1; i <= $1; i++)); do
        do_next; rc=$?
        WALK_LOG="${WALK_LOG}${NEXT_OUT}"$'\n'
        if [[ "$rc" -ne 0 ]]; then WALK_ERR="$NEXT_OUT"; return 2; fi
        has_owned=0
        while IFS= read -r line; do
            [[ -n "$line" ]] || continue
            case "$line" in
                NEXT:*crypto_research_ctl.sh\ scope\ "$RUN"|NEXT:*crypto_research_ctl.sh\ market\ "$RUN")
                    has_owned=1
                    owned_cmd="${line#NEXT:}"
                    WALK_CMDS="${WALK_CMDS}${owned_cmd}"$'\n'
                    CMD_OUT="$( cd "$CR_ROOT" && eval "$owned_cmd" 2>&1 )"; CMD_RC=$?
                    WALK_LOG="${WALK_LOG}${CMD_OUT}"$'\n'
                    if [[ "$CMD_RC" -ne 0 ]]; then WALK_ERR_CMD="$owned_cmd"; WALK_ERR="$CMD_OUT"; return 1; fi
                    case "$line" in *\ market\ *) WALK_MARKET_OUT="$CMD_OUT" ;; esac
                    ;;
            esac
        done <<EOF
$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT:' || true)
EOF
        if [[ "$has_owned" -eq 1 ]]; then continue; fi
        case "$NEXT_LAST" in
            DONE:*|NEXT:*crypto_research_ctl.sh\ *\ "$RUN")
                [[ -n "$WALK_MARKET_OUT" ]] || { WALK_ERR="$NEXT_OUT"; return 2; }
                WALK_FINAL="$NEXT_LAST"; return 0 ;;
            *) WALK_ERR="$NEXT_OUT"; return 2 ;;
        esac
    done
    return 3
}
walk_ok() { # <name> <max steps>: one assertion for the walk; exit 1 when it did not get through scope and market
    local rc
    walk "$2"; rc=$?
    case "$rc" in
        0) ok "$1" ;;
        1) notok "$1" "the command next gave exited $CMD_RC: ${WALK_ERR_CMD#*crypto_research_ctl.sh }"; excerpt "$WALK_ERR"; return 1 ;;
        2) notok "$1" "next offered neither scope or market, nor DONE or a later stage's command after the market stage ran"; excerpt "$WALK_ERR"; return 1 ;;
        *) notok "$1" "next still gives commands after $2 steps"; excerpt "$WALK_LOG"; return 1 ;;
    esac
}

# ---------------------------------------------------------------- the ledger as the probe reads it

ff() { awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/facts.tsv" 2>/dev/null; } # <run dir> <key> <column>
tcol() { awk -F'\t' -v k="$2" '$1 == k { print $2; exit }' "$1" 2>/dev/null; }                      # <tsv> <key>
closure_text() { # <entry file>: the entry file together with every reference file and wave packet beside it —
                 # what a driver reads; a stage's commands and stop words may be written down in any of them
    local d; d="$(cd "$(dirname "$1")" && pwd -P)"
    cat "$1" "$d"/references/*.md "$d"/references/waves/*.md 2>/dev/null
}

RAW_KEYS="price_binance price_coingecko price_llama market_cap fdv circ_supply total_supply max_supply ath ath_date volume_24h change_24h closes btc_closes"
DERIVED_KEYS="price btc_price ret_1d ret_7d ret_30d ret_90d btc_ret_1d btc_ret_7d btc_ret_30d btc_ret_90d excess_30d excess_90d dd_from_ath pos_90d high_20d low_20d high_55d low_55d high_200d low_200d vol_30d beta_90d corr_90d z_1d"
ALL_KEYS="$RAW_KEYS $DERIVED_KEYS"
PCT_KEYS="change_24h ret_1d ret_7d ret_30d ret_90d btc_ret_1d btc_ret_7d btc_ret_30d btc_ret_90d excess_30d excess_90d dd_from_ath vol_30d"
alt() { printf '%s\n' $1 | paste -sd'|' -; } # a key list -> an ERE alternation
is_pct() { case " $PCT_KEYS " in *" $1 "*) return 0 ;; esac; return 1; }
is_derived() { case " $DERIVED_KEYS " in *" $1 "*) return 0 ;; esac; return 1; }
pct() { perl -e 'printf "%.10g", $ARGV[0] * 100' -- "$1"; } # a fraction -> the number the ledger holds for a % item
oracle() { # <fixture variant> [output file]: the oracle's expectations as "key<TAB>value" lines
    local out="${2:-"$WORK/exp.tsv"}"
    perl "$WORK/oracle.pl" "$WORK/fx/$1" "$out" "$WORK/exp_closes.tsv" "$WORK/exp_btc_closes.tsv" 2>&1 && cat "$out"
}

check_scope() { # <tag> <run dir>; CR_SCOPE_EXTRA_KEYS (an ERE alternation) names keys a later stage adds to scope.tsv
    local tag="$1" f="$2/scope.tsv" bad keys='ticker|name|coingecko_id|currency|as_of'
    if [[ ! -s "$f" ]]; then notok "$tag scope.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag scope.tsv 有行"
    check_re "$tag scope 的 ticker 是 HYPE" '^[Hh][Yy][Pp][Ee]$' "$(tcol "$f" ticker)"
    check_re "$tag scope 的名称是 Hyperliquid" '^Hyperliquid$' "$(tcol "$f" name)"
    check_re "$tag scope 的 CoinGecko id 是 hyperliquid" '^hyperliquid$' "$(tcol "$f" coingecko_id)"
    check_re "$tag scope 的币种是美元" '^[Uu][Ss][Dd]$' "$(tcol "$f" currency)"
    check_re "$tag scope 的截至时刻是 UTC 时间戳" "^$TS_RE\$" "$(tcol "$f" as_of)"
    bad="$(awk -F'\t' '$1 ~ /^(ticker|name|coingecko_id|currency|as_of)$/ && ($2 == "" || $3 == "") { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag scope 的每个键都有值与依据" "" "$bad"
    [[ -n "${CR_SCOPE_EXTRA_KEYS:-}" ]] && keys="$keys|$CR_SCOPE_EXTRA_KEYS"
    bad="$(awk -F'\t' -v re="^($keys)\$" '$1 !~ re { print $1 }' "$f" | sort -u | paste -sd, -)"
    check_eq "$tag scope.tsv 里没有已知键以外的行" "" "$bad"
    bad="$(awk -F'\t' '{ n[$1]++ } END { for (k in n) if (n[k] > 1) print k }' "$f" | sort | paste -sd, -)"
    check_eq "$tag scope.tsv 的键不重复" "" "$bad"
}
check_facts() { # <tag> <run dir> <expected>: every row has source, endpoint, as_of and fetched_at; values as expected
    local tag="$1" dir="$2" exp="$3" f="$2/facts.tsv" k want got bad
    if [[ ! -s "$f" ]]; then notok "$tag facts.tsv 有行" "missing or empty: $f"; return 1; fi
    ok "$tag facts.tsv 有行"
    bad="$(awk -F'\t' -v ts="^$TS_RE\$" '$1 == "" || $2 == "" || NF != 8 || $4 == "" || $5 == "" || $6 !~ ts || $7 !~ ts { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 每行八列，带来源、端点、as_of 与 fetched_at" "" "$bad"
    bad="$(awk -F'\t' -v re="^($(alt "$RAW_KEYS"))\$" '$1 ~ re && ($4 == "测算" || $5 == "-") { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 原始项的来源是数据提供方，端点不是占位" "" "$bad"
    bad="$(awk -F'\t' -v re="^($(alt "$DERIVED_KEYS"))\$" '$1 ~ re && $4 != "测算" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 测算项的来源写测算" "" "$bad"
    bad="$(awk -F'\t' -v re="^($(alt "$PCT_KEYS"))\$" '$1 ~ re && $2 != "n.d." && $3 != "%" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 百分比类的项单位是 %" "" "$bad"
    bad="$(awk -F'\t' '$1 ~ /^(pos_90d|beta_90d|corr_90d|z_1d)$/ && $2 != "n.d." && $3 != "-" { print $1 }' "$f" | paste -sd, -)"
    check_eq "$tag 位置、beta、相关系数与标准分没有单位" "" "$bad"
    for k in $ALL_KEYS; do
        want="$(printf '%s\n' "$exp" | awk -F'\t' -v k="$k" '$1 == k { print $2; exit }')"
        if [[ -z "$want" ]]; then notok "$tag facts[$k] 有期望值" "the oracle gave none"; continue; fi
        got="$(ff "$dir" "$k" 2)"
        if [[ -z "$got" ]]; then notok "$tag facts 有 $k 这一行" "want: $want" "got:  no row"; continue; fi
        if [[ "$want" == "n.d." ]]; then
            check_eq "$tag facts[$k] 是 n.d." "n.d." "$got"
            check_re "$tag facts[$k] 的 note 写着理由" '源不可用|检索范围内未发现|历史不足' "$(ff "$dir" "$k" 8)"
        elif [[ "$k" == "ath_date" ]]; then
            check_re "$tag facts[ath_date] 是夹具里的那天" "^$want" "$got"
        elif is_pct "$k"; then
            if is_derived "$k"; then check_num "$tag facts[$k] = $(pct "$want")%" "$(pct "$want")" "$got"
            else check_exact "$tag facts[$k] = $(pct "$want")%" "$(pct "$want")" "$got"; fi
        elif is_derived "$k"; then
            check_num "$tag facts[$k] = $want" "$want" "$got"
        else
            check_exact "$tag facts[$k] = $want" "$want" "$got"
        fi
    done
}
check_series() { # <tag> <run dir>: both series files equal the series the "more bars wins" rule picks from the fixtures
    local tag="$1" dir="$2" name
    for name in closes btc_closes; do
        if [[ ! -s "$dir/series/$name.tsv" ]]; then
            notok "$tag series/$name.tsv 存在且有行" "missing or empty: $dir/series/$name.tsv"
        elif perl "$WORK/series_eq.pl" "$WORK/exp_$name.tsv" "$dir/series/$name.tsv"; then
            ok "$tag series/$name.tsv 与夹具里选中的那根序列逐日一致"
        else
            notok "$tag series/$name.tsv 与夹具里选中的那根序列逐日一致" "want: $(head -n 3 "$WORK/exp_$name.tsv" | tr '\n' ' ')… ($(wc -l < "$WORK/exp_$name.tsv" | tr -d ' ') rows)" "got:  $(head -n 3 "$dir/series/$name.tsv" | tr '\n' ' ')… ($(wc -l < "$dir/series/$name.tsv" | tr -d ' ') rows)"
        fi
    done
}
check_sources() { # <tag> <run dir>: the provider each item came from when every source answers
    local tag="$1" f="$2" n
    check_eq "$tag price_binance 的来源是 Binance" "Binance" "$(ff "$f" price_binance 4)"
    check_eq "$tag price_coingecko 的来源是 CoinGecko" "CoinGecko" "$(ff "$f" price_coingecko 4)"
    check_eq "$tag price_llama 的来源是 DefiLlama" "DefiLlama" "$(ff "$f" price_llama 4)"
    check_eq "$tag market_cap 的来源是排在首位的 CoinGecko" "CoinGecko" "$(ff "$f" market_cap 4)"
    check_eq "$tag change_24h 的来源是排在首位的 Binance" "Binance" "$(ff "$f" change_24h 4)"
    check_eq "$tag closes 用的是根数多的 CoinGecko 序列" "CoinGecko" "$(ff "$f" closes 4)"
    check_eq "$tag btc_closes 用的是根数多的 Binance 序列" "Binance" "$(ff "$f" btc_closes 4)"
    n="$(ff "$f" price 8)"
    check_re "$tag price 的 note 列出了 price_binance" 'price_binance' "$n"
    check_re "$tag price 的 note 列出了 price_coingecko" 'price_coingecko' "$n"
    check_re "$tag price 的 note 列出了 price_llama" 'price_llama' "$n"
    check_nore "$tag 相差不到 5% 的来源没有 DISAGREE" 'DISAGREE' "$(awk -F'\t' '{ print $8 }' "$f")"
}

# ---------------------------------------------------------------- the probe's own machinery

build_kit() { # writes the fixture generator, the oracle and the fetch stub into the work directory
    cat > "$WORK/gen.pl" <<'PERL_GEN'
#!/usr/bin/perl
# gen.pl <out dir> <variant> — the synthetic API responses of one scenario (ok | nosupply | disagree | ambiguous | short),
# shaped like the endpoints of docs/design/data-sources.md §1. Run by tests/acceptance/r1_pipeline.sh, never by scripts/.
use strict; use warnings; use JSON::PP; use Time::Local;

my ($dir, $v) = @ARGV;
mkdir $dir unless -d $dir;
die "gen: $dir: $!\n" unless -d $dir;
my %c = (search => 1, llama => 55.05, btc_bn => 97123.45, btc_cg => 97100.12, btc_ll => 97110.00,
         max_supply => 1_000_000_000, chart => 200, kl => 76, btc_kl => 220);
my %over = (nosupply => {max_supply => undef},
            disagree => {llama => 58.85, btc_bn => 97100.00, btc_cg => 97200.00, btc_ll => 97150.00},
            ambiguous => {search => 2},
            short => {chart => 40, kl => 30, btc_kl => 30});
my $over = $over{$v} || {};
die "gen: unknown variant $v\n" unless $v eq 'ok' || exists $over{$v};
$c{$_} = $over->{$_} for keys %$over;

my ($P_BN, $P_CG, $CIRC, $TOTAL, $ATH) = (55.00, 54.95, 333_870_000, 1_000_000_000, 62.40);
my $DAY = 86_400;
my $t_run = timegm(0, 30, 9, 8, 11, 2026); # 2026-12-08T09:30:00Z: the moment every response is requested
my $d_last = timegm(0, 0, 0, 7, 11, 2026); # the last completed UTC day
my $d_run = timegm(0, 0, 0, 8, 11, 2026);  # the running day
my $json = JSON::PP->new->canonical;

sub put {
    my ($name, $doc) = @_;
    open my $h, ">", "$dir/$name" or die "gen: $name: $!";
    print {$h} $json->encode($doc);
    close $h or die "gen: $name: $!";
}
my $seed;
sub rnd { $seed = ($seed * 1_103_515_245 + 12_345) % 2_147_483_648; return $seed / 2_147_483_648 }
sub walk { my ($n, $lo, $hi, $s) = @_; $seed = $s; return map { sprintf("%.2f", $lo + ($hi - $lo) * rnd()) + 0 } 1 .. $n }

my @cl = walk($c{chart}, 40, 56, 20_261_208);
# Planted extremes. Each window the pipeline computes has its extreme one bar further back as well, so an off-by-one
# window returns the planted neighbour instead.
my %plant = (0 => 62.40, 1 => 61.80, 145 => 20.00, 146 => 58.00, 147 => 21.00, 180 => 57.75, 181 => 57.50, 182 => 31.00);
$cl[$_] = $plant{$_} for grep { $_ < @cl } keys %plant;

sub chart_doc { # <request-time price> <closes of the completed days>: CoinGecko market_chart, daily
    my ($now, @c) = @_;
    my $first = $d_last - $#c * $DAY;
    my @p = map { [($first + $_ * $DAY) * 1000, $c[$_]] } 0 .. $#c;
    push @p, [$t_run * 1000, $now];
    return {prices => \@p};
}
sub klines_doc { # <closes>: Binance klines, 1d, the running bar last
    my (@c) = @_;
    my $first = $d_run - $#c * $DAY;
    return [map { my $o = ($first + $_ * $DAY) * 1000;
                  ["$o", sprintf("%.8f", $c[$_] * 0.995), sprintf("%.8f", $c[$_] * 1.01), sprintf("%.8f", $c[$_] * 0.99),
                   sprintf("%.8f", $c[$_]), "1234.56000000", $o + 86_399_999, "67890.12000000", 420,
                   "617.00000000", "33894.00000000", "0"] } 0 .. $#c];
}
sub ticker_doc { # <symbol> <last price> <24h change in percent>: Binance 24hr ticker (every number is a string)
    my ($sym, $last, $chg) = @_;
    return {symbol => $sym, priceChange => "-0.67400000", priceChangePercent => $chg, lastPrice => sprintf("%.8f", $last),
            lastQty => "1.20000000", openPrice => sprintf("%.8f", $last / (1 + $chg / 100)),
            highPrice => sprintf("%.8f", $last * 1.012), lowPrice => sprintf("%.8f", $last * 0.989),
            volume => "123456.70000000", quoteVolume => "6800000.00000000", openTime => $d_run * 1000,
            closeTime => $t_run * 1000, firstId => 1, lastId => 100, count => 100};
}
sub coin_doc { # <id> <symbol> <name> <price> <max supply or undef>: CoinGecko coins/{id} with market_data
    my ($id, $sym, $name, $p, $max) = @_;
    return {id => $id, symbol => $sym, name => $name,
            market_data => {current_price => {usd => $p}, market_cap => {usd => $p * $CIRC},
                            fully_diluted_valuation => {usd => $p * $TOTAL}, circulating_supply => $CIRC,
                            total_supply => $TOTAL, max_supply => $max, ath => {usd => $ATH},
                            ath_date => {usd => "2026-05-23T14:02:00.000Z"}, total_volume => {usd => 412_345_678},
                            price_change_percentage_24h => -1.19}}; # within 5% of the Binance ticker: no DISAGREE
}

put("ticker_hypeusdt.json", ticker_doc("HYPEUSDT", $P_BN, "-1.21"));
put("ticker_btcusdt.json", ticker_doc("BTCUSDT", $c{btc_bn}, "-0.45"));
put("coin_hyperliquid.json", coin_doc("hyperliquid", "hype", "Hyperliquid", $P_CG, $c{max_supply}));
put("coin_bitcoin.json", coin_doc("bitcoin", "btc", "Bitcoin", $c{btc_cg}, 21_000_000));
put("simple_price.json", {hyperliquid => {usd => $P_CG, market_cap => $P_CG * $CIRC}, bitcoin => {usd => $c{btc_cg}}});
put("chart_hyperliquid.json", chart_doc($P_CG, @cl));
put("chart_bitcoin.json", chart_doc($c{btc_cg}, walk(200, 60_000, 110_000, 4_242)));
my @akl = walk($c{kl}, 30, 60, 999); $akl[-1] = $P_BN;
my @bkl = walk($c{btc_kl}, 60_000, 110_000, 777); $bkl[-1] = $c{btc_bn};
put("klines_hypeusdt.json", klines_doc(@akl));
put("klines_btcusdt.json", klines_doc(@bkl));
put("llama_coingecko_hyperliquid.json", {coins => {"coingecko:hyperliquid" => {symbol => "HYPE", price => $c{llama}, timestamp => $t_run, confidence => 0.99}}});
put("llama_coingecko_bitcoin.json", {coins => {"coingecko:bitcoin" => {symbol => "BTC", price => $c{btc_ll}, timestamp => $t_run, confidence => 0.99}}});
# the market-wide Fear and Greed answer: thirty readings, one a day, the running day first and the highest
put("fng.json", {name => "Fear and Greed Index", metadata => {error => undef},
                 data => [map { {value => "$_", value_classification => ($_ < 25 ? "Extreme Fear" : "Fear"),
                                timestamp => $d_run - $_ * $DAY, time_until_update => "0"} } 0 .. 29]});
my @coins = ({id => "hyperliquid", name => "Hyperliquid", symbol => "hype", market_cap_rank => 10, thumb => ""},
             {id => "hypex", name => "HypeX", symbol => "hypex", market_cap_rank => 3100, thumb => ""},
             {id => "hypedragon", name => "Hype Dragon", symbol => "HDRG", market_cap_rank => 1400, thumb => ""});
push @coins, {id => "hypetoken", name => "Hype Token", symbol => "hype", market_cap_rank => 870, thumb => ""} if $c{search} == 2;
put("search_hype.json", {coins => \@coins});
put("markets.json", [{id => "hyperliquid", symbol => "hype", name => "Hyperliquid", market_cap_rank => 10, current_price => $P_CG}]);
PERL_GEN
    cat > "$WORK/oracle.pl" <<'PERL_ORACLE'
#!/usr/bin/perl
# oracle.pl <fixture dir> <expectations out> <closes out> <btc closes out> — the expected value of every item of
# docs/design/pipeline.md §4, computed here from the fixture files alone and sharing no code with scripts/.
# Expectations are "key<TAB>value" a line. Returns, excess and volatility are fractions; a window that does not fit is n.d.
use strict; use warnings; use JSON::PP;

my ($dir, $exp_f, $cl_f, $bc_f) = @ARGV;
die "usage: oracle.pl <fixture dir> <expectations out> <closes out> <btc closes out>\n" unless $bc_f;
sub load {
    my ($f) = @_;
    open my $h, "<", "$dir/$f" or die "oracle: cannot read $f\n";
    local $/;
    return JSON::PP->new->decode(<$h>);
}
sub day { my @t = gmtime(int($_[0] / 1000)); return sprintf("%04d-%02d-%02d", $t[5] + 1900, $t[4] + 1, $t[3]) }
sub chart { # a market_chart -> [date, close] rows: the 00:00 UTC points plus the request-time point
    my @p = @{load($_[0])->{prices}};
    my @rows = map { [day($_->[0]), $_->[1] + 0] } grep { ($_->[0] % 86_400_000) == 0 } @p[0 .. $#p - 1];
    push @rows, [day($p[-1][0]), $p[-1][1] + 0];
    return \@rows;
}
sub klines { return [map { [day($_->[0]), $_->[4] + 0] } @{load($_[0])}] }
sub pick { my ($bn, $cg) = @_; return @$bn >= @$cg ? $bn : $cg } # more bars wins; a tie keeps the first source
sub median {
    my @s = sort { $a <=> $b } @_;
    my $m = @s;
    return $m % 2 ? $s[($m - 1) / 2] : ($s[$m / 2 - 1] + $s[$m / 2]) / 2;
}
sub mean { my $t = 0; $t += $_ for @_; return $t / @_ }
sub pstd { my $m = mean(@_); my $t = 0; $t += ($_ - $m) ** 2 for @_; return sqrt($t / @_) }
sub tail { my ($k, @x) = @_; return @x >= $k ? @x[-$k .. -1] : () }
sub high { return (sort { $b <=> $a } @_)[0] }
sub low { return (sort { $a <=> $b } @_)[0] }

my $cl = pick(klines("klines_hypeusdt.json"), chart("chart_hyperliquid.json"));
my $bc = pick(klines("klines_btcusdt.json"), chart("chart_bitcoin.json"));
my @c = map { $_->[1] } @$cl;
my @b = map { $_->[1] } @$bc;
my @r = map { log($c[$_] / $c[$_ - 1]) } 1 .. $#c; # log returns of the asset
my @s = map { log($b[$_] / $b[$_ - 1]) } 1 .. $#b; # log returns of BTC

my $tick = load("ticker_hypeusdt.json");
my $simple = load("simple_price.json");
my $md = load("coin_hyperliquid.json")->{market_data};
my %e;
$e{price_binance} = $tick->{lastPrice} + 0;
$e{price_coingecko} = $simple->{hyperliquid}{usd} + 0;
$e{price_llama} = load("llama_coingecko_hyperliquid.json")->{coins}{"coingecko:hyperliquid"}{price} + 0;
$e{price} = median(@e{qw(price_binance price_coingecko price_llama)});
$e{btc_price} = median(load("ticker_btcusdt.json")->{lastPrice} + 0, $simple->{bitcoin}{usd} + 0,
                       load("llama_coingecko_bitcoin.json")->{coins}{"coingecko:bitcoin"}{price} + 0);
$e{market_cap} = $md->{market_cap}{usd} + 0;
$e{fdv} = $md->{fully_diluted_valuation}{usd} + 0;
$e{circ_supply} = $md->{circulating_supply} + 0;
$e{total_supply} = $md->{total_supply} + 0;
$e{max_supply} = defined $md->{max_supply} ? $md->{max_supply} + 0 : "n.d.";
$e{ath} = $md->{ath}{usd} + 0;
$e{ath_date} = substr($md->{ath_date}{usd}, 0, 10);
$e{volume_24h} = $md->{total_volume}{usd} + 0;
$e{change_24h} = $tick->{priceChangePercent} / 100;
$e{closes} = scalar @c;
$e{btc_closes} = scalar @b;
for my $k (1, 7, 30, 90) {
    $e{"ret_${k}d"} = @c > $k ? $c[-1] / $c[-1 - $k] - 1 : "n.d.";
    $e{"btc_ret_${k}d"} = @b > $k ? $b[-1] / $b[-1 - $k] - 1 : "n.d.";
}
$e{excess_30d} = $e{ret_30d} ne "n.d." && $e{btc_ret_30d} ne "n.d." ? $e{ret_30d} - $e{btc_ret_30d} : "n.d.";
$e{excess_90d} = $e{ret_90d} ne "n.d." && $e{btc_ret_90d} ne "n.d." ? $e{ret_90d} - $e{btc_ret_90d} : "n.d.";
$e{dd_from_ath} = $c[-1] / $e{ath} - 1;
for my $n (20, 55, 200) {
    my @w = @c >= $n ? @c[-$n .. -1] : ();
    $e{"high_${n}d"} = @w ? high(@w) : "n.d.";
    $e{"low_${n}d"} = @w ? low(@w) : "n.d.";
}
my @w90 = tail(90, @c);
$e{pos_90d} = @w90 ? ($c[-1] - low(@w90)) / (high(@w90) - low(@w90)) : "n.d.";
my @r30 = tail(30, @r);
$e{vol_30d} = @r30 ? pstd(@r30) * sqrt(365) : "n.d.";
my $pairs = @r < @s ? scalar @r : scalar @s;
if ($pairs >= 60) {
    my $k = $pairs < 90 ? $pairs : 90;
    my @x = @r[-$k .. -1];
    my @y = @s[-$k .. -1];
    my ($mx, $my) = (mean(@x), mean(@y));
    my $cov = mean(map { $x[$_] * $y[$_] } 0 .. $#x) - $mx * $my; # beta of the asset against BTC
    my $vx = mean(map { $_ * $_ } @x) - $mx * $mx;
    my $vy = mean(map { $_ * $_ } @y) - $my * $my;
    $e{beta_90d} = $cov / $vy;
    $e{corr_90d} = $cov / sqrt($vx * $vy);
} else { $e{beta_90d} = "n.d."; $e{corr_90d} = "n.d." }
my @z = tail(90, @r);
$e{z_1d} = @z ? ($r[-1] - mean(@z)) / pstd(@z) : "n.d.";

open my $e, ">", $exp_f or die "oracle: $exp_f: $!\n";
print {$e} "$_\t$e{$_}\n" for sort keys %e;
close $e or die "oracle: $exp_f: $!\n";
for my $pair ([$cl_f, $cl], [$bc_f, $bc]) {
    open my $h, ">", $pair->[0] or die "oracle: $pair->[0]: $!\n";
    print {$h} "$_->[0]\t$_->[1]\n" for @{$pair->[1]};
    close $h or die "oracle: $pair->[0]: $!\n";
}
PERL_ORACLE
    cat > "$WORK/series_eq.pl" <<'PERL_SERIES'
#!/usr/bin/perl
# series_eq.pl <want> <got>: exit 0 when both files hold the same dates, one a line, with numerically equal closes
use strict; use warnings;
my ($want_f, $got_f) = @ARGV;
sub rows {
    my ($f) = @_;
    open my $h, "<", $f or return undef;
    my @rows;
    while (<$h>) {
        chomp;
        my ($d, $c) = split /\t/;
        return undef unless defined $c && $c =~ /^-?[0-9]+(\.[0-9]+)?([eE][-+]?[0-9]+)?$/;
        push @rows, [$d, $c];
    }
    return @rows ? \@rows : undef;
}
my ($want, $got) = (rows($want_f), rows($got_f));
exit 1 unless $want && $got && @$want == @$got;
for my $i (0 .. $#$want) {
    exit 1 unless $want->[$i][0] eq $got->[$i][0] && abs($want->[$i][1] - $got->[$i][1]) <= 1e-9 * abs($want->[$i][1]);
}
exit 0;
PERL_SERIES
    cat > "$WORK/stub.sh" <<'STUB'
#!/usr/bin/env bash
# R1 fetch stub: <url> <outfile>. HTTP status on the first line of stdout and exit 0 whenever there is a response (a
# non-2xx one too); non-zero exit when there is no response. $STUB_FX is the fixture directory of the scenario and
# $STUB_FAIL the endpoints that are down: ticker klines (Binance), search coin chart simple (CoinGecko), llama (coins.llama.fi),
# fng (Alternative.me).
set -u
url="$1"; out="$2"
fail=" ${STUB_FAIL:-} "
rest="${url#*://}"; host="${rest%%/*}"; rest="${rest#*/}"
q=""; case "$rest" in *\?*) q="${rest#*\?}"; rest="${rest%%\?*}" ;; esac
path="/$rest"
has() { case "$fail" in *" $1 "*) return 0 ;; esac; return 1; }
down() { has "$1" && { echo "stub: $2 is down ($url)" >&2; exit 1; }; return 0; }
serve() { # <status> <fixture file>
    printf '%s\n' "$1"
    cat "$STUB_FX/$2" > "$out" 2>/dev/null || { echo "stub: no fixture $2 for $url" >&2; exit 1; }
    exit 0
}
qparam() { printf '%s\n' "$q" | tr '&' '\n' | sed -n "s/^$1=//p" | head -n 1; }

case "$host" in
    api.binance.com)
        sym="$(qparam symbol | tr 'A-Z' 'a-z')"
        case "$path" in
            /api/v3/ticker/24hr) down ticker "Binance 24hr ticker"; serve 200 "ticker_$sym.json" ;;
            /api/v3/klines) down klines "Binance klines"; serve 200 "klines_$sym.json" ;;
        esac ;;
    api.coingecko.com)
        case "$path" in
            /api/v3/search) down search "CoinGecko search"; serve 200 "search_$(qparam query | tr 'A-Z' 'a-z').json" ;;
            /api/v3/simple/price) down simple "CoinGecko simple/price"; serve 200 "simple_price.json" ;;
            /api/v3/coins/markets) serve 200 "markets.json" ;;
            /api/v3/coins/*/market_chart) down chart "CoinGecko market_chart"; serve 200 "chart_$(printf '%s' "$path" | cut -d/ -f5).json" ;;
            /api/v3/coins/*) down coin "CoinGecko coins/{id}"; serve 200 "coin_$(printf '%s' "$path" | cut -d/ -f5).json" ;;
        esac ;;
    api.alternative.me)
        case "$path" in /fng/) down fng "Alternative.me"; serve 200 "fng.json" ;; esac ;;
    coins.llama.fi)
        case "$path" in
            /prices/current/*)
                down llama "coins.llama.fi"
                printf '%s\n' 200
                perl -MJSON::PP -e '
                    my %all; my ($fx, $keys, $out) = @ARGV;
                    for my $k (split /,/, $keys) {
                        (my $f = $k) =~ s{:}{_}g;
                        open my $h, "<", "$fx/llama_$f.json" or exit 1;
                        my $j = JSON::PP->new->decode(do { local $/; <$h> });
                        $all{coins}{$_} = $j->{coins}{$_} for keys %{$j->{coins}};
                    }
                    open my $o, ">", $out or exit 1;
                    print {$o} JSON::PP->new->canonical->encode(\%all);' "$STUB_FX" "${path#/prices/current/}" "$out" \
                    || { echo "stub: no llama fixture for $url" >&2; exit 1; }
                exit 0 ;;
        esac ;;
esac
printf '%s\n' 404
printf '%s' '{"error":"the stub has no fixture for this URL"}' > "$out"
exit 0
STUB
}

selftest_kit() { # the probe's own machinery must be right before its red can mean anything
    local v t u out rc n exp="$WORK/selftest.tsv" short="$WORK/selftest_short.tsv"
    for v in ok nosupply disagree ambiguous short; do
        out="$(perl "$WORK/gen.pl" "$WORK/fx/$v" "$v" 2>&1 )"; rc=$?
        check_eq "自检：夹具生成器写出 $v 这一组" 0 "$rc"
        n="$(ls "$WORK/fx/$v" 2>/dev/null | wc -l | tr -d ' ')"
        check_eq "自检：$v 这一组有 13 个响应文件" 13 "$n"
    done
    export STUB_FX="$WORK/fx/ok"
    for u in \
        'https://api.coingecko.com/api/v3/search?query=hype' \
        'https://api.coingecko.com/api/v3/coins/hyperliquid?localization=false&tickers=false&market_data=true&community_data=false&developer_data=false&sparkline=false' \
        'https://api.coingecko.com/api/v3/simple/price?ids=hyperliquid,bitcoin&vs_currencies=usd&include_market_cap=true' \
        'https://api.coingecko.com/api/v3/coins/hyperliquid/market_chart?vs_currency=usd&days=200&interval=daily' \
        'https://api.coingecko.com/api/v3/coins/markets?vs_currency=usd&ids=hyperliquid' \
        'https://api.binance.com/api/v3/ticker/24hr?symbol=HYPEUSDT' \
        'https://api.binance.com/api/v3/klines?symbol=HYPEUSDT&interval=1d&limit=1000' \
        'https://coins.llama.fi/prices/current/coingecko:hyperliquid' \
        'https://coins.llama.fi/prices/current/coingecko:hyperliquid,coingecko:bitcoin'
    do
        out="$(STUB_FAIL="" bash "$WORK/stub.sh" "$u" "$WORK/stub_body.json" 2>/dev/null )"; rc=$?
        check_eq "自检：取数桩对文档里的端点有响应" "0 200" "$rc $(printf '%s\n' "$out" | head -n 1)"
        check_re "自检：响应体不是空的" '[A-Za-z0-9]' "$(cat "$WORK/stub_body.json" 2>/dev/null)"
    done
    check_re "自检：一次问两个币的 llama 请求两个都有" 'coingecko:bitcoin' "$(cat "$WORK/stub_body.json" 2>/dev/null)"
    for t in 'ticker|https://api.binance.com/api/v3/ticker/24hr?symbol=HYPEUSDT' \
             'klines|https://api.binance.com/api/v3/klines?symbol=HYPEUSDT&interval=1d&limit=1000' \
             'search|https://api.coingecko.com/api/v3/search?query=hype' \
             'coin|https://api.coingecko.com/api/v3/coins/hyperliquid?localization=false' \
             'chart|https://api.coingecko.com/api/v3/coins/hyperliquid/market_chart?vs_currency=usd&days=200' \
             'simple|https://api.coingecko.com/api/v3/simple/price?ids=hyperliquid' \
             'llama|https://coins.llama.fi/prices/current/coingecko:hyperliquid'
    do
        out="$(STUB_FAIL="${t%%|*}" bash "$WORK/stub.sh" "${t#*|}" "$WORK/stub_body.json" 2>/dev/null )"; rc=$?
        check_nore "自检：${t%%|*} 报故障时取数桩没有响应（退出非 0）" '^0$' "$rc"
    done
    out="$(STUB_FAIL="" bash "$WORK/stub.sh" 'https://api.example.invalid/nothing' "$WORK/stub_body.json" 2>/dev/null )"; rc=$?
    check_eq "自检：取数桩对没有夹具的地址回 404" "0 404" "$rc $(printf '%s\n' "$out" | head -n 1)"
    check_eq "自检：oracle 对 ok 跑得通" 0 "$(oracle ok "$exp" >/dev/null; echo $?)"
    sx() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$exp" 2>/dev/null; }
    check_exact "自检：oracle 的 high_200d 是埋在窗口里的 61.80，不是窗口外那根的 62.40" 61.8 "$(sx high_200d)"
    check_exact "自检：oracle 的 low_200d 是 20.00" 20 "$(sx low_200d)"
    check_exact "自检：oracle 的 high_55d 是 58.00" 58 "$(sx high_55d)"
    check_exact "自检：oracle 的 low_55d 是 21.00，不是窗口外那根的 20.00" 21 "$(sx low_55d)"
    check_exact "自检：oracle 的 high_20d 是 57.50，不是窗口外那根的 57.75" 57.5 "$(sx high_20d)"
    check_exact "自检：oracle 的 low_20d 是 31.00" 31 "$(sx low_20d)"
    check_exact "自检：oracle 的 closes 取根数多的 CoinGecko 序列，201 根" 201 "$(sx closes)"
    check_exact "自检：oracle 的 btc_closes 取根数多的 Binance 序列，220 根" 220 "$(sx btc_closes)"
    check_exact "自检：oracle 的 price 是三个价的中位数 55.00" 55 "$(sx price)"
    check_exact "自检：oracle 的 btc_price 是三个价的中位数 97110.00" 97110 "$(sx btc_price)"
    check_num "自检：oracle 的 pos_90d 是 (54.95 − 21) / (58 − 21)" 0.9189189189 "$(sx pos_90d)"
    check_num "自检：oracle 的 dd_from_ath 是 54.95 / 62.40 − 1" -0.1193910256 "$(sx dd_from_ath)"
    check_num "自检：oracle 的 excess_30d 是 ret_30d 减 btc_ret_30d" "$(perl -e 'my ($a, $b) = @ARGV; print $a - $b' "$(sx ret_30d)" "$(sx btc_ret_30d)")" "$(sx excess_30d)"
    check_nore "自检：ok 这一组没有 n.d." 'n\.d\.' "$(cat "$exp")"
    check_eq "自检：oracle 对 short 跑得通" 0 "$(oracle short "$short" >/dev/null; echo $?)"
    ss() { awk -F'\t' -v k="$1" '$1 == k { print $2; exit }' "$short" 2>/dev/null; }
    for t in ret_90d excess_90d pos_90d high_55d low_55d high_200d low_200d beta_90d corr_90d z_1d; do
        check_eq "自检：short 这一组窗口不够的 $t 是 n.d." "n.d." "$(ss "$t")"
    done
    check_nore "自检：short 这一组窗口够的 vol_30d 是数值" 'n\.d\.' "$(ss vol_30d)"
    check_exact "自检：short 这一组 closes 是 CoinGecko 的 41 根" 41 "$(ss closes)"
    check_exact "自检：short 这一组 btc_closes 是 CoinGecko 的 201 根" 201 "$(ss btc_closes)"
    # change_24h is a one-row item with a fallback source (docs/design/pipeline.md §2): its two providers must not be far
    # enough apart for a DISAGREE, whichever way an implementation reads the fallback rule.
    out="$(perl -MJSON::PP -e '
        my ($fx) = @ARGV;
        sub rd { open my $h, "<", "$fx/$_[0]" or exit 2; return JSON::PP->new->decode(do { local $/; <$h> }) }
        my $a = rd("ticker_hypeusdt.json")->{priceChangePercent} + 0;
        my $b = rd("coin_hyperliquid.json")->{market_data}{price_change_percentage_24h} + 0;
        printf "%.4f", abs($a - $b) / abs(($a + $b) / 2);' "$WORK/fx/ok" 2>&1 )"
    check_re "自检：change_24h 的备选来源与首选相差不到 5%" '^0\.0[0-4][0-9][0-9]$' "$out"
    out="$(oracle disagree "$WORK/selftest_disagree.tsv" >/dev/null; awk -F'\t' '
        function abs(x) { return x < 0 ? -x : x }
        $1 ~ /^price_(binance|coingecko|llama)$/ { v[$1] = $2 } $1 == "price" { m = $2 }
        END { for (k in v) if (m && abs((v[k] - m) / m) > 0.05) print k }' "$WORK/selftest_disagree.tsv" | sort | paste -sd, -)"
    check_eq "自检：disagree 这一组里偏离中位数超过 5% 的只有 price_llama" "price_llama" "$out"
}

# ---------------------------------------------------------------- scenarios

s1_happy_path() {
    local home="$WORK/home/s1" f exp bad k
    SCN=S1
    use_home "$home" ok
    do_init "HYPE 现在能不能买" HYPE || return 0
    S1_RUN="$RUN"
    walk_ok "S1 init 之后照 next 走完范围与行情" 6 || return 0
    check_re "S1 next 的第一条指令进范围阶段" ' scope ' "$(printf '%s\n' "$WALK_CMDS" | sed -n 1p)"
    check_re "S1 next 的第二条指令进行情阶段" ' market ' "$(printf '%s\n' "$WALK_CMDS" | sed -n 2p)"
    check_re "S1 行情阶段完成时写明「行情完成」" '行情完成' "$WALK_MARKET_OUT"
    check_re "S1 走完之后 next 给的是 DONE 或后续阶段的命令" "^(DONE:|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID_RE)\$" "$WALK_FINAL"
    f="$home/$RUN"
    check_scope "S1" "$f"
    exp="$(oracle ok)"
    check_facts "S1" "$f" "$exp"
    check_series "S1" "$f"
    check_sources "S1" "$f"
    cr facts "$RUN"
    check_eq "S1 facts 退出 0" 0 "$CR_RC"
    bad="$(for k in $ALL_KEYS; do printf '%s\n' "$CR_OUT" | grep -q -- "$k" || printf '%s ' "$k"; done)"
    check_eq "S1 facts 的输出列出了每个数据项" "" "$bad"
    check_re "S1 facts 的输出带来源" 'Binance' "$CR_OUT"
    check_re "S1 facts 的输出带端点" '/api/v3/ticker/24hr' "$CR_OUT"
    check_re "S1 facts 的输出带取数时间" "$TS_RE" "$CR_OUT"
}

s2_first_source_down() {
    local home="$WORK/home/s2" f
    SCN=S2
    use_home "$home" ok "ticker klines"
    do_init "HYPE 现在能不能买" HYPE || return 0
    walk_ok "S2 Binance 没有响应时仍照 next 走完范围与行情" 6 || return 0
    f="$home/$RUN"
    check_eq "S2 只有 Binance 一个来源的 price_binance 记 n.d." "n.d." "$(ff "$f" price_binance 2)"
    check_re "S2 price_binance 的理由是源不可用" '源不可用' "$(ff "$f" price_binance 8)"
    check_exact "S2 change_24h 换到 CoinGecko 的值 −1.19%" -1.19 "$(ff "$f" change_24h 2)"
    check_eq "S2 change_24h 的来源一栏写实际成功的 CoinGecko" "CoinGecko" "$(ff "$f" change_24h 4)"
    check_eq "S2 closes 的来源换成 CoinGecko" "CoinGecko" "$(ff "$f" closes 4)"
    check_exact "S2 closes 取到了 CoinGecko 的 201 根" 201 "$(ff "$f" closes 2)"
    check_exact "S2 btc_closes 也换到 CoinGecko 的 201 根" 201 "$(ff "$f" btc_closes 2)"
    check_exact "S2 price 是剩下两个来源的中位数 55.00" 55 "$(ff "$f" price 2)"
    check_exact "S2 btc_price 是剩下两个来源的中位数 97105.06" 97105.06 "$(ff "$f" btc_price 2)"
    check_re "S2 完成时点名 price_binance" 'price_binance' "$WALK_LOG"
    check_re "S2 完成时写明源不可用" '源不可用' "$WALK_LOG"
}

s3_no_max_supply() {
    local home="$WORK/home/s3" f exp
    SCN=S3
    use_home "$home" nosupply
    do_init "HYPE 现在能不能买" HYPE || return 0
    walk_ok "S3 协议没有设上限时仍照 next 走完范围与行情" 6 || return 0
    f="$home/$RUN"
    check_eq "S3 max_supply 记 n.d." "n.d." "$(ff "$f" max_supply 2)"
    check_re "S3 max_supply 的理由是检索范围内未发现" '检索范围内未发现' "$(ff "$f" max_supply 8)"
    exp="$(oracle nosupply)"
    check_facts "S3" "$f" "$exp"
    check_series "S3" "$f"
}

s4_disagreement() {
    local home="$WORK/home/s4" f exp flagged
    SCN=S4
    use_home "$home" disagree
    do_init "HYPE 现在能不能买" HYPE || return 0
    walk_ok "S4 来源之间有分歧时仍照 next 走完范围与行情" 6 || return 0
    f="$home/$RUN"
    exp="$(oracle disagree)"
    check_facts "S4" "$f" "$exp"
    flagged="$(awk -F'\t' '$8 ~ /DISAGREE/ { print $1 }' "$f/facts.tsv" 2>/dev/null | paste -sd, -)"
    check_eq "S4 只有偏离中位数 7% 的那一行标 DISAGREE" "price_llama" "$flagged"
    check_re "S4 DISAGREE 的备注写了相差幅度" 'DISAGREE[^0-9]*7(\.0[0-9]*)? ?%' "$(ff "$f" price_llama 8)"
    check_exact "S4 相差 7% 的两个值都入账：Binance" 55 "$(ff "$f" price_binance 2)"
    check_exact "S4 相差 7% 的两个值都入账：DefiLlama" 58.85 "$(ff "$f" price_llama 2)"
    check_exact "S4 price 仍取中位数 55.00" 55 "$(ff "$f" price 2)"
    check_exact "S4 相差 0.1% 的 btc_price 是三个价的中位数 97150.00" 97150 "$(ff "$f" btc_price 2)"
}

s5_no_price_at_all() {
    SCN=S5
    use_home "$WORK/home/s5" ok "ticker simple llama"
    do_init "HYPE 现在能不能买" HYPE || return 0
    do_next
    check_re "S5 next 的第一条指令进范围阶段" '^NEXT: .* scope ' "$NEXT_LAST"
    do_cmd; check_eq "S5 范围阶段照常通过" 0 "$CMD_RC"
    do_next
    check_re "S5 next 的第二条指令进行情阶段" '^NEXT: .* market ' \
        "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1)"
    CMD_OUT="$( cd "$CR_ROOT" && eval "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1 | sed 's/^NEXT: //')" 2>&1 )"; CMD_RC=$?
    check_eq "S5 现价的来源全部失败时 market 退出 3" 3 "$CMD_RC"
    check_re "S5 market 指出缺现价" '现价' "$CMD_OUT"
    do_next
    check_re "S5 没放行：next 仍然给行情阶段的指令，不是 DONE" '^NEXT: .* market ' \
        "$(printf '%s\n' "$NEXT_OUT" | grep '^NEXT: .* market ' | head -n 1)"
}

s6_short_history() {
    local home="$WORK/home/s6" f exp n
    SCN=S6
    use_home "$home" short
    do_init "HYPE 现在能不能买" HYPE || return 0
    walk_ok "S6 历史不够长时仍照 next 走完范围与行情" 6 || return 0
    f="$home/$RUN"
    exp="$(oracle short)"
    check_facts "S6" "$f" "$exp"
    check_series "S6" "$f"
    n="$(awk -F'\t' '$2 == "n.d." && $8 ~ /历史不足/ { c++ } END { print c + 0 }' "$f/facts.tsv" 2>/dev/null)"
    check_re "S6 窗口不够的项记 n.d. 加历史不足（共 10 项）" '^10$' "$n"
}

s7_ambiguous() {
    local home="$WORK/home/s7"
    SCN=S7
    use_home "$home" ambiguous
    do_init "HYPE 现在能不能买" HYPE || return 0
    do_next
    check_re "S7 next 的第一条指令进范围阶段" '^NEXT: .* scope ' "$NEXT_LAST"
    do_cmd; check_eq "S7 两个候选共用一个 ticker 时 scope 退出 3" 3 "$CMD_RC"
    check_re "S7 scope 列出了候选 hyperliquid" 'hyperliquid' "$CMD_OUT"
    check_re "S7 scope 列出了候选 hypetoken" 'hypetoken' "$CMD_OUT"
    check_eq "S7 多候选时 scope 不写 CoinGecko id" "" "$(tcol "$home/$RUN/scope.tsv" coingecko_id)"
    do_next
    check_re "S7 没放行：next 仍然给范围阶段的指令" '^NEXT: .* scope ' "$NEXT_LAST"
    cr scope "$RUN" --id hyperliquid
    check_eq "S7 人点名 --id hyperliquid 之后 scope 退出 0" 0 "$CR_RC"
    walk_ok "S7 点名之后照 next 走完范围与行情" 6 || return 0
    check_scope "S7" "$home/$RUN"
}

s8_tamper() {
    local dir="$WORK/home/s1/$S1_RUN" f orig="$WORK/tamper_orig" base
    if [[ -z "$S1_RUN" || ! -d "$dir" ]]; then notok "S8 改账本一个字节后退出 12" "S1 left no finished run to tamper with"; return 0; fi
    use_home "$WORK/home/s1" ok
    RUN="$S1_RUN"
    cr facts "$RUN"; check_eq "S8 改之前 facts 退出 0" 0 "$CR_RC"
    for f in "$dir"/*.tsv "$dir"/series/*.tsv "$dir/run.id" "$dir/question.txt"; do
        [[ -s "$f" ]] || continue
        base="${f#"$dir/"}"
        cp -p "$f" "$orig"
        perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$f"
        cr facts "$RUN"
        check_eq "S8 改 $base 一个字节后 facts 退出 12" 12 "$CR_RC"
        check_re "S8 改 $base 一个字节后 facts 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
        cr market "$RUN"
        check_eq "S8 改 $base 一个字节后写操作 market 退出 12" 12 "$CR_RC"
        check_re "S8 改 $base 一个字节后写操作 market 打印 LEDGER TAMPER" 'LEDGER TAMPER' "$CR_OUT"
        cp -p "$orig" "$f"
    done
    for f in scope.tsv facts.tsv series/closes.tsv series/btc_closes.tsv; do
        check_re "S8 测到了 $f" '^yes$' "$([[ -f "$dir/$f" ]] && echo yes || echo "missing: $dir/$f")"
    done
    cr facts "$RUN"; check_eq "S8 恢复之后 facts 又退出 0" 0 "$CR_RC"
}

s9_rest() {
    local home="$WORK/home/s9" ids a b out rc skill text ds sec
    use_home "$home" ok
    ( cd "$CR_ROOT" && bash "$CTL" init "HYPE 现在能不能买" --asset HYPE >/dev/null 2>&1; echo $? > "$WORK/rc1" ) &
    ( cd "$CR_ROOT" && bash "$CTL" init "HYPE 的基本面怎么样" --asset HYPE >/dev/null 2>&1; echo $? > "$WORK/rc2" ) &
    wait
    check_eq "S9 并发的第一个 init 退出 0" 0 "$(cat "$WORK/rc1" 2>/dev/null)"
    check_eq "S9 并发的第二个 init 退出 0" 0 "$(cat "$WORK/rc2" 2>/dev/null)"
    ids="$(ls -d "$home"/r[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9] 2>/dev/null | sed 's#.*/##' | sort | paste -sd' ' -)"
    check_re "S9 并发得到两个运行目录" "^$RUN_ID_RE $RUN_ID_RE\$" "$ids"
    a="${ids%% *}"; b="${ids##* }"
    check_nore "S9 两个运行编号不同" "^$a\$" "$b"
    check_eq "S9 第二个运行目录的 run.id 与目录同名" "$b" "$(cat "$home/$b/run.id" 2>/dev/null)"
    cr version
    check_eq "version 仍退出 0" 0 "$CR_RC"
    check_eq "version 仍打印 crypto-research 0.1.0" "crypto-research 0.1.0" "$CR_OUT"
    cr
    check_eq "无参数仍退出 2" 2 "$CR_RC"
    cr no-such-subcommand
    check_eq "未知子命令仍退出 2" 2 "$CR_RC"
    out="$( cd "$CR_ROOT" && bash tests/run.sh 2>&1 )"; rc=$?
    if [[ "$rc" -eq 0 ]] && printf '%s\n' "$out" | grep -q '^pass 00_scaffold'; then
        ok "脚手架用例 00_scaffold 仍通过（tests/run.sh 退出 0）"
    else
        notok "脚手架用例 00_scaffold 仍通过（tests/run.sh 退出 0）" "got:  exit $rc"; excerpt "$out"
    fi
    skill="$CR_ROOT/SKILL.md"
    if [[ ! -f "$skill" ]]; then notok "SKILL.md 写明何时激活、启动三步、阶段表与账本被改的处理" "missing: $skill"; else
        text="$(cat "$skill")"
        check_nore "SKILL.md 的 description 不再是脚手架占位" '占位|勿据此激活' "$(sed -n 's/^description: //p' "$skill" | head -n 1)"
        check_re "SKILL.md 的 description 写了改走去哪" '改走[^。]*入口' "$(sed -n 's/^description: //p' "$skill" | head -n 1)"
        check_re "SKILL.md 写了何时不激活" '不激活|不接管|不走|改走|不处理' "$text"
        check_re "SKILL.md 写了启动第一步 init" 'crypto_research_ctl\.sh init ' "$text"
        check_re "SKILL.md 写了启动第二步 wave" 'crypto_research_ctl\.sh wave ' "$text"
        check_re "SKILL.md 写了启动第三步 brief" 'crypto_research_ctl\.sh brief ' "$text"
        for a in 范围 行情 基本面 论点 估值 风险 报告; do
            check_re "SKILL.md 的阶段表有「$a」" "^\|.*$a" "$text"
        done
        check_re "SKILL.md 写了账本被改时打印 LEDGER TAMPER" 'LEDGER TAMPER' "$text"
        check_re "SKILL.md 写了账本被改时退出 12" '(退出|exit) ?12' "$text"
        check_re "SKILL.md 写了联网冒烟命令" '冒烟' "$text"
    fi
    ds="$CR_ROOT/SMOKE.md"
    sec="$(cat "$ds" 2>/dev/null)"
    check_re "SMOKE.md 记着带日期的行情冒烟结果" "20[0-9][0-9]-[0-9][0-9]-[0-9][0-9].*(行情|market)" "$sec"
    check_nore "联网冒烟不在验证链里（Makefile 与 tests/run.sh 都不提它）" 'smoke|冒烟' "$(cat "$CR_ROOT/Makefile" "$CR_ROOT/tests/run.sh" 2>/dev/null)"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R1_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ $# -gt 1 ]] || { [[ $# -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r1_pipeline.sh [--selftest]" >&2
    exit 2
fi
build_kit
if [[ "${1:-}" == --selftest ]]; then
    selftest_kit
else
    s1_happy_path
    s2_first_source_down
    s3_no_max_supply
    s4_disagreement
    s5_no_price_at_all
    s6_short_history
    s7_ambiguous
    s8_tamper
    s9_rest
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
