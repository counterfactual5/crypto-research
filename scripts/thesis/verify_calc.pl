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

# Light ledgers are plain TSVs under docs/.local/research/; this script only reads them, never edits them.
sub light_tsv {
    my ($path) = @_;
    return () unless -f $path;
    open my $h, '<:raw', $path or return ();
    my @rows;
    while (my $l = <$h>) {
        chomp $l;
        push @rows, [ split /\t/, $l, -1 ];
    }
    close $h;
    return @rows;
}

# Mirrors research _research_ledger.pl verify_list order (importance then source quality then cid, capped at
# 6 central claims in light profile and 25 otherwise) so reason lines explain why a row never exported.
sub light_state {
    my ($rdir) = @_;
    my $lb = "$rdir/docs/.local/research";
    my @prof = light_tsv("$lb/profile.tsv");
    my $profile = @prof && ($prof[0][0] // '') ne '' ? $prof[0][0] : 'standard';
    my $max_c = $profile eq 'light' ? 6 : 25;
    my @c = light_tsv("$lb/claims.tsv");
    my @v = light_tsv("$lb/votes.tsv");
    my @f = light_tsv("$lb/fetch.tsv");
    my %qual = (primary => 0, secondary => 1, blog => 2, forum => 3, unreliable => 4, failed => 4);
    my %fq = map { $_->[0] => ($qual{$_->[1]} // 4) } @f;
    my @central = sort { ($fq{$a->[1]} // 4) <=> ($fq{$b->[1]} // 4) || $a->[0] cmp $b->[0] }
        grep { ($_->[2] // '') eq 'central' } @c;
    my @top = @central > $max_c ? @central[0 .. $max_c - 1] : @central;
    my %on = map { $_->[0] => 1 } @top;
    return ($lb, $max_c, \@c, \@v, \%on);
}

sub light_tally {
    my ($cid, $votes) = @_;
    my ($up, $re, $un) = (0, 0, 0);
    for my $v (@$votes) {
        next unless ($v->[0] // '') eq $cid;
        my $k = $v->[2] // '';
        $up++ if $k eq 'upheld';
        $re++ if $k eq 'refuted';
        $un++ if $k eq 'unverifiable';
    }
    my $t = 'open';
    $t = 'refuted' if $re >= 2;
    $t = 'confirmed' if $t eq 'open' && $up >= 2;
    $t = 'unverifiable' if $t eq 'open' && ($un >= 2 || $up + $re + $un >= 3);
    return ($t, $up, $re);
}

sub print_open_diagnostics {
    my ($rdir, $ledger_claims, $open_ids, $export_rows) = @_;
    my %open_want = map { $_ => 1 } @$open_ids;
    my ($lb, $max_c, $lclaims, $lvotes, $on) = light_state($rdir);
    my %ledger_text = map { ($_->[2] // '') => 1 } @$ledger_claims;
    my $any = 0;
    for my $cr (@$ledger_claims) {
        my ($cid, $t) = ($cr->[0] // '', $cr->[2] // '');
        next unless $open_want{$cid} && ($cr->[5] // '') eq '未核验';
        my $detail = '';
        my @ex = grep { ($_->[3] // '') eq $t } @$lclaims;
        if (!@ex) {
            my $ws_t = $t;
            $ws_t =~ s/\s+//g;
            my @ws = grep { my $x = $_->[3] // ''; $x =~ s/\s+//g; $x eq $ws_t } @$lclaims;
            if (@ws) {
                my $ids = join(', ', map { $_->[0] } @ws);
                $detail = "轻档 $ids 的主张与原文只差空白字符（逐字节比对要求空格/换行完全一致；把主账本第 3 列整格复制给轻档，勿手敲重排）";
            } else {
                $detail = '未在轻档逐字登记同名原文（轻档 claims.tsv 里没有逐字相同的文本；可能只登记了改写句、拆分短句或翻译）';
            }
        } else {
            my @parts;
            for my $lc (@ex) {
                my ($lcid, $imp, $qc) = ($lc->[0] // '', $lc->[2] // '', $lc->[5] // '-');
                if ($imp ne 'central') {
                    push @parts, $imp eq 'clause'
                        ? "轻档 $lcid 记为 clause（须一手源且引句核对 ok 才免投票导出，当前引句核对 $qc）"
                        : "轻档 $lcid 重要性为 $imp（轻档只给名单内 central 投票，supporting/tangential 不投票也不导出）";
                } elsif (!$on->{$lcid}) {
                    push @parts, "轻档 $lcid 是 central 但未进核验名单（超出 $max_c 条 central 预算，未投票不导出）";
                } else {
                    my ($tl, $up, $re) = light_tally($lcid, $lvotes);
                    push @parts,
                        $tl eq 'refuted'        ? "轻档 $lcid 被两票反驳（refuted，upheld $up / refuted $re，不会导出）"
                        : $tl eq 'unverifiable' ? "轻档 $lcid 裁决为 unverifiable（upheld $up / refuted $re，未获两票确认）"
                        : $tl eq 'confirmed'    ? "轻档 $lcid 票决已 confirmed 但未出现在本次导出（检查轻档导出，重跑 verify）"
                        :                         "轻档 $lcid 票数未齐（当前 upheld $up / refuted $re，未到两票同向）";
                }
            }
            $detail = join('；', @parts);
        }
        print "原因 $cid：$detail\n";
        $any = 1;
    }
    my @unmatched_export = grep { !exists $ledger_text{ $_->[7] // '' } } @$export_rows;
    if (@unmatched_export) {
        print '轻档另有 ' . scalar(@unmatched_export) . " 条已确认主张在主账本找不到逐字原文（常见为轻档改写句或漏带（备注：…）后缀，改写句不会自动匹配主账本）；主账本未引它们可忽略，要引用须让两边文本逐字一致\n";
        $any = 1;
    }
    if ($any) {
        print "处理方向：① 要某条主张被确认，把主账本第 3 列原文整格逐字登记进轻档（central、来源尽量一手以排进前 6 预算）并投票确认；"
            . "② 长段不必改原文：可在 thesis --done 前用主账本 claim add 追加可核验的原子短主张，论点 --claim 引新短句编号，长段留背景；"
            . "③ 被反驳且支撑论点的，在 thesis --done 前撤回引用它的论点（或换论点）后再推进。\n";
    }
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
    source_unavailable('导出失败：退出码 ' . $rc_exp . '：' . failed_line($rc_exp, $out_exp),
        '脱困说明：若退出码 3 且上面是 VERIFY GATE，说明轻档名单内还有主张没过轻档 verify done——这不是模型局限；去轻档补投票或用 W_thesis_verify 的 self 通路跑通 verify done 后重跑 verify 即可。只有轻档确实反复跑不通才按 thesis.md 记源不可用降级');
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
    my ($lb, $max_c, $lclaims, $lvotes, $on) = light_state($rdir);
    if (!@$lclaims) {
        print "轻档现状：轻档目录 $lb 已就绪，但 claims.tsv 里 0 条主张（首次 verify 只 init 了空轻档，不会自动替你检索或投票）\n";
    } else {
        my @statuses = map {
            my ($t, $u, $r) = light_tally($_->[0], $lvotes);
            "$_->[0]=$t(up:$u,re:$r)"
        } grep { $on->{$_->[0]} } @$lclaims;
        print '轻档现状：共 ' . scalar(@$lclaims) . " 条轻档主张，核验名单（central，预算前 $max_c 条）内 "
            . scalar(@statuses) . ' 条[' . (@statuses ? join(', ', @statuses) : '空') . ']'
            . "（名单内主张已有裁决却无一 confirmed、或没有 central 主张时，轻档 verify done 可过但 export-refs 仍为空）\n";
    }
    print "下一步：按下面命令链在轻档完成「来源 → 逐字登记主张 → 投票 → 轻档 verify done」，再重跑主账本 verify（轻档命令全是位置参数，切勿套用主账本 claim add --topic/--text 语法）：\n";
    print "  [1] 加检索角度与来源（light 预算 angle≤3、fetch≤6，已完成的步骤跳过）：$entry angle add \"$rdir\" \"<主题标签>\" \"<查询词>\"  →  $entry source add \"$rdir\" \"<https URL>\" \"<标题>\" \"<主题标签>\" high（回显 taken s01）  →  $entry source fetch \"$rdir\" s01 primary（source fetch 第 3 参数是 primary|secondary|blog|forum|unreliable|failed，不是 high）\n";
    print "  [2] 逐字登记主张：先读主账本 claims.tsv 第 3 列原文，再 $entry claim add \"$rdir\" s01 '<第 3 列逐字原文（含（备注：…）后缀一起带，含\$务必单引号）>' '<页面原文引句>' central（位置参数顺序：目录 来源id 主张 引文 重要性；只有 central 才进投票名单）\n";
    print "  [3] 核对实际上名单并预留核验人：$entry verify open \"$rdir\"  →  $entry verify plan \"$rdir\"（记住每条主张预留的 dN，核验票上的 dN 必须来自这里的预留）\n";
    print "  [4] 两名独立核验者各投一票：RESEARCH_VOTER=<该条预留第1个dN> $entry verify vote \"$rdir\" <轻档cid> '<主张回显>' 1 upheld high '<证据>'  再换另一个预留 dN 投第 2 票（vote 位置参数：轻档cid 主张回显 票号1或2 upheld|refuted|unverifiable 置信度high|medium|low 证据）\n";
    print "  [5] 轻档过闸并回主账本导入：$entry verify done \"$rdir\"（必须退 0，退 3 说明名单里还有主张未齐两票同向）  →  bash scripts/crypto_research_ctl.sh verify $rid\n";
    print "  [self 自查通路：仅限用户明确要求串行/不派子代理或宿主无子代理能力] 先在 $lb/plan.md 写一行「派发不可用：<具体原因>」（全角冒号），对同一轻档主张用 RESEARCH_VOTER=self 分别投第 1、2 两票，再执行第 [5] 步；导入后 thesis_verify = ok（非独立），BRIEF/REPORT 自动披露「核验未独立」，不得自称独立核验 ok。\n";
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
    my @ledger_all = claims_rows($run);
    print_open_diagnostics($rdir, \@ledger_all, \@still_open_ids, \@export_rows);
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
if (@still_open_ids || @unmatched) {
    my @ledger_all = claims_rows($run);
    print_open_diagnostics($rdir, \@ledger_all, \@still_open_ids, \@export_rows);
}
exit 0;
