#!/usr/bin/perl
# verify_calc.pl <run dir> — the script part of the verify command (docs/design/pipeline.md §3). It hands
# the claims whose 核验状态 is 未核验 to the research skill's light profile in <run dir>/research/ and
# imports the export: a claim whose text matches an exported row byte for byte becomes 已确认 with the
# research reference, the quote check and independence kept as given, and a 标注 naming whatever is not
# clean; the whole table is widened to the ten-column shape. The verdict lands in state.tsv as
# thesis_verify: ok, 源不可用（…） (research absent, init or export failed — then the command still
# exits 0) or 无已确认主张（…） (exit 3). A repeat overwrites the previous verdict.
# Exit: 0 ok or 源不可用 | 3 nothing to verify or nothing confirmed. One write pass, one reseal.
use strict;
use warnings;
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
gate_fail('账本里没有核验状态是 未核验 的主张：先用 claim <运行编号> add 登记主张（无主张的主题由 fundamentals --done 代写），再核验')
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

# nine columns: run id, claim id, source id, URL, source quality, quote check, independence, claim, quote
my @export_rows;
for my $l (split /\n/, $out_exp) {
    next if $l =~ /\A\s*\z/;
    push @export_rows, [split /\t/, $l, -1];
}

if (!@export_rows) {
    state_set($run, 'thesis_verify', '无已确认主张（research 导出成功但没有已确认的主张）');
    reseal($run);
    gate_fail('research 导出成功，但没有一条已确认的主张（thesis_verify 记为 无已确认主张）：'
            . '把核验做完再重跑 verify，或撤回相关论点');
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
state_set($run, 'thesis_verify', 'ok');
reseal($run);

print "核验来源：research:$rid\n" if $rid ne '';
for my $cr (@open_rows) {
    my $u = $updates{ $cr->[0] } or next;
    print "已确认 $cr->[0]：$u->[1]（引句核对 $u->[2]，独立性 $u->[3]，标注 $u->[4]）\n";
}
for my $m (@unmatched) {
    print "未匹配 research:" . ( $m->[0] // '' ) . '/' . ( $m->[1] // '' ) . '：账本里没有这条原文的主张' . "\n";
}
exit 0;
