# 53_sentiment_unit.sh — the Fear and Greed reading of the market stage (docs/design/pipeline.md §4): the
# market-wide sentiment index is booked from one Alternative.me request as five rows — the latest reading
# with its as-of day, the provider's band, the reading seven days back, the change against it and the
# thirty-day mean — and never reaches the valuation. Readings are picked by calendar day and not by
# position in the answer, so a missing day is 历史不足 instead of a reading from another day; a source
# that does not answer leaves 源不可用 rows and the stage still completes; a reading outside 0 to 100 is
# 检索范围内未发现 and is not clamped. Expected values are worked out by hand from the fixture written
# here: forty readings, one a day, the latest 10 on 2026-12-09 and each older one one point higher, so
# seven days back is 17, the change is 10 − 17 = −7 and the mean of the latest thirty is (10 + 39) / 2 = 24.5.
# Reuses the probe's kit (fixture generator, stub) read-only via CR_R1_LIB=1.
probe="$CR_ROOT/tests/acceptance/r1_pipeline.sh"
# shellcheck source=../../acceptance/r1_pipeline.sh
CR_R1_LIB=1 . "$probe"
build_kit

col() { # <run dir> <key> <column>: the first facts row with that key, that column
    awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/facts.tsv"
}

fng_fixture() { # <file> <day offsets>: one reading a day ending 2026-12-09T00:00:00Z, newest first; the
    # reading d days back is 10 + d unless the offset reads "d=value"
    local f="$1"; shift
    printf '%s\n' "$@" | perl -MJSON::PP -e '
        my ($f) = @ARGV;
        my @data;
        while (<STDIN>) {
            my ($i, $given) = /\A([0-9]+)(?:=([-0-9.]+))?\n?\z/ or die "fng_fixture: bad offset $_";
            my $v = defined $given ? $given : 10 + $i;
            my $band = $v =~ /\A[0-9.]+\z/ ? ($v < 25 ? "Extreme Fear" : $v < 45 ? "Fear" : $v < 55 ? "Neutral" : $v < 75 ? "Greed" : "Extreme Greed") : "Unknown";
            push @data, { value => "$v", value_classification => $band, timestamp => 1796774400 - $i * 86400, time_until_update => "until tomorrow" };
        }
        open my $h, ">", $f or die "cannot write $f: $!\n";
        print {$h} JSON::PP->new->canonical->encode({ name => "Fear and Greed Index", data => \@data, metadata => { error => undef } }), "\n";
        close $h or die "cannot close $f: $!\n";
    ' "$f"
}

all_days="0 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 30 31 32 33 34 35 36 37 38 39"

walk_market() { # <home dir> <label>: init -> scope -> market on the home use_home and the sentiment fixture
    # have prepared; sets RUN_DIR
    cr_run bash "$CTL" init "恐惧与贪婪指数检查" --asset HYPE
    cr_rc "init 退出 0（$2）" 0
    RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
    cr_run bash "$CTL" scope "$RUN_ID"
    cr_rc "scope 退出 0（$2）" 0
    cr_run bash "$CTL" market "$RUN_ID"
    RUN_DIR="$1/$RUN_ID"
}

# ---- forty readings: every row has its hand-worked value
home_a="$(cr_tmp)/home-forty"
use_home "$home_a" ok
fng_fixture "$STUB_FX/fng.json" $all_days
walk_market "$home_a" a-label
cr_rc "market 退出 0（四十个读数）" 0
cr_eq "the latest reading is booked" "10" "$(col "$RUN_DIR" fear_greed 2)"
cr_eq "the latest reading is in points" "点" "$(col "$RUN_DIR" fear_greed 3)"
cr_eq "the reading names its provider" "Alternative.me" "$(col "$RUN_DIR" fear_greed 4)"
cr_eq "the reading names its endpoint" "/fng/" "$(col "$RUN_DIR" fear_greed 5)"
cr_eq "the reading is as of its own UTC day" "2026-12-09T00:00:00Z" "$(col "$RUN_DIR" fear_greed 6)"
cr_eq "the provider's band is booked verbatim" "Extreme Fear" "$(col "$RUN_DIR" fear_greed_class 2)"
cr_eq "the band is as of the same day" "2026-12-09T00:00:00Z" "$(col "$RUN_DIR" fear_greed_class 6)"
cr_eq "the reading seven days back is picked by calendar day" "17" "$(col "$RUN_DIR" fear_greed_7d_ago 2)"
cr_eq "the reading seven days back is as of that day" "2026-12-02T00:00:00Z" "$(col "$RUN_DIR" fear_greed_7d_ago 6)"
cr_eq "the change against seven days back is their difference" "-7" "$(col "$RUN_DIR" fear_greed_chg_7d 2)"
cr_eq "the change is a derived row" "测算" "$(col "$RUN_DIR" fear_greed_chg_7d 4)"
cr_eq "the thirty-day mean is the mean of the latest thirty readings" "24.5" "$(col "$RUN_DIR" fear_greed_avg_30d 2)"
cr_eq "the thirty-day mean is a derived row" "测算" "$(col "$RUN_DIR" fear_greed_avg_30d 4)"
cr_no_out "a valued sentiment reading is not reported as n.d." '^n\.d\. fear_greed'
cr_has "the sentiment row says it is the market's and not the asset's" "$RUN_DIR/facts.tsv" $'^fear_greed\t10\t点\tAlternative.me\t/fng/\t[^\t]+\t[^\t]+\t全市场'

# ---- five readings: the latest is booked, the windows that do not fit are n.d. with the days counted
home_b="$(cr_tmp)/home-five"
use_home "$home_b" ok
fng_fixture "$STUB_FX/fng.json" 0 1 2 3 4
walk_market "$home_b" b-label
cr_rc "market 退出 0（五个读数）" 0
cr_eq "the latest of five readings is booked" "10" "$(col "$RUN_DIR" fear_greed 2)"
cr_eq "seven days back needs the day" "n.d." "$(col "$RUN_DIR" fear_greed_7d_ago 2)"
cr_eq "seven days back counts the days missing" "历史不足（现有 5 个读数，最近 8 天缺 3 天）" "$(col "$RUN_DIR" fear_greed_7d_ago 8)"
cr_eq "the change needs both readings" "历史不足（现有 5 个读数，最近 8 天缺 3 天）" "$(col "$RUN_DIR" fear_greed_chg_7d 8)"
cr_eq "the thirty-day mean counts the days missing" "历史不足（现有 5 个读数，最近 30 天缺 25 天）" "$(col "$RUN_DIR" fear_greed_avg_30d 8)"
cr_no_out "a window that is too short is not reported as a source outage" '^n\.d\. fear_greed_7d_ago'

# ---- the day seven days back is absent: the position is not filled with another day's reading
home_c="$(cr_tmp)/home-gap"
use_home "$home_c" ok
fng_fixture "$STUB_FX/fng.json" ${all_days/ 7 / }
walk_market "$home_c" c-label
cr_rc "market 退出 0（缺一天）" 0
cr_eq "the latest reading is booked despite the gap" "10" "$(col "$RUN_DIR" fear_greed 2)"
cr_eq "a missing day is not replaced by the reading next to it" "n.d." "$(col "$RUN_DIR" fear_greed_7d_ago 2)"
cr_eq "the missing day is named in the count" "历史不足（现有 39 个读数，最近 8 天缺 1 天）" "$(col "$RUN_DIR" fear_greed_7d_ago 8)"
cr_eq "the mean does not skip the missing day" "历史不足（现有 39 个读数，最近 30 天缺 1 天）" "$(col "$RUN_DIR" fear_greed_avg_30d 8)"

# ---- the source does not answer: 源不可用 on every row, the stage completes
home_d="$(cr_tmp)/home-down"
use_home "$home_d" ok "fng"
walk_market "$home_d" down
cr_rc "market 退出 0（情绪源没有响应）" 0
cr_eq "no answer leaves the reading n.d." "n.d." "$(col "$RUN_DIR" fear_greed 2)"
cr_eq "no answer is a source outage" "源不可用（无响应）" "$(col "$RUN_DIR" fear_greed 8)"
cr_eq "the n.d. row still names the provider it asked" "Alternative.me" "$(col "$RUN_DIR" fear_greed 4)"
cr_eq "no answer leaves the band n.d." "n.d." "$(col "$RUN_DIR" fear_greed_class 2)"
cr_eq "no answer leaves the seven-day reading n.d." "n.d." "$(col "$RUN_DIR" fear_greed_7d_ago 2)"
cr_eq "no answer leaves the change n.d." "n.d." "$(col "$RUN_DIR" fear_greed_chg_7d 2)"
cr_eq "no answer leaves the mean n.d." "n.d." "$(col "$RUN_DIR" fear_greed_avg_30d 2)"
cr_out "the stage names the sentiment row it could not book" '^n\.d\. fear_greed: 源不可用'
cr_eq "行情完成 is still printed" 1 "$(printf '%s\n' "$CR_OUT" | grep -c '^行情完成$')"

# ---- a reading outside 0 to 100 is refused, not clamped
home_e="$(cr_tmp)/home-range"
use_home "$home_e" ok
fng_fixture "$STUB_FX/fng.json" 0=120 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20 21 22 23 24 25 26 27 28 29 \
    30 31 32 33 34 35 36 37 38 39
walk_market "$home_e" e-label
cr_rc "market 退出 0（读数越界）" 0
cr_eq "an out-of-range reading is n.d." "n.d." "$(col "$RUN_DIR" fear_greed 2)"
cr_eq "an out-of-range reading is 检索范围内未发现, not clamped" "检索范围内未发现（读数不是 0 到 100 的数）" "$(col "$RUN_DIR" fear_greed 8)"
cr_eq "the band of a refused reading is n.d. too" "n.d." "$(col "$RUN_DIR" fear_greed_class 2)"
cr_eq "an older reading is booked on its own" "17" "$(col "$RUN_DIR" fear_greed_7d_ago 2)"
cr_eq "the mean of a window holding a refused reading is n.d." "检索范围内未发现（最近 30 个读数里有不是 0 到 100 的数）" "$(col "$RUN_DIR" fear_greed_avg_30d 8)"

# ---- an answer without readings is 检索范围内未发现
home_g="$(cr_tmp)/home-nodata"
use_home "$home_g" ok
printf '%s\n' '{"name":"Fear and Greed Index","data":[],"metadata":{"error":null}}' > "$STUB_FX/fng.json"
walk_market "$home_g" g-label
cr_rc "market 退出 0（没有读数）" 0
cr_eq "an empty answer is 检索范围内未发现" "检索范围内未发现（响应无 data）" "$(col "$RUN_DIR" fear_greed 8)"
cr_eq "an empty answer leaves the mean n.d." "检索范围内未发现（响应无 data）" "$(col "$RUN_DIR" fear_greed_avg_30d 8)"
