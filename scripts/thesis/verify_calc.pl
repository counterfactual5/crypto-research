#!/usr/bin/perl
# verify_calc.pl <run dir> — the script part of the verify command (docs/design/pipeline.md §3). It hands
# the claims whose 核验状态 is 未核验 to the research skill's light profile in <run dir>/research/ and
# imports the export: a claim whose text matches an exported row byte for byte becomes 已确认 with the
# research reference, the quote check and independence kept as given, and a 标注 naming whatever is not
# clean; the whole table is widened to the ten-column shape. The verdict lands in state.tsv as
# thesis_verify: ok (every confirmed claim in the ledger has independence attested), ok（非独立） (any
# confirmed claim is not attested), 源不可用（…） (research absent, init or export failed — then the command
# still exits 0) or 核验未完成（…） when export is empty after init or no ledger claim ends up 已确认
# (exit 0 with NEXT steps — not a hard fail of the first verify). A repeat recomputes the verdict and
# dispute summary over all confirmed ledger rows, never over this pass's new matches alone.
# Exit: 0 ok / 源不可用 / 核验未完成 | 3 nothing to verify or thesis already done. One write, one reseal.
use strict;
use warnings;
use Encode ();
use Ledger qw(claims_rows claims_import_verify state_get state_set reseal);

my $usage = "usage: verify_calc.pl <run dir>\n";
my $run = shift @ARGV or die $usage;
die "verify_calc: $run is not a run directory\n" unless -d $run;

sub gate_fail { print STDERR "GATE: $_[0]\n"; exit 3 }

# the verdict freezes with the thesis stage: once that stage is done, verify writes nothing (the
# valuation and the report read exactly this verdict, docs/design/pipeline.md §3)
gate_fail('论点阶段已完成，核验结果不再改写；要补做核验，另起一个新运行')
    if (state_get($run, 'thesis') // '') eq 'done';

my $entry = $ENV{CR_RESEARCH_CMD} // '';
die "verify_calc: no research command configured (CR_RESEARCH_CMD)\n" if $entry eq '';

# ---------------------------------------------------------------- the claims waiting for a verdict

my @open_rows = grep { ( @$_ >= 6 ? $_->[5] : '' ) eq '未核验' } claims_rows($run);
gate_fail('账本里没有核验状态是 未核验 的主张：先用 claim <运行编号> add 登记主张，再核验')
    unless @open_rows;

# ---------------------------------------------------------------- the research entry command

# one command split on whitespace; the entry itself is the first token that names a path (the others are
# usually an interpreter), so an absent script is "not installed" even when the command also names bash
my @cmd = grep { length } split ' ', $entry;
my $entry_path = $cmd[0];
for my $t (@cmd) { if ($t =~ m{/}) { $entry_path = $t; last } }

sub entry_present { # a token with a slash is a path; a bare name is looked up on PATH, because that is
    # how the shell that runs the command will find it
    my ($p) = @_;
    return -e $p if $p =~ m{/};
    return 1 if grep { -e "$_/$p" } grep { length && -d } split /:/, ($ENV{PATH} // '');
    return 0;
}

sub source_unavailable { # <inner text, without the closing paren> [<hint line>]: the verdict is 源不可用（<inner>）,
    # every open claim keeps 未核验 and is flagged 未独立核验, the command exits 0. The closing paren is the
    # fullwidth one whatever the inner text holds (docs/design/pipeline.md §3), so one format serves every cause
    my ($inner, $hint) = @_;
    state_set($run, 'thesis_verify', "源不可用（$inner）");
    state_set($run, 'thesis_verify_disputes', '-');
    claims_import_verify($run, map { $_->[0] => [ '未核验', '-', '-', '-', '未独立核验' ] } @open_rows);
    reseal($run);
    print "核验源不可用（$inner）\n";
    print "未独立核验：待核验的主张没有第二个核验者反驳，账本里标「未独立核验」\n";
    print "$hint\n" if defined $hint && $hint ne '';
    exit 0;
}

source_unavailable("未装 research：$entry",
    '提示：装上 research skill（git clone https://github.com/counterfactual5/research.git ~/.agents/skills/research）'
    . '可让主张得到独立核验，检索与研究能力也更强。')
    unless entry_present($entry_path);

# ---------------------------------------------------------------- driving the research entry

my $rdir = "$run/research"; # the light run lives here; the run's own seal does not cover it
mkdir $rdir unless -d $rdir;
my $errf = "$rdir/.entry-stderr"; # the entry's stderr, kept out of the export rows

sub shq { my ($s) = @_; $s =~ s/'/'\\''/g; return "'$s'" }

sub run_entry { # <args...> -> (exit code, stdout): the command with stderr parked in a file, no shell
    # variables expanded (the tokens are quoted for /bin/sh, which is what backticks run)
    my $line = join(' ', map { shq($_) } (@cmd, @_)) . " 2>" . shq($errf);
    my $out = `$line`;
    my $status = $?;
    my $signal = $status & 127; # a process killed by a signal leaves 0 in the exit-code bits: 128 + signal
    return ( $signal ? 128 + $signal : $status >> 8, $out );
}

sub failed_line { # <exit code> <stdout> -> the first line of the output, or the signal when there was none
    my ($rc, $out) = @_;
    my $why = first_line($out);
    $why = '被信号终止（信号 ' . ($rc - 128) . '），没有输出' if $rc >= 128 && $why eq '（没有输出）';
    return $why;
}

sub first_line { # <stdout> -> the first non-empty line of the stdout, else of the parked stderr; a tab
    # cannot enter a state.tsv cell
    my ($out) = @_;
    my $err = '';
    if (open my $e, '<', $errf) { $err = do { local $/; <$e> }; close $e }
    for my $src ($out, $err) {
        for my $l (split /\n/, $src // '') {
            $l =~ s/\s+\z//;
            $l =~ s/\t/ /g;
            return $l if $l ne '';
        }
    }
    return '（没有输出）';
}

# a run already active in the directory is reused (a repeat must not init again); otherwise the light run
# opens with a question listing the claims waiting for a verdict, one a line, in table order
my ($rc_run, ) = run_entry('run', $rdir);
if ($rc_run != 0) {
    my $question = '核验以下 ' . scalar(@open_rows) . " 条主张：逐条给出来源、引句核对与独立性\n"
                 . join("\n", map { '- ' . $_->[2] } @open_rows) . "\n";
    my ($rc_init, $out_init) = run_entry('init', $rdir, $question, 'light');
    if ($rc_init != 0) {
        source_unavailable('research init 失败：退出码 ' . $rc_init . '：' . failed_line($rc_init, $out_init));
    }
}

my ($rc_exp, $out_exp) = run_entry('export-refs', $rdir);
if ($rc_exp != 0) {
    source_unavailable('导出失败：退出码 ' . $rc_exp . '：' . failed_line($rc_exp, $out_exp));
}

# ---------------------------------------------------------------- the export

# ten columns (legacy nine still accepted): run id, claim id, source id, URL, source quality, quote check,
# independence, claim, quote, [vote dispute]. Dispute `-` or absent means clean; `争议:…` means a confirmed
# claim still carries refuted vote(s) — BRIEF 必须知道 must surface it; ok vs ok（非独立） unchanged.
my @export_rows;
for my $l (split /\n/, $out_exp) {
    next if $l =~ /\A\s*\z/;
    push @export_rows, [split /\t/, $l, -1];
}

if (!@export_rows) {
    # First verify often only inits the light archive; empty export is "not done yet", not a broken run.
    my $rid = ($run =~ m{([^/]+)\z})[0];
    state_set($run, 'thesis_verify',
              '核验未完成（轻档已就绪：请完成 research 检索与两名独立核验者投票后重跑 verify）');
    state_set($run, 'thesis_verify_disputes', '-');
    reseal($run);
    print "核验未完成：research 轻档已初始化（或导出为空），还没有已确认主张\n";
    print "下一步：在轻档 research/ 里完成检索 / 抓取，先 verify plan 预留派发 id，再派两名核验者（RESEARCH_VOTER=dN），再执行\n";
    print "NEXT: bash scripts/crypto_research_ctl.sh verify $rid\n";
    exit 0;
}

my $rid = ($export_rows[0][0] // '') =~ /\Ar[0-9a-z]+\z/ ? $export_rows[0][0] : '';

# a claim matches the first export row whose claim column equals its text cell byte for byte
my %updates;
my %reset; # an open claim research did not confirm goes back to dashes: a 未独立核验 flag left by an earlier
           # degrade must not outlive the verdict it belonged to
for my $cr (@open_rows) {
    my ($m) = grep { ( $_->[7] // '' ) eq ( $cr->[2] // '' ) } @export_rows;
    if ($m) {
        my @flag;
        push @flag, '引句未核对' unless ( $m->[5] // '' ) eq 'ok';
        push @flag, '非独立核验（' . ( $m->[6] // '' ) . '）' unless ( $m->[6] // '' ) eq 'attested';
        my $dispute = $m->[9] // '';
        if ($dispute ne '' && $dispute ne '-' && $dispute =~ /争议/) {
            push @flag, "核验有争议票（$dispute）";
        }
        $updates{ $cr->[0] } = [
            '已确认',
            'research:' . ( $m->[0] // '' ) . '/' . ( $m->[1] // '' ),
            ( $m->[5] // '' ),
            ( $m->[6] // '' ),
            @flag ? join('；', @flag) : '-',
        ];
    }
    else {
        $reset{ $cr->[0] } = [ '未核验', '-', '-', '-', '-' ];
    }
}
# an export row is unmatched when no claim of the table carries its text — not only among the open ones:
# on a repeat the rows confirmed before are still claims of this run and must not be reported as missing
my %known_texts = map { ( $_->[2] // '' ) => 1 } claims_rows($run);
my @unmatched = grep { !exists $known_texts{ $_->[7] // '' } } @export_rows;

# ---------------------------------------------------------------- write once, reseal once

claims_import_verify($run, %updates, %reset);
my @confirmed_after = grep { ( $_->[5] // '' ) eq '已确认' } claims_rows($run);
# summaries and independence come from the persisted post-import table: a repeat that matches no NEW open
# claim must neither flip ok（非独立） to ok nor wipe a dispute summary BRIEF has to surface
my $all_attested = 1;
my @dispute_summaries;
for my $r (@confirmed_after) {
    $all_attested = 0 unless ( $r->[8] // '' ) eq 'attested';
    # the script runs in byte semantics: avoid negated CJK character classes, and cut the snippet on
    # decoded characters so substr never splits a multi-byte glyph
    if (( $r->[9] // '' ) =~ /核验有争议票（(.+?)）/) {
        my $dispute = $1;
        my $snip = Encode::decode( 'UTF-8', $r->[2] // '' );
        $snip = substr( $snip, 0, 24 ) . '…' if length($snip) > 24;
        $snip = Encode::encode( 'UTF-8', $snip );
        push @dispute_summaries, ( $r->[0] // '' ) . "（$snip；$dispute）";
    }
}
my %confirmed_id = map { ( $_->[0] // '' ) => 1 } @confirmed_after;
my @still_open_ids = map { $_->[0] // '' } grep { !exists $confirmed_id{ $_->[0] // '' } } @open_rows;

# no confirmed claim anywhere in the ledger: even with non-empty export rows (e.g. the light run verified
# rewritten paraphrases instead of ledger claim texts) the verification is not done — next/wave key on
# 核验未完成 to keep routing back to verify
if (!@confirmed_after) {
    my $main_id = ( $run =~ m{([^/]+)\z} )[0];
    state_set($run, 'thesis_verify',
              '核验未完成（导出非空但 0 条主张与账本原文匹配：轻档须逐字登记账本 claims.tsv 第 3 列原文）');
    state_set($run, 'thesis_verify_disputes', '-');
    reseal($run);

    print "核验来源：research:$rid\n" if $rid ne '';
    print "核验未完成：导出非空，但主账本没有任何一条主张被标为已确认\n";
    print "未核验账本主张（未匹配原文）：" . join('、', @still_open_ids) . "\n";
    for my $m (@unmatched) {
        print "未匹配 research:" . ( $m->[0] // '' ) . '/' . ( $m->[1] // '' ) . '：账本里没有这条原文的主张' . "\n";
    }
    print "下一步：在轻档 research/ 里把上面主账本主张的第 3 列原文逐字登记为待核验主张（不要登记 scout 改写句或译文），完成检索、verify plan 与两票核验并 verify done 后重跑 verify\n";
    print "NEXT: bash scripts/crypto_research_ctl.sh verify $main_id\n";
    exit 0;
}

state_set($run, 'thesis_verify', $all_attested ? 'ok' : 'ok（非独立）');
state_set($run, 'thesis_verify_disputes', @dispute_summaries ? join('；', @dispute_summaries) : '-');
reseal($run);

print "核验来源：research:$rid\n" if $rid ne '';
for my $cr (@open_rows) {
    my $u = $updates{ $cr->[0] } or next;
    print "已确认 $cr->[0]：$u->[1]（引句核对 $u->[2]，独立性 $u->[3]，标注 $u->[4]）\n";
}
print "核验争议：" . join('；', @dispute_summaries) . "\n" if @dispute_summaries;
print "未核验账本主张（未匹配原文）：" . join('、', @still_open_ids) . "\n" if @still_open_ids;
for my $m (@unmatched) {
    print "未匹配 research:" . ( $m->[0] // '' ) . '/' . ( $m->[1] // '' ) . '：账本里没有这条原文的主张' . "\n";
}
exit 0;
