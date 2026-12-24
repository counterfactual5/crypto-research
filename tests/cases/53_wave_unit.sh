# 53_wave_unit.sh — wave orchestration hint: after scope READY lists market∥fundamentals∥claims∥
# peer shortlist; after market+fundamentals done moves to thesis verify; after thesis to wave 2;
# after valuation/risk/report prints WAVE: done. Offline: Ledger.pm seeds state; no network.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"

cr_run bash "$ctl" init "波次单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"; RUN_DIR="$home/$RUN_ID"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave before scope exits 0" 0
cr_out "wave 0 before scope" '^WAVE: 0'
cr_out "wave 0 ready scope" 'READY: W0_scope'
cr_out "wave 0 packet" 'PACKET: W0_scope'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "scope", "done");
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave 1 after scope exits 0" 0
cr_out "wave 1" '^WAVE: 1'
cr_out "wave 1 ready market" 'W1_market'
cr_out "wave 1 ready fundamentals" 'W1_fundamentals'
cr_out "wave 1 ready supply claims" 'W1_supply_claims'
cr_out "wave 1 ready value capture" 'W1_value_capture'
cr_out "wave 1 ready peer shortlist" 'W1_peer_shortlist'
cr_out "wave 1 notes one worker per READY packet" '每个 READY 包各开一个 worker'
cr_no_out "wave 1 with no peers.tsv runs without perl warnings" 'Use of uninitialized value'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, $_, "done") for qw(market fundamentals);
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave thesis after fund exits 0" 0
cr_out "wave thesis" '^WAVE: thesis'
cr_out "wave thesis ready verify" 'READY: W_thesis_verify'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "thesis_verify", "ok");
    state_set($run, "thesis", "done");
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave 2 after thesis exits 0" 0
cr_out "wave 2" '^WAVE: 2'
cr_out "wave 2 ready peer add" 'W2_peer_add'
cr_out "wave 2 ready valuation" 'W2_valuation'
cr_no_out "wave 2 with no peers.tsv runs without perl warnings" 'Use of uninitialized value'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "valuation", "done");
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave 3 after valuation exits 0" 0
cr_out "wave 3" '^WAVE: 3'
cr_out "wave 3 ready risk only" '^READY: W3_risk$'
cr_no_out "wave 3 never offers report draft in parallel with risk" '^READY:.*W3_report_draft'
cr_no_out "wave 3 never emits W3_report_draft packet alongside risk" '^PACKET: W3_report_draft'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "risk", "done");
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave 4 draft after risk exits 0" 0
cr_out "wave 4 draft stage after risk" '^WAVE: 4'
cr_out "wave 4 offers report draft once risk is done" '^READY: W3_report_draft$'
cr_no_out "W4_report is not READY while chapters 1-7 are unwritten" '^READY:.*W4_report'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(narrative_set reseal);
    my ($run) = @ARGV;
    for my $c (1 .. 7) { narrative_set($run, $c, "第 $c 章草稿 {{facts:price}}", "2026-12-09T00:00:00Z") }
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave 4 report after risk and chapters exits 0" 0
cr_out "wave 4 report stage after chapters" '^WAVE: 4'
cr_out "wave 4 ready report after chapters" '^READY: W4_report$'
cr_no_out "W3_report_draft is no longer READY once chapters are written" '^READY:.*W3_report_draft'

perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, "report", "done");
    reseal($run);
' "$RUN_DIR"

cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave done exits 0" 0
cr_out "wave done" '^WAVE: done'

# ---- Task #26 (red tests): W_thesis_verify HINT gives real run id, light path and verify done / self next steps
cr_run bash "$ctl" init "波次核验提示" --asset HYPE
cr_rc "wave hint fixture init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RUN_DIR="$home/$RUN_ID"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(state_set reseal);
    my ($run) = @ARGV;
    state_set($run, $_, "done") for qw(scope market fundamentals);
    state_set($run, "thesis_verify", "核验未完成（轻档已就绪：请完成 research 检索与两名独立核验者投票后重跑 verify）");
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" wave "$RUN_ID"
cr_rc "wave W_thesis_verify exits 0" 0
cr_out "wave W_thesis_verify HINT prints real run id not placeholder" "^HINT: bash scripts/crypto_research_ctl\\.sh verify $RUN_ID\$"
cr_no_out "wave W_thesis_verify has no literal <运行编号> placeholder" '<运行编号>'
cr_out "wave W_thesis_verify names light verify done step" 'verify done'
cr_out "wave W_thesis_verify names light ledger directory" 'docs/\.local/research'
cr_out "wave W_thesis_verify mentions self fallback with plan.md" 'self.*plan\.md|plan\.md.*self'
