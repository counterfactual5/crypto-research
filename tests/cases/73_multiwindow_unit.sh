# The three windows imply distinct peer revenue multiples: 10x, 5x and 2x.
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
    my %v=(p01_market_cap=>365, p01_fees_30d=>3, p01_fees_90d=>18, p01_fees_1y=>182.5,
        p01_revenue_30d=>3, p01_revenue_90d=>18, p01_revenue_1y=>182.5,
        fees_30d=>30, fees_90d=>45, fees_1y=>73,
        revenue_30d=>30, revenue_90d=>45, revenue_1y=>73);
    facts_upsert($run, map { [$_,$v{$_},"USD","DefiLlama","-",$ts,$ts,""] } sort keys %v);
    peers_append($run, ["peer-a", "peer-a", "test"]);
    state_set($run, "thesis", "done"); reseal($run);
' "$run"
fval() { awk -F '\t' -v key="$1" '$1==key {print $2}' "$run/facts.tsv"; }
cr_run bash "$ctl" valuation "$id"
cr_rc "default calculation succeeds" 0
cr_eq "default multiple uses 365-day actual revenue" 2 "$(fval peer_median_mult_revenue)"
cr_eq "30-day comparison is retained separately" 10 "$(fval compare_30d_peer_median_mult_revenue)"
cr_run bash "$ctl" valuation "$id" --window 90d
cr_rc "90-day basis can be selected explicitly" 0
cr_eq "90-day basis applies to the peer" 5 "$(fval peer_median_mult_revenue)"
cr_eq "basis is written to the facts ledger" 90 "$(fval valuation_window_days)"
cr_run bash "$ctl" valuation "$id"
cr_rc "recalculation without an option succeeds" 0
cr_eq "recalculation preserves the selected basis" 90 "$(fval valuation_window_days)"
cr_run bash "$ctl" valuation "$id" --window 7d
cr_rc "invalid valuation window is rejected" 2

cr_run bash "$ctl" valuation "$id" --window 30d
cr_rc "30-day basis can be selected explicitly" 0
cr_eq "30-day calculation does not duplicate comparisons indefinitely" 10 "$(fval peer_median_mult_revenue)"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert reseal);
    facts_upsert($ARGV[0], ["p01_revenue_90d","n.d.","USD","DefiLlama","-","-","-","历史不足"]);
    reseal($ARGV[0]);
' "$run"
cr_run bash "$ctl" valuation "$id" --window 90d
cr_rc "missing peer data is a disclosed valuation limitation" 0
cr_eq "unavailable selected window cannot borrow the 30-day value" n.d. "$(fval peer_median_mult_revenue)"
cr_eq "the short comparison remains usable" 10 "$(fval compare_30d_peer_median_mult_revenue)"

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

# The main window is unchanged; only the short-window comparison becomes stale.
cr_run bash "$ctl" valuation "$id" --window 365d
cr_rc "a long-window rerun restores the main valuation basis" 0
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
