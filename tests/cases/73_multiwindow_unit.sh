# The three windows imply distinct peer revenue multiples: 10x, 5x and 2x.
# Default-window discipline: 365d preferred; short primary only when 365d peer n<2 (被迫短窗).
ctl="$CR_ROOT/scripts/crypto_research_ctl.sh"
home="$(cr_tmp)/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH=/no-such-test-fetch
cr_run bash "$ctl" init "多窗口单测" --asset AAVE
cr_rc "multiwindow fixture initializes" 0
id="$CR_OUT"; run="$CRYPTO_RESEARCH_HOME/$id"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert peers_append state_set reseal);
    my ($run)=@ARGV; my $ts="2026-12-07T00:00:00Z";
    # Two peers with identical window multiples so medians stay 10x/5x/2x (need n≥2 for 365d discipline).
    my %v=(p01_market_cap=>365, p01_fees_30d=>3, p01_fees_90d=>18, p01_fees_1y=>182.5,
        p01_revenue_30d=>3, p01_revenue_90d=>18, p01_revenue_1y=>182.5,
        p02_market_cap=>365, p02_fees_30d=>3, p02_fees_90d=>18, p02_fees_1y=>182.5,
        p02_revenue_30d=>3, p02_revenue_90d=>18, p02_revenue_1y=>182.5,
        fees_30d=>30, fees_90d=>45, fees_1y=>73,
        revenue_30d=>30, revenue_90d=>45, revenue_1y=>73);
    facts_upsert($run, map { [$_,$v{$_},"USD","DefiLlama","-",$ts,$ts,""] } sort keys %v);
    peers_append($run, ["peer-a", "peer-a", "test"], ["peer-b", "peer-b", "test"]);
    state_set($run, "thesis", "done"); reseal($run);
' "$run"
fval() { awk -F '\t' -v key="$1" '$1==key {print $2}' "$run/facts.tsv"; }
cr_run bash "$ctl" valuation "$id"
cr_rc "default calculation succeeds" 0
cr_eq "default multiple uses 365-day actual revenue" 2 "$(fval peer_median_mult_revenue)"
cr_eq "30-day comparison is retained separately" 10 "$(fval compare_30d_peer_median_mult_revenue)"
cr_eq "90-day comparison is retained separately" 5 "$(fval compare_90d_peer_median_mult_revenue)"
# 30d median is exactly 5× the 365d median — threshold is strict >5×, so no 不宜解读 stamp.
note30() { awk -F'\t' -v key="$1" '$1==key {print $8; exit}' "$run/facts.tsv"; }
cr_eq "exactly 5× 365d does not stamp 不宜解读 on 30d" "0" \
    "$(perl -e 'print ((index(shift, "不宜解读") >= 0) ? 1 : 0)' "$(note30 compare_30d_tp_method1)")"
cr_eq "exactly 2.5× 365d does not stamp 不宜解读 on 90d" "0" \
    "$(perl -e 'print ((index(shift, "不宜解读") >= 0) ? 1 : 0)' "$(note30 compare_90d_tp_method1)")"
cr_eq "365d primary skips duplicate compare_365d keys" "" "$(awk -F'\t' '$1 ~ /^compare_365d_/ { print $1; exit }' "$run/facts.tsv")"
cr_eq "default window note is not forced" "-" "$(fval valuation_window_note)"
cr_run bash "$ctl" valuation "$id" --window 90d
cr_rc "short window refused while 365d peers are enough" 3
cr_out "refusal names the 365d default discipline" '默认窗应是 365d'

# Thin 30d peer flows → median 30× vs 365d 2× (>5×) → compare TP becomes 不宜解读; median kept.
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run)=@ARGV; my $ts="2026-12-07T00:00:00Z";
    # market_cap 365 / (fees_30d 1 × 365/30) = 365/12.166… = 30× vs 365d mult 2 → ratio 15 >5
    facts_upsert($run,
        ["p01_fees_30d",1,"USD","DefiLlama","-",$ts,$ts,""],
        ["p01_revenue_30d",1,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_fees_30d",1,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_revenue_30d",1,"USD","DefiLlama","-",$ts,$ts,""]);
    reseal($run);
' "$run"
cr_run bash "$ctl" valuation "$id"
cr_rc "calc with pathological 30d peer flows succeeds" 0
cr_eq "30-day median still booked for audit" 30 "$(perl -e 'printf "%.12g\n", shift' "$(fval compare_30d_peer_median_mult_revenue)")"
cr_eq "30-day compare TP suppressed as n.d." "n.d." "$(fval compare_30d_tp_method1)"
cr_has "30-day compare TP names 不宜解读" "$run/facts.tsv" 'compare_30d_tp_method1\tn\.d\.\t.*不宜解读'
cr_eq "90-day compare at 2.5× still not 不宜解读" "0" \
    "$(perl -e 'print ((index(shift, "不宜解读") >= 0) ? 1 : 0)' "$(note30 compare_90d_tp_method1)")"
# Restore peer 30d flows used by later cases (exactly 5× again).
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run)=@ARGV; my $ts="2026-12-07T00:00:00Z";
    facts_upsert($run,
        ["p01_fees_30d",3,"USD","DefiLlama","-",$ts,$ts,""],
        ["p01_revenue_30d",3,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_fees_30d",3,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_revenue_30d",3,"USD","DefiLlama","-",$ts,$ts,""]);
    reseal($run);
' "$run"
cr_run bash "$ctl" valuation "$id"
cr_rc "restored 30d peer flows recalculate" 0

# Wipe 1y peer flows so 365d effective n=0; short window becomes 被迫短窗.
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run)=@ARGV; my $ts="2026-12-07T00:00:00Z";
    facts_upsert($run,
        ["p01_fees_1y","n.d.","USD","DefiLlama","-",$ts,$ts,"历史不足"],
        ["p01_revenue_1y","n.d.","USD","DefiLlama","-",$ts,$ts,"历史不足"],
        ["p02_fees_1y","n.d.","USD","DefiLlama","-",$ts,$ts,"历史不足"],
        ["p02_revenue_1y","n.d.","USD","DefiLlama","-",$ts,$ts,"历史不足"]);
    reseal($run);
' "$run"
cr_run bash "$ctl" valuation "$id" --window 90d
cr_rc "90-day basis allowed when 365d peers are insufficient" 0
cr_eq "90-day basis applies to the peer" 5 "$(fval peer_median_mult_revenue)"
cr_eq "basis is written to the facts ledger" 90 "$(fval valuation_window_days)"
cr_eq "forced-short note is booked" "被迫短窗" "$(fval valuation_window_note)"
cr_has "forced-short reason names 365d sample" "$run/facts.tsv" 'valuation_window_note\t被迫短窗\t.*365d 同业'
cr_eq "90-day main window still retains the 30-day comparison" 10 "$(fval compare_30d_peer_median_mult_revenue)"
cr_eq "90-day comparison mirrors the selected window" 5 "$(fval compare_90d_peer_median_mult_revenue)"
cr_eq "90-day main window writes compare_365d peer_flow_n" "0" "$(fval compare_365d_valuation_peer_flow_n)"
cr_eq "compare_365d tp is n.d. under single/zero peer" "n.d." "$(fval compare_365d_tp_method1)"
cr_has "compare_365d tp names 单同业情景" "$run/facts.tsv" 'compare_365d_tp_method1\tn\.d\.\t.*单同业情景'
cr_run bash "$ctl" valuation "$id"
cr_rc "recalculation without an option succeeds" 0
cr_eq "recalculation keeps short window while 365d still short" 90 "$(fval valuation_window_days)"
cr_run bash "$ctl" valuation "$id" --window 7d
cr_rc "invalid valuation window is rejected" 2

cr_run bash "$ctl" valuation "$id" --window 30d
cr_rc "30-day basis can be selected when 365d peers are insufficient" 0
cr_eq "30-day calculation does not duplicate comparisons indefinitely" 10 "$(fval peer_median_mult_revenue)"
cr_eq "30-day main window still retains the 90-day comparison" 5 "$(fval compare_90d_peer_median_mult_revenue)"
cr_has "30-day calc books compare_365d_tp_method1" "$run/facts.tsv" '^compare_365d_tp_method1\t'
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    facts_upsert($ARGV[0],
        ["p01_revenue_90d","n.d.","USD","DefiLlama","-","-","-","历史不足"],
        ["p02_revenue_90d","n.d.","USD","DefiLlama","-","-","-","历史不足"],
        ["p01_fees_90d","n.d.","USD","DefiLlama","-","-","-","历史不足"],
        ["p02_fees_90d","n.d.","USD","DefiLlama","-","-","-","历史不足"]);
    reseal($ARGV[0]);
' "$run"
cr_run bash "$ctl" valuation "$id" --window 90d
cr_rc "missing peer data is a disclosed valuation limitation" 0
cr_eq "unavailable selected window cannot borrow the 30-day value" n.d. "$(fval peer_median_mult_revenue)"
cr_eq "the short comparison remains usable" 10 "$(fval compare_30d_peer_median_mult_revenue)"
cr_eq "the medium comparison discloses the missing peer window" n.d. "$(fval compare_90d_peer_median_mult_revenue)"

cr_run bash "$ctl" claim "$id" add --topic value_capture --text "治理提议开展回购" --source 'https://example.test/proposal'
cr_rc "a proposed buyback claim is registered" 0
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(write_atomic reseal);
    my $path="$ARGV[0]/claims.tsv";
    open my $fh,"<",$path or die $!; my @rows=<$fh>; close $fh;
    for (@rows) { s/\t未核验(?=\t|\n)/\t已确认/; }
    write_atomic($path,join("",@rows)); reseal($ARGV[0]);
' "$run"
cr_has "the proposal fixture is verified but still a proposal" "$run/claims.tsv" '回购.*已确认'
cr_run bash "$ctl" catalyst "$id" add --date 2026-12-10 --source 'https://example.test/proposal' --text "回购提议" --impact high --progress executed --evidence c01
cr_rc "a verified proposal cannot back execution" 1
cr_run bash "$ctl" catalyst "$id" add --date 2026-12-10 --source 'https://example.test/proposal' --text "回购提议" --impact high --progress proposed --evidence c01 --observe "治理投票结果"
cr_rc "proposal can be tracked without implying execution" 0

# Restore 1y peers: bare calc must upgrade back to 365d (default discipline).
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    my ($run)=@ARGV; my $ts="2026-12-07T00:00:00Z";
    facts_upsert($run,
        ["p01_fees_1y",182.5,"USD","DefiLlama","-",$ts,$ts,""],
        ["p01_revenue_1y",182.5,"USD","DefiLlama","-",$ts,$ts,""],
        ["p01_revenue_90d",18,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_fees_1y",182.5,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_revenue_1y",182.5,"USD","DefiLlama","-",$ts,$ts,""],
        ["p02_revenue_90d",18,"USD","DefiLlama","-",$ts,$ts,""]);
    reseal($run);
' "$run"
cr_run bash "$ctl" valuation "$id"
cr_rc "a bare calc upgrades to 365d when peers return" 0
cr_eq "upgraded primary is 365d" 365 "$(fval valuation_window_days)"
cr_eq "forced-short note cleared" "-" "$(fval valuation_window_note)"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    facts_upsert($ARGV[0], ["p01_revenue_30d",6,"USD","DefiLlama","-","-","-",""]);
    reseal($ARGV[0]);
' "$run"
cr_run bash "$ctl" valuation "$id" --done
cr_rc "the gate refuses a stale short comparison" 3
cr_out "the gate names the stale comparison key" '账本里的登记改了.*compare_30d_peer_median_mult_revenue'

cr_run bash "$ctl" claim "$id" add --topic event_execution --text "协议执行了另一项治理提案" --source 'https://example.test/executed'
cr_rc "execution evidence can be registered separately" 0
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(write_atomic reseal);
    my $path="$ARGV[0]/claims.tsv";
    open my $fh,"<",$path or die $!; my @rows=<$fh>; close $fh;
    for (@rows) { s/\t未核验(?=\t|\n)/\t已确认/; }
    write_atomic($path,join("",@rows)); reseal($ARGV[0]);
' "$run"
cr_run bash "$ctl" catalyst "$id" add --date 2026-12-10 --source 'https://example.test/executed' --text "回购已经执行" --impact high --progress executed --evidence c02
cr_rc "another verified execution does not prove this event" 1
cr_run bash "$ctl" catalyst "$id" add --date 2026-12-10 --source 'https://example.test/executed' --text "协议执行了另一项治理提案" --impact high --progress executed --evidence c02
cr_rc "the matching verified execution can be recorded" 0
