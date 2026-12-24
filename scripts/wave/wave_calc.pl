#!/usr/bin/perl
# wave_calc.pl <run dir>
# Read-only: print the current orchestration wave and which parallel packets are READY
# (references/orchestration.md). Does not write the ledger. Exit: 0 ok | 2 usage.
use strict;
use warnings;
use Ledger qw(state_get claims_rows peers_rows narrative_rows);

my $usage = "usage: wave_calc.pl <run dir>\n";
my $run = shift @ARGV or die $usage;
die "wave_calc: $run is not a run directory\n" unless -d $run;
die $usage if @ARGV;

sub st { return state_get($run, $_[0]) // '' }

sub has_topic {
    my ($topic) = @_;
    for my $c (claims_rows($run)) {
        return 1 if ($c->[1] // '') eq $topic;
    }
    return 0;
}

sub emit_packet { # <id>
    my ($id) = @_;
    print "PACKET: $id\treferences/waves/$id.md\n";
}

my $scope = st('scope');
my $market = st('market');
my $fund = st('fundamentals');
my $tv = st('thesis_verify');
my $thesis = st('thesis');
my $val = st('valuation');
my $risk = st('risk');
my $report = st('report');
my @peers = peers_rows($run);
my $n_peers = scalar @peers;

# ---- wave 0: identity
if ($scope ne 'done') {
    print "WAVE: 0\n";
    print "阶段：范围（串行）\n";
    print "READY: W0_scope\n";
    emit_packet('W0_scope');
    print "NOTE: 本波只有范围；完成后再 wave\n";
    exit 0;
}

# ---- wave 1: market ∥ fundamentals ∥ supply claims ∥ peer shortlist
if ($market ne 'done' || $fund ne 'done') {
    my @ready;
    push @ready, 'W1_market' if $market ne 'done';
    if ($fund eq '' || $fund eq 'todo') {
        push @ready, 'W1_fundamentals';
    }
    elsif ($fund eq 'script') {
        # script booked; --done needs claims — still wave-1 parallel with claim packets
        push @ready, 'W1_fundamentals_done' if $market eq 'done';
    }
    push @ready, 'W1_supply_claims' unless has_topic('inflation') && has_topic('unlocks');
    push @ready, 'W1_value_capture' unless has_topic('value_capture');
    push @ready, 'W1_peer_shortlist' if $n_peers == 0;

    print "WAVE: 1\n";
    print "阶段：行情 ∥ 基本面 ∥ 供给/捕获主张 ∥ 同业短名单\n";
    print 'READY: ' . join(' ', @ready) . "\n";
    emit_packet($_) for @ready;
    print "NOTE: 本波每个 READY 包各开一个 worker，同一轮派齐；宿主能发起并行 worker 则并行派出，否则计划里写降级原因后本线程按 READY 顺序做完；共享运行目录，只经 ctl 写账本；汇合再 wave\n";
    print "NOTE: W1_peer_shortlist 只选题，不对竞品跑完整投研；peer add 在论点后（WAVE 2）\n";
    if ($market ne 'done') {
        print "HINT: bash scripts/crypto_research_ctl.sh market <运行编号>\n";
    }
    if ($fund eq '' || $fund eq 'todo') {
        print "HINT: bash scripts/crypto_research_ctl.sh fundamentals <运行编号>   # 无 llama_slug 时加 --llama / --basis\n";
    }
    elsif ($fund eq 'script' && $market eq 'done') {
        print "HINT: bash scripts/crypto_research_ctl.sh fundamentals <运行编号> --done   # 须先 claim 三主题\n";
    }
    exit 0;
}

# ---- serial: thesis / verify (not parallelizable with peer add)
if ($tv eq '' || $tv =~ /\A无已确认主张/ || $tv =~ /\A核验未完成/) {
    print "WAVE: thesis\n";
    print "阶段：论点核验（串行；可派 research 两名独立核验者）\n";
    print "READY: W_thesis_verify\n";
    emit_packet('W_thesis_verify');
    print "NOTE: verify 只建档/导入；gather 与两票在 research 轻档内完成并跑通轻档 verify done 后再跑主账本 verify\n";
    print "NOTE: 轻档目录 $run/research（轻档账本在 $run/research/docs/.local/research/）；轻档 claim add 用位置参数且主张文本须逐字等于主账本第 3 列\n";
    my $rid = ($run =~ m{([^/]+)\z})[0];
    print "HINT: bash scripts/crypto_research_ctl.sh verify $rid\n";
    print "HINT: 若上次 verify 停在核验未完成，不要空刷主账本 verify：先看上次输出的「轻档现状」「原因 cNN：」，在轻档补登记/投票并跑轻档 verify done 后再跑上面的 verify\n";
    print "HINT: 无子代理或用户要求串行时可走 self 自查：在 $run/research/docs/.local/research/plan.md 写「派发不可用：<具体原因>」，用 RESEARCH_VOTER=self 投第 1、2 两票后轻档 verify done，再重跑 verify（结果 ok（非独立）并在报告披露）；详见 references/waves/W_thesis_verify.md\n";
    exit 0;
}
if ($thesis ne 'done') {
    print "WAVE: thesis\n";
    print "阶段：论点登记与闸门（串行）\n";
    print "READY: W_thesis_register\n";
    emit_packet('W_thesis_register');
    print "HINT: bash scripts/crypto_research_ctl.sh thesis <运行编号> --done\n";
    exit 0;
}

# ---- wave 2: peer add (thin) — assumptions/scenarios often same agent as valuation
if ($val ne 'done') {
    my @ready;
    push @ready, 'W2_peer_add' if $n_peers == 0;
    push @ready, 'W2_valuation';
    print "WAVE: 2\n";
    print "阶段：同业薄取数 ∥ 估值登记与测算（peer 可先于假设；--done 仍串在测算后）\n";
    print 'READY: ' . join(' ', @ready) . "\n";
    emit_packet($_) for @ready;
    print "NOTE: 本波每个 READY 包各开一个 worker，同一轮派齐；同业不对竞品跑完整投研；第二法须有持币人路径；supply_12m 吃解锁表\n";
    if ($n_peers == 0) {
        print "HINT: bash scripts/crypto_research_ctl.sh peer <运行编号> add --coingecko <id> --llama <slug> --basis \"<依据>\"\n";
    }
    print "HINT: bash scripts/crypto_research_ctl.sh valuation <运行编号>   # 或 --done\n";
    exit 0;
}

# ---- wave 3 then 4: risk, then report chapters (narrative is gated on risk done), then execution + report --done
if ($risk ne 'done') {
    print "WAVE: 3\n";
    print "阶段：风险（串行；风险 done 后才起草报告章）\n";
    print "READY: W3_risk\n";
    emit_packet('W3_risk');
    print "NOTE: 本波只有风险；narrative set/list 都受风险 done 闸约束，报告起草不与风险并行，以免盲写占位草稿\n";
    print "HINT: bash scripts/crypto_research_ctl.sh risk <运行编号> --done\n";
    exit 0;
}
if ($report ne 'done') {
    my %drafted = map { ($_->[0] // '') => 1 } grep { ($_->[1] // '') ne '' } narrative_rows($run);
    my @missing = grep { !$drafted{$_} } qw(1 2 3 4 5 6 7);
    print "WAVE: 4\n";
    if (@missing) {
        print "阶段：报告起草（风险已完成，串行）\n";
        print "READY: W3_report_draft\n";
        emit_packet('W3_report_draft');
        print "NOTE: 本波只有起草一个包，不与其他包并行；每章单行、用占位引用、占位前后写清指标名，补齐未写章（" . join('、', @missing) . "）后再 wave\n";
        print "HINT: bash scripts/crypto_research_ctl.sh narrative <运行编号> set --chapter <1-7> --text \"<带占位引用的单行文字>\"\n";
        exit 0;
    }
    print "阶段：报告执行卡与渲染（串行）\n";
    print "READY: W4_report\n";
    emit_packet('W4_report');
    print "HINT: bash scripts/crypto_research_ctl.sh report <运行编号> --done\n";
    exit 0;
}

print "WAVE: done\n";
print "阶段：全部完成\n";
print "READY:\n";
print "NOTE: 交付 BRIEF；过程日志勿混进结论\n";
exit 0;
