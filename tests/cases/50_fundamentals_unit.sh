# 50_fundamentals_unit.sh — the fundamentals stage on a hand-made fetch stub and hand-seeded supply rows:
# the sums on a tiny 35-day chart with the window that does not fit, non_circulating from planted rows,
# the slug rules (missing, 404, a non-numeric 2xx body, no response), the routing of the two-step stage
# for a state.tsv without a fundamentals row, and the gate's 检索范围内未发现 rows. Offline: a stub fetch
# command, a temp research home; the sums are computed by hand here (AGENTS.md "Verify before done").
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"

fx="$tmp/fx"
mkdir -p "$fx"
perl -MTime::Local -MJSON::PP -e '
    my ($fx) = @ARGV;
    my $d_last = Time::Local::timegm(0, 0, 0, 7, 11, 2026); # the last completed UTC day
    my $mk = sub { my ($base, $step) = @_; [map { [$d_last - (34 - $_) * 86400, $base + $step * $_] } 0 .. 34] };
    sub put { my ($n, $c) = @_; open my $h, ">", "$ARGV[0]/$n" or die; print {$h} $c; close $h }
    put("tvl_hyperliquid.json", "1234567.5\n");
    # 35 points; the last 30 sum to 30000 + (5+..+34) = 30585 (fees) and 60000 + 2*(5+..+34) = 61170 (revenue)
    put("fees_hyperliquid.json", JSON::PP->new->canonical->encode({ slug => "hyperliquid", totalDataChart => $mk->(1000, 1) }) . "\n");
    put("revenue_hyperliquid.json", JSON::PP->new->canonical->encode({ slug => "hyperliquid", totalDataChart => $mk->(2000, 2) }) . "\n");
' "$fx"

stub="$tmp/fstub.sh"
cat > "$stub" <<'EOF'
#!/usr/bin/env bash
# serves the hand-made fundamentals fixtures; FSTUB_MODE selects the failure class
# (ok | down = no response | nonnumber = a 2xx body that is not a number | tvl404)
set -u
url="$1"; out="$2"
case "${FSTUB_MODE:-ok}" in
    down) exit 1 ;;
    nonnumber) printf '%s\n' 200; printf '%s' 'definitely not a number' > "$out"; exit 0 ;;
    holders429) case "$url" in *dailyHoldersRevenue) printf '%s\n' 429 0; printf '%s' '{}' > "$out"; exit 0 ;; esac ;;
    holdersmissing) case "$url" in *dailyHoldersRevenue) printf '%s\n' 200; printf '%s' '{}' > "$out"; exit 0 ;; esac ;;
    tvl404) case "$url" in *api.llama.fi/tvl/*) printf '%s\n' 404; printf '%s' '{"error":1}' > "$out"; exit 0 ;; esac ;;
esac
case "$url" in
    *api.llama.fi/tvl/hyperliquid) printf '%s\n' 200; cat "$FSTUB_FX/tvl_hyperliquid.json" > "$out"; exit 0 ;;
    *"summary/fees/hyperliquid?dataType=dailyFees") printf '%s\n' 200; cat "$FSTUB_FX/fees_hyperliquid.json" > "$out"; exit 0 ;;
    *"summary/fees/hyperliquid?dataType=dailyHoldersRevenue")
        printf '%s\n' 200
        perl -MJSON::PP -e 'print encode_json({totalDataChart => [map { [1_700_000_000 + $_ * 86_400, 0] } 0 .. 364]})' > "$out"
        exit 0 ;;
    *"summary/fees/hyperliquid?dataType=dailyRevenue") printf '%s\n' 200; cat "$FSTUB_FX/revenue_hyperliquid.json" > "$out"; exit 0 ;;
esac
printf '%s\n' 404
printf '%s' '{}' > "$out"
exit 0
EOF
export CRYPTO_RESEARCH_FETCH="bash $stub" FSTUB_FX="$fx" FSTUB_MODE="ok"

seed_supply() { # <run dir>: plants the supply rows and the market-done state the stage would run after
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert state_set reseal);
        my ($run) = @ARGV;
        facts_upsert($run,
            ["circ_supply", 3000000, "枚", "CoinGecko", "/api/v3/coins/{id}", "2026-12-01T00:00:00Z", "2026-12-01T00:00:00Z", ""],
            ["total_supply", 10000000, "枚", "CoinGecko", "/api/v3/coins/{id}", "2026-12-01T00:00:00Z", "2026-12-01T00:00:00Z", ""],
            ["max_supply", 10000000, "枚", "CoinGecko", "/api/v3/coins/{id}", "2026-12-01T00:00:00Z", "2026-12-01T00:00:00Z", ""]);
        state_set($run, "scope", "done");
        state_set($run, "market", "done");
        reseal($run);
    ' "$1"
}
col() { # <run dir> <key> <column>: the first facts row with that key, that column
    awk -F'\t' -v k="$2" -v c="$3" '$1 == k { print $c; exit }' "$1/facts.tsv"
}

# ---- without a slug: exit 3, nothing registered or booked
cr_run bash "$ctl" init "基本面单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RUN_DIR="$home/$RUN_ID"
seed_supply "$RUN_DIR"
cr_run bash "$ctl" fundamentals "$RUN_ID"
cr_rc "fundamentals without a slug exits 3" 3
cr_out "the refusal says how to give the slug (--llama)" '--llama'
cr_eq "no slug registered after the refusal" "" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$RUN_DIR/scope.tsv")"
cr_eq "no tvl row after the refusal" "" "$(col "$RUN_DIR" tvl 2)"

# ---- happy path: the slug registers and the six rows are booked as computed by hand
cr_run bash "$ctl" fundamentals "$RUN_ID" --llama hyperliquid --basis "defillama 协议页"
cr_rc "fundamentals with a slug exits 0" 0
cr_eq "the slug is registered" "hyperliquid" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$RUN_DIR/scope.tsv")"
cr_eq "the slug row carries the basis" "defillama 协议页" "$(awk -F'\t' '$1 == "llama_slug" { print $3 }' "$RUN_DIR/scope.tsv")"
cr_eq "tvl is the stub's number" "1234567.5" "$(col "$RUN_DIR" tvl 2)"
cr_eq "tvl unit is USD" "USD" "$(col "$RUN_DIR" tvl 3)"
cr_eq "tvl names the provider" "DefiLlama" "$(col "$RUN_DIR" tvl 4)"
cr_eq "tvl endpoint is the requested path" "/tvl/hyperliquid" "$(col "$RUN_DIR" tvl 5)"
cr_eq "fees_30d is the hand-computed sum of the last 30 points" "30585" "$(col "$RUN_DIR" fees_30d 2)"
cr_eq "revenue_30d is the hand-computed sum of the last 30 points" "61170" "$(col "$RUN_DIR" revenue_30d 2)"
cr_eq "fees_1y does not fit the 35-day chart" "n.d." "$(col "$RUN_DIR" fees_1y 2)"
cr_eq "revenue_1y does not fit the 35-day chart" "n.d." "$(col "$RUN_DIR" revenue_1y 2)"
cr_eq "the 现有/需要 numbers are counted in days" "历史不足（现有 35 天，需要 365 天）" "$(col "$RUN_DIR" fees_1y 8)"
cr_eq "fees_30d names the provider series, not a hardcoded gross-fee label" "提供方 dailyFees 序列" \
    "$(col "$RUN_DIR" fees_30d 8 | grep -o '提供方 dailyFees 序列')"
cr_eq "fees_30d note no longer says 毛费用" "0" "$(col "$RUN_DIR" fees_30d 8 | grep -c '毛费用' || true)"
cr_eq "revenue_30d notes the 口径 协议收入" "协议收入" "$(col "$RUN_DIR" revenue_30d 8 | grep -o '协议收入')"
cr_eq "fees_30d as_of is the last chart point's date" "2026-12-07T00:00:00Z" "$(col "$RUN_DIR" fees_30d 6)"
cr_eq "fees_30d endpoint names the dataType" "/summary/fees/hyperliquid?dataType=dailyFees" "$(col "$RUN_DIR" fees_30d 5)"
cr_eq "non_circulating is total minus circ" "7000000" "$(col "$RUN_DIR" non_circulating 2)"
cr_eq "non_circulating is a 测算 row" "测算" "$(col "$RUN_DIR" non_circulating 4)"
cr_eq "non_circulating endpoint is -" "-" "$(col "$RUN_DIR" non_circulating 5)"
cr_eq "non_circulating unit is 枚" "枚" "$(col "$RUN_DIR" non_circulating 3)"
cr_eq "non_circulating's note names both inputs" "both" \
    "$(awk -F'\t' '$1 == "non_circulating" { print ($8 ~ /3000000/ && $8 ~ /10000000/ && $8 ~ /流通量/ && $8 ~ /总量/) ? "both" : "missing" }' "$RUN_DIR/facts.tsv")"
cr_eq "non_circulating's note carries both as_of values" "both" \
    "$(awk -F'\t' '$1 == "non_circulating" { n = gsub(/2026-12-01T00:00:00Z/, ""); print (n == 2) ? "both" : "missing" }' "$RUN_DIR/facts.tsv")"
cr_eq "all six rows have eight tab-separated columns" "" \
    "$(awk -F'\t' '$1 ~ /^(tvl|fees_30d|fees_1y|revenue_30d|revenue_1y|non_circulating)$/ && NF != 8 { print $1 }' "$RUN_DIR/facts.tsv" | paste -sd, -)"
cr_eq "the state moves to script" "script" "$(awk -F'\t' '$1 == "fundamentals" { print $2 }' "$RUN_DIR/state.tsv")"

cr_run bash "$ctl" next "$RUN_ID"
cr_out "after the script part next offers the done gate" '^NEXT: bash scripts/crypto_research_ctl.sh fundamentals .* --done$'

# ---- the gate refuses when topics lack claims (no auto-write)
cr_run bash "$ctl" fundamentals "$RUN_ID" --done
cr_rc "the gate exits 3 without claims" 3
cr_out "the gate names missing topics" '基本面主题还缺主张'
cr_eq "the gate wrote no claim rows" "0" "$(awk -F'\t' 'END { print NR + 0 }' "$RUN_DIR/claims.tsv")"
for t in inflation unlocks value_capture; do
  cr_run bash "$ctl" claim "$RUN_ID" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/$t"
  cr_rc "claim $t registers" 0
done
cr_run bash "$ctl" fundamentals "$RUN_ID" --done
cr_rc "the gate exits 0 after claims" 0
cr_out "the gate prints 基本面完成" '基本面完成'
cr_eq "exactly three claim rows" "3" "$(awk -F'\t' 'END { print NR + 0 }' "$RUN_DIR/claims.tsv")"
cr_run bash "$ctl" next "$RUN_ID"
cr_out "after the gate next is DONE or a later stage's command" '^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\.sh [a-z_]+ r[0-9]{3}-[0-9]{8})$'

# ---- routing: a state.tsv without a fundamentals row counts as todo (a pre-stage run)
cr_run bash "$ctl" init "没有基本面行的旧运行" --asset HYPE
cr_rc "second init exits 0" 0
RUN2="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN2" # the market stage is done, only the fundamentals row is missing
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(read_tsv write_atomic reseal);
    my ($run) = @ARGV;
    my @rows = grep { $_->[0] ne "fundamentals" } read_tsv("$run/state.tsv");
    write_atomic("$run/state.tsv", join("", map { join("\t", @$_) . "\n" } @rows));
    reseal($run);
' "$home/$RUN2"
cr_run bash "$ctl" next "$RUN2"
cr_out "a run without a fundamentals row is offered the script part" '^NEXT: bash scripts/crypto_research_ctl.sh fundamentals '
cr_no_out "the script part is offered without --done" '\-\-done'

# ---- the slug rules: 404, a non-numeric 2xx body, no response
cr_run bash "$ctl" init "标识不对" --asset HYPE
RUN3="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN3"
cr_run bash "$ctl" fundamentals "$RUN3" --llama nosuchprotocol --basis "随手写的"
cr_rc "a 404 TVL rejects the slug with exit 3" 3
cr_out "the refusal names the rejected slug" 'nosuchprotocol'
cr_eq "a rejected slug is not registered" "" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$home/$RUN3/scope.tsv")"
cr_eq "a rejected slug books no tvl row" "" "$(col "$home/$RUN3" tvl 2)"

cr_run bash "$ctl" init "响应不是数字" --asset HYPE
RUN4="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN4"
export FSTUB_MODE="nonnumber"
cr_run bash "$ctl" fundamentals "$RUN4" --llama hyperliquid --basis "defillama 协议页"
cr_rc "a 2xx body that is not a number rejects the slug with exit 3" 3
cr_eq "no slug registered on a non-number body" "" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$home/$RUN4/scope.tsv")"
export FSTUB_MODE="ok"

cr_run bash "$ctl" init "源不可用" --asset HYPE
RUN5="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN5"
export FSTUB_MODE="down"
cr_run bash "$ctl" fundamentals "$RUN5" --llama hyperliquid --basis "defillama 协议页"
cr_rc "no response still exits 0 and registers the slug" 0
cr_eq "the slug is registered even when DefiLlama is down" "hyperliquid" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$home/$RUN5/scope.tsv")"
cr_eq "tvl is n.d. when DefiLlama is down" "n.d." "$(col "$home/$RUN5" tvl 2)"
cr_eq "tvl reasons 源不可用" "源不可用" "$(col "$home/$RUN5" tvl 8 | grep -o '源不可用')"
cr_eq "fees_30d is n.d. too" "n.d." "$(col "$home/$RUN5" fees_30d 2)"
cr_eq "non_circulating still computes from the planted rows" "7000000" "$(col "$home/$RUN5" non_circulating 2)"
for t in inflation unlocks value_capture; do
  cr_run bash "$ctl" claim "$RUN5" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/r5-$t"
done
cr_run bash "$ctl" fundamentals "$RUN5" --done
cr_rc "the gate lets a fully n.d. stage complete" 0
cr_out "the gate names the 源不可用 items" '源不可用: .*tvl'
cr_run bash "$ctl" next "$RUN5"
cr_out "a down DefiLlama still reaches DONE or a later stage's command" '^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\.sh [a-z_]+ r[0-9]{3}-[0-9]{8})$'
export FSTUB_MODE="ok"

# ---- a registered slug without --llama: the request books rows instead of refusing
cr_run bash "$ctl" init "已登记标识复跑" --asset HYPE
RUN6="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN6"
cr_run bash "$ctl" fundamentals "$RUN6" --llama hyperliquid --basis "defillama 协议页"
cr_rc "the first run registers and books" 0
export FSTUB_MODE="tvl404"
cr_run bash "$ctl" fundamentals "$RUN6"
cr_rc "a re-run without --llama books rows instead of refusing" 0
cr_eq "the tvl row turns n.d. with 检索范围内未发现" "检索范围内未发现" "$(col "$home/$RUN6" tvl 8 | grep -o '检索范围内未发现')"
cr_eq "the fees rows are rebooked" "30585" "$(col "$home/$RUN6" fees_30d 2)"
export FSTUB_MODE="ok"
cr_run bash "$ctl" next "$RUN6"
cr_out "the re-run stays on the done gate" '^NEXT: bash scripts/crypto_research_ctl.sh fundamentals .* --done$'

# ---- a registered slug re-run on a 2xx body that is not a number: the n.d. row still carries its reason
cr_run bash "$ctl" init "已登记标识复跑遇非数字响应" --asset HYPE
RUN7="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
seed_supply "$home/$RUN7"
cr_run bash "$ctl" fundamentals "$RUN7" --llama hyperliquid --basis "defillama 协议页"
cr_rc "the first run with a slug registers and books" 0
export FSTUB_MODE="nonnumber"
cr_run bash "$ctl" fundamentals "$RUN7"
cr_rc "a re-run on a non-number body exits 0 instead of refusing" 0
cr_eq "tvl turns n.d. on the non-number re-run" "n.d." "$(col "$home/$RUN7" tvl 2)"
cr_eq "the n.d. tvl row names 检索范围内未发现" "检索范围内未发现" "$(col "$home/$RUN7" tvl 8 | grep -o '检索范围内未发现')"
cr_eq "the n.d. tvl note is not empty" 1 "$(col "$home/$RUN7" tvl 8 | grep -c .)"
cr_eq "the slug stays registered" "hyperliquid" "$(awk -F'\t' '$1 == "llama_slug" { print $2 }' "$home/$RUN7/scope.tsv")"
export FSTUB_MODE="ok"
for t in inflation unlocks value_capture; do
  cr_run bash "$ctl" claim "$RUN7" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/r7-$t"
done
cr_run bash "$ctl" fundamentals "$RUN7" --done
cr_rc "the gate lets the stage complete after that" 0

# ---- after scope: next offers market ∥ fundamentals; script part without supply skips non_circulating
cr_run bash "$ctl" init "并行竞态" --asset HYPE
cr_rc "parallel-race init exits 0" 0
RUNP="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
DIRP="$home/$RUNP"
# scope done, market/fundamentals still todo — no network; same ledger state next sees after a real scope
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set table_upsert reseal);
    my ($run) = @ARGV;
    state_set($run, "scope", "done");
    table_upsert($run, "scope.tsv", ["llama_slug", "hyperliquid", "defillama 协议页"]);
    reseal($run);
' "$DIRP"
cr_run bash "$ctl" next "$RUNP"
cr_out "after scope next offers market" '^NEXT: bash scripts/crypto_research_ctl\.sh market '
cr_out "after scope next offers fundamentals" '^NEXT: bash scripts/crypto_research_ctl\.sh fundamentals '
cr_out "after scope next notes parallel" '可并行'
cr_out "after scope next notes peer shortlist parallel" '同业短名单'
cr_no_out "after scope next does not yet offer verify" ' verify '
cr_run bash "$ctl" fundamentals "$RUNP"
cr_rc "fundamentals without market supply still exits 0" 0
cr_eq "tvl is booked without waiting for market" "1234567.5" "$(col "$DIRP" tvl 2)"
cr_eq "non_circulating is skipped while supply rows are absent" "" "$(col "$DIRP" non_circulating 2)"
cr_run bash "$ctl" next "$RUNP"
cr_out "with fund script done and market open next only offers market" '^NEXT: bash scripts/crypto_research_ctl\.sh market '
cr_no_out "next defers fundamentals --done until market is done" 'fundamentals .* --done'
cr_run bash "$ctl" fundamentals "$RUNP" --done
cr_rc "fundamentals --done without supply exits 3" 3
cr_out "the gate names market before --done" 'market'
seed_supply "$DIRP" # market supply appears (as if market finished)
for t in inflation unlocks value_capture; do
  cr_run bash "$ctl" claim "$RUNP" add --topic "$t" --text "检索范围内未发现" --source "https://example.test/rp-$t"
done
cr_run bash "$ctl" fundamentals "$RUNP" --done
cr_rc "fundamentals --done after supply derives non_circulating" 0
cr_eq "non_circulating is derived on --done" "7000000" "$(col "$DIRP" non_circulating 2)"
cr_out "the gate prints 基本面完成 after late derive" '基本面完成'

# ---- help lists the new subcommands
cr_run bash "$ctl" help
cr_rc "help exits 0" 0
cr_out "help lists fundamentals" 'crypto_research_ctl\.sh fundamentals '
cr_out "help lists claim" 'crypto_research_ctl\.sh claim '

for mode in ok holdersmissing holders429; do
    cr_run bash "$ctl" init "持币人收入：$mode" --asset HYPE
    RID="$CR_OUT"; d="$home/$RID"; seed_supply "$d"
    export FSTUB_MODE="$mode"
    cr_run bash "$ctl" fundamentals "$RID" --llama hyperliquid --basis "协议页"
    cr_rc "holder window is booked ($mode)" 0
    if [[ "$mode" == ok ]]; then
        cr_eq "a reported zero is not missing" 0 "$(col "$d" holders_revenue_90d 2)"
        cr_eq "35 fee observations cannot be a 90-day sum" n.d. "$(col "$d" fees_90d 2)"
        cr_eq "holders_revenue_90d names the provider series" "提供方 dailyHoldersRevenue 序列" \
            "$(col "$d" holders_revenue_90d 8 | grep -o '提供方 dailyHoldersRevenue 序列')"
        cr_eq "holders_revenue_90d note no longer asserts 非回购成交" "0" \
            "$(col "$d" holders_revenue_90d 8 | grep -c '非回购成交' || true)"
    else
        cr_eq "holder window stays missing ($mode)" n.d. "$(col "$d" holders_revenue_30d 2)"
        if [[ "$mode" == holders429 ]]; then
            cr_has "rate-limit reason remains a source failure" "$d/facts.tsv" '^holders_revenue_30d.*源不可用.*429'
        else
            cr_has "missing JSON field remains not found" "$d/facts.tsv" '^holders_revenue_30d.*检索范围内未发现.*totalDataChart'
        fi
    fi
done
export FSTUB_MODE="ok"

# ---- calendar-window coverage (rule change: daily charts may omit isolated zero-activity days):
# sum points in the last N UTC calendar days without inventing zero points; weekly buckets, duplicated
# days and spans shorter than N stay n.d. Expected sums are hand-counted (28 x 10 = 280) below.
sfx="$tmp/sfx"
mkdir -p "$sfx"
perl -MTime::Local -MJSON::PP -e '
    my ($fx) = @ARGV;
    my $day0 = int(Time::Local::timegm(0, 0, 0, 7, 11, 2026) / 86400); # 2026-12-07
    my (@pf, @pr, @thin);
    for my $off (-39 .. 0) {
        push @thin, [($day0 + $off) * 86400, 10] unless $off == -3 || $off == -17; # 28/30: under the 95% floor
        next if $off == -17; # one isolated missing day inside the last 30
        my $ep = ($day0 + $off) * 86400;
        push @pf, [$ep, 10];
        push @pr, [$ep, 20];
    }
    my @wk = map { [($day0 - (11 - $_) * 7) * 86400, 100] } 0 .. 11; # 77-day span, weekly buckets
    my @dup = map { [($day0 - (30 - $_)) * 86400, 5] } 0 .. 30;
    $dup[-2][0] = $dup[-1][0]; # duplicated last day inside last 30 days
    my $w = sub { my ($n, $pts) = @_; open my $h, ">", "$fx/$n" or die; print {$h} JSON::PP->new->canonical->encode({ totalDataChart => $pts }); close $h };
    $w->("fees_sparsecoin.json", \@pf); $w->("revenue_sparsecoin.json", \@pr);
    $w->("fees_thincoin.json", \@thin); $w->("revenue_thincoin.json", \@thin);
    $w->("fees_weeklycoin.json", \@wk); $w->("revenue_weeklycoin.json", \@wk);
    $w->("fees_dupcoin.json", \@dup);   $w->("revenue_dupcoin.json", \@dup);
' "$sfx"
sstub="$tmp/sstub.sh"
cat > "$sstub" <<'EOF'
#!/usr/bin/env bash
set -u
url="$1"; out="$2"
case "$url" in
    *api.llama.fi/tvl/*) printf '%s\n' 200; printf '0\n' > "$out"; exit 0 ;;
    *"/summary/fees/"*)
        rest="${url#*summary/fees/}"; slug="${rest%%\?*}"
        f=""
        case "$url" in
            *dataType=dailyFees) f="fees_${slug}.json" ;;
            *dataType=dailyRevenue) f="revenue_${slug}.json" ;;
        esac
        if [[ -n "$f" && -f "$SFSTUB_FX/$f" ]]; then printf '%s\n' 200; cat "$SFSTUB_FX/$f" > "$out"; exit 0; fi
        ;;
esac
printf '%s\n' 404; printf '{}' > "$out"; exit 0
EOF
export SFSTUB_FX="$sfx" CRYPTO_RESEARCH_FETCH="bash $sstub"

for slug in sparsecoin thincoin weeklycoin dupcoin; do
    cr_run bash "$ctl" init "日度窗口日历覆盖：$slug" --asset HYPE
    cr_rc "init exits 0 for $slug" 0
    rid="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
    d="$home/$rid"
    seed_supply "$d"
    cr_run bash "$ctl" fundamentals "$rid" --llama "$slug" --basis "提供方日度费用序列"
    cr_rc "fundamentals script exits 0 for $slug" 0
    if [[ "$slug" == sparsecoin ]]; then
        cr_eq "sparse daily 30d sums the 29 present days without adding zeros (29x10=290)" "290" "$(col "$d" fees_30d 2)"
        cr_eq "sparse daily revenue 30d is 29x20=580" "580" "$(col "$d" revenue_30d 2)"
        cr_has "sparse 30d note discloses 29/30 recorded days" "$d/facts.tsv" '^fees_30d\t.*30 个自然日.*29/30 天有记录'
        cr_eq "sparse 90d still short of 40-day span" "n.d." "$(col "$d" fees_90d 2)"
        cr_eq "sparse 90d reason counts calendar span 40 days" "历史不足（现有 40 天，需要 90 天）" "$(col "$d" fees_90d 8)"
        cr_eq "sparse 1y reason counts calendar span 40 days" "历史不足（现有 40 天，需要 365 天）" "$(col "$d" fees_1y 8)"
    elif [[ "$slug" == thincoin ]]; then
        cr_eq "28 of 30 recorded days is not summed" "n.d." "$(col "$d" fees_30d 2)"
        cr_has "thin coverage reason names the floor" "$d/facts.tsv" '^fees_30d\t.*n\.d\..*28 天有记录.*95%'
    elif [[ "$slug" == weeklycoin ]]; then
        cr_eq "weekly buckets are not a 30d daily sum" "n.d." "$(col "$d" fees_30d 2)"
        # 5 weekly points in 30 days (end_day, -7, -14, -21, -28 >= end_day-29) = 16.7% coverage
        cr_has "weekly bucket refusal names 5/30 recorded days under the 95% floor" "$d/facts.tsv" '^fees_30d\t.*n\.d\..*5 天有记录.*95%'
    else
        cr_eq "duplicated UTC day in window is refused" "n.d." "$(col "$d" fees_30d 2)"
        cr_has "duplicate day reason names repetition" "$d/facts.tsv" '^fees_30d\t.*n\.d\..*重复'
    fi
done
export CRYPTO_RESEARCH_FETCH="bash $stub"
