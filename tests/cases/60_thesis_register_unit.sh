# 60_thesis_register_unit.sh — the thesis stage's register commands and gate on a run whose verify has
# already recorded 源不可用 (the cheapest verdict): id allocation t/s/e per kind, the row shapes of
# pipeline.md §1, every refusal one by one with nothing written, the drop status cell, the gate's rules
# (no thesis, missing signpost, the auto-written 检索范围内未发现 catalyst, 源不可用 naming), next routing,
# tamper detection and the usage surface. Expected values are the column table of docs/design/pipeline.md
# §1, hand-copied here. Offline: no research entry, a fetch command that never runs.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh"           # thesis never fetches
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"  # nobody installed research there

cr_run bash "$ctl" init "论点阶段单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RUN_DIR="$home/$RUN_ID"

# seed what the stage reads: the three earlier stages done and two facts; verify then writes its verdict
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert state_set reseal);
    my ($run) = @ARGV;
    facts_upsert($run,
        ["fees_30d", 123000000, "USD", "DefiLlama", "/summary/fees/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", "inputs: 30 天之和"],
        ["tvl", 735421096.75, "USD", "DefiLlama", "/tvl/hyperliquid", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN_DIR"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/tokenomics"
cr_eq "the first claim gets c01" "c01" "$CR_OUT"
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "回购开关存在，2026 年未开启" --source "https://docs.example/buyback"
cr_eq "the second claim gets c02" "c02" "$CR_OUT"

cr_run bash "$ctl" next "$RUN_ID"
cr_out "with fundamentals done next offers verify" '^NEXT: bash scripts/crypto_research_ctl.sh verify '
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify with an absent research entry exits 0" 0
cr_out "verify names 源不可用" '源不可用（未装 research：'
jrows() { awk -F'\t' 'END { print NR + 0 }' "$RUN_DIR/judgments.tsv" 2>/dev/null; }
jcol() { awk -F'\t' -v k="$1" -v c="$2" '$1 == k { print $c }' "$RUN_DIR/judgments.tsv"; }
cr_eq "claims stay 未核验 after the absent entry" "未核验" "$(awk -F'\t' '$1 == "c01" { print $6 }' "$RUN_DIR/claims.tsv")"
cr_eq "claims are widened to ten columns anyway" "" "$(awk -F'\t' 'NF != 10 { print $1 }' "$RUN_DIR/claims.tsv")"

cr_run bash "$ctl" next "$RUN_ID"
cr_out "after 源不可用 next offers the thesis gate" '^NEXT: bash scripts/crypto_research_ctl.sh thesis .* --done$'

# ---- the gate before anything is registered
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "the gate with nothing registered exits 3" 3
cr_out "the empty gate names thesis add" 'thesis .* add|一条有效论点'
cr_eq "the refused gate wrote no judgments.tsv" "" "$(ls "$RUN_DIR/judgments.tsv" 2>/dev/null)"

# ---- thesis add: id allocation and the row shape of pipeline.md §1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "排放递减叠加回购，HYPE 处于通缩" --claims c01,c02 --facts fees_30d,tvl
cr_rc "thesis add with claims and facts exits 0" 0
cr_eq "the first thesis gets t01" "t01" "$CR_OUT"
cr_eq "the thesis row holds the type word" "thesis" "$(jcol t01 2)"
cr_eq "the thesis 论点 column is -" "-" "$(jcol t01 3)"
cr_eq "the thesis row holds the text" "排放递减叠加回购，HYPE 处于通缩" "$(jcol t01 4)"
cr_eq "the thesis row keeps the citation order given" "c01;c02;fees_30d;tvl" "$(jcol t01 11)"
cr_eq "the thesis status is -" "-" "$(jcol t01 12)"
cr_eq "the thesis 登记时间 is a UTC timestamp" "1" "$(jcol t01 13 | grep -Ec '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$')"
cr_eq "the thesis row has thirteen columns" "13" "$(awk -F'\t' '$1 == "t01" { print NF }' "$RUN_DIR/judgments.tsv")"

cr_run bash "$ctl" thesis "$RUN_ID" add --text "费用跌则协议收入跌" --facts fees_30d
cr_eq "the second thesis gets t02" "t02" "$CR_OUT"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "回购即将把流通量打下去" --claims c02
cr_eq "the third thesis gets t03" "t03" "$CR_OUT"

cr_run bash "$ctl" thesis "$RUN_ID" list
cr_rc "thesis list exits 0" 0
cr_out "thesis list shows the first thesis" '排放递减叠加回购'
cr_out "thesis list shows the third thesis" '回购即将把流通量打下去'
cr_out "thesis list shows the citation cell" 'c01;c02;fees_30d;tvl'

# ---- the refusals of thesis add, one by one; nothing written
n_before="$(jrows)"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "什么都不引"
cr_rc "a thesis without claims and facts is a usage error" 2
cr_run bash "$ctl" thesis "$RUN_ID" add --text "引用不存在的主张" --claims c99
cr_rc "an unknown claim id is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "引用不存在的事实" --facts nosuchkey
cr_rc "an unknown fact key is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "" --claims c01
cr_rc "an empty thesis is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "$(printf 'a\tb')" --claims c01
cr_rc "a tab in the thesis is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "引用清单只有分隔符" --claims ,
cr_rc "a claim list of separators only is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "引用清单里有空项" --claims c01,,c02
cr_rc "an empty item in the claim list is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "事实清单里有空项" --facts fees_30d,
cr_rc "an empty item in the fact list is refused" 1
cr_eq "the refused theses wrote nothing" "$n_before" "$(jrows)"

# ---- comma-separated --claims / --facts trim surrounding spaces; empty item after trim and . [推断] still refused
n_before="$(jrows)"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "引用清单空格后留空项" --claims "c01, "
cr_rc "a trailing comma followed by a space is still an empty item" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "事实清单空格后留空项" --facts "fees_30d,  "
cr_rc "a trailing space-comma on --facts is still an empty item" 1
cr_run bash "$ctl" thesis "$RUN_ID" add --text "主观判断偏多 [推断]. 年化通胀实测为 999%" --claims c01
cr_rc "an [推断] before an ASCII period does not exempt the next unmarked sentence in thesis add" 1
cr_out "the ASCII-period orphan refusal names 999%" '999%'
cr_eq "the refused trim/sentence theses wrote nothing" "$n_before" "$(jrows)"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "排放占 2.7% 的论点引用带空格" --claims " c01 , c02 " --facts " fees_30d , tvl "
cr_rc "spaces around commas in --claims and --facts are accepted" 0
TRIM_TID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_eq "trimmed citations are stored without stray spaces" "c01;c02;fees_30d;tvl" "$(jcol "$TRIM_TID" 11)"
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis "$TRIM_TID" --reason "逗号空格测试完毕撤回，不影响后续闸门断言"
cr_rc "dropping the temporary trim test thesis restores the original active set" 0

# ---- signpost: the three cells are mandatory, the thesis must exist
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "DefiLlama 近 30 天协议费用" --threshold "低于 1 亿美元" --at "每月 5 日公布后"
cr_rc "signpost add exits 0" 0
cr_eq "the first signpost gets s01" "s01" "$CR_OUT"
cr_eq "the signpost row names its thesis twice (论点 and 引用)" "both" \
    "$(awk -F'\t' '$1 == "s01" { print ($3 == "t01" && $11 == "t01") ? "both" : "wrong" }' "$RUN_DIR/judgments.tsv")"
cr_eq "the signpost keeps observe/threshold/at in columns 5-7" "DefiLlama 近 30 天协议费用|低于 1 亿美元|每月 5 日公布后" \
    "$(awk -F'\t' '$1 == "s01" { print $5 "|" $6 "|" $7 }' "$RUN_DIR/judgments.tsv")"
cr_eq "the signpost dates and impact stay -" "-|-" "$(awk -F'\t' '$1 == "s01" { print $8 "|" $10 }' "$RUN_DIR/judgments.tsv")"

n_before="$(jrows)"
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --threshold "低于 1 亿美元" --at "每月 5 日"
cr_rc "a signpost without --observe is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --at "每月 5 日"
cr_rc "a signpost without --threshold is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿"
cr_rc "a signpost without --at is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "" --threshold "低于 1 亿" --at "每月 5 日"
cr_rc "an empty observe is refused" 1
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t99 --observe "费用" --threshold "低于 1 亿" --at "每月 5 日"
cr_rc "a signpost under an unknown thesis is refused" 1
cr_eq "the refused signposts wrote nothing" "$n_before" "$(jrows)"

# ---- catalyst: date, source and text mandatory; impact and date shape are usage
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-01-15 --source "https://docs.example/unlock" --text "团队份额首次解锁 860 万枚" --impact high
cr_rc "catalyst add exits 0" 0
cr_eq "the first catalyst gets e01" "e01" "$CR_OUT"
cr_eq "the catalyst row holds date/source/impact in columns 8-10" "2027-01-15|https://docs.example/unlock|high" \
    "$(awk -F'\t' '$1 == "e01" { print $8 "|" $9 "|" $10 }' "$RUN_DIR/judgments.tsv")"
cr_eq "the catalyst text is column 4" "团队份额首次解锁 860 万枚" "$(awk -F'\t' '$1 == "e01" { print $4 }' "$RUN_DIR/judgments.tsv")"

n_before="$(jrows)"
cr_run bash "$ctl" catalyst "$RUN_ID" add --source "https://docs.example/x" --text "升级" --impact high
cr_rc "a catalyst without a date is refused" 1
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-01-15 --text "升级" --impact high
cr_rc "a catalyst without a source is refused" 1
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-01-15 --source "https://docs.example/x" --impact high
cr_rc "a catalyst without a text is refused" 1
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-01-15 --source "https://docs.example/x" --text "升级" --impact urgent
cr_rc "an unknown impact is a usage error" 2
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027/01/15 --source "https://docs.example/x" --text "升级" --impact high
cr_rc "a malformed date is a usage error" 2
cr_eq "the refused catalysts wrote nothing" "$n_before" "$(jrows)"

# ---- drop: reason mandatory, thesis must exist, the row stays with 已撤回（原因）
n_before="$(jrows)"
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis t99 --reason "写错了"
cr_rc "dropping an unknown thesis is refused" 1
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis t03
cr_rc "dropping without a reason is refused" 1
cr_eq "the refused drops wrote nothing" "$n_before" "$(jrows)"
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis t03 --reason "引用的主张没有核验通过"
cr_rc "dropping t03 exits 0" 0
cr_eq "the dropped row stays in the table" "$n_before" "$(jrows)"
cr_eq "the dropped row carries 已撤回（原因）" "已撤回（引用的主张没有核验通过）" "$(jcol t03 12)"

# ---- the gate with 源不可用: signposts mandatory, confirmed claims not (that rule needs an ok verdict)
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "the gate with a thesis missing its signpost exits 3" 3
cr_out "the gate names the thesis without a signpost" 't02.*路标|路标.*t02'
cr_no_out "the dropped thesis is not named" 't03'
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t02 --observe "近 30 天协议收入" --threshold "低于 9000 万美元" --at "每月 5 日公布后"
cr_eq "the second signpost gets s02" "s02" "$CR_OUT"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "under 源不可用 the gate passes on unverified citations" 0
cr_out "the gate prints 论点完成" '论点完成'
cr_out "the gate repeats the 核验源不可用 reason" '核验源不可用（未装 research：'
cr_eq "state.tsv records thesis done" "done" "$(awk -F'\t' '$1 == "thesis" { print $2 }' "$RUN_DIR/state.tsv")"
cr_eq "a catalyst existed so none was auto-written" "0" "$(awk -F'\t' '$4 == "检索范围内未发现" { n++ } END { print n + 0 }' "$RUN_DIR/judgments.tsv")"

cr_run bash "$ctl" next "$RUN_ID"
cr_out "after the gate the last line starts with DONE: or is a later stage's command" \
    "^(DONE:.*|NEXT: bash scripts/crypto_research_ctl\\.sh [a-z_]+ $RUN_ID)\$"
cr_out "with DONE the line before it says 论点完成，with a handover next names the stage it hands to" \
    '^(论点完成|阶段：)'

# ---- the auto-written catalyst on a fresh run without one
cr_run bash "$ctl" init "没有催化的运行" --asset HYPE
RUN2="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RUN2_DIR="$home/$RUN2"
perl -I"$CR_ROOT/scripts/ledger" -e '
    use Ledger qw(facts_upsert state_set reseal);
    my ($run) = @ARGV;
    facts_upsert($run, ["fees_30d", 1, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
    state_set($run, $_, "done") for qw(scope market fundamentals);
    reseal($run);
' "$RUN2_DIR"
cr_run bash "$ctl" claim "$RUN2" add --topic inflation --text "年化排放约 2.7%" --source "https://docs.example/t"
cr_run bash "$ctl" verify "$RUN2"
cr_run bash "$ctl" thesis "$RUN2" add --text "排放递减" --claims c01
cr_run bash "$ctl" signpost "$RUN2" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" thesis "$RUN2" --done
cr_rc "the gate without any catalyst still passes" 0
cr_eq "the gate wrote exactly one explicit not-searched catalyst" "1" "$(awk -F'\t' '$2 == "catalyst" && $4 == "未登记催化（不代表已检索）" { n++ } END { print n + 0 }' "$RUN2_DIR/judgments.tsv")"
cr_eq "the auto-written catalyst has an e id" "1" "$(awk -F'\t' '$2 == "catalyst" && $4 == "未登记催化（不代表已检索）" { print ($1 ~ /^e[0-9][0-9]$/) ? 1 : 0; exit }' "$RUN2_DIR/judgments.tsv")"
cr_eq "the auto-written catalyst has thirteen columns" "" "$(awk -F'\t' '$2 == "catalyst" && NF != 13 { print $1 }' "$RUN2_DIR/judgments.tsv")"

# ---- tamper detection on judgments.tsv
orig="$tmp/judgments.orig"
cp -p "$RUN_DIR/judgments.tsv" "$orig"
perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$RUN_DIR/judgments.tsv"
cr_run bash "$ctl" facts "$RUN_ID"
cr_rc "facts after tampering judgments.tsv exits 12" 12
cr_out "facts prints LEDGER TAMPER" 'LEDGER TAMPER'
cr_run bash "$ctl" thesis "$RUN_ID" add --text "往被改过的账本里写" --claims c01
cr_rc "thesis add after tampering exits 12" 12
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "o" --threshold "t" --at "a"
cr_rc "signpost after tampering exits 12" 12
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-02-01 --source "https://docs.example/z" --text "x" --impact low
cr_rc "catalyst after tampering exits 12" 12
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "the gate after tampering exits 12" 12
cp -p "$orig" "$RUN_DIR/judgments.tsv"
cr_run bash "$ctl" facts "$RUN_ID"
cr_rc "restoring judgments.tsv recovers the seal" 0

# ---- usage surface
cr_run bash "$ctl" thesis
cr_rc "thesis without an action is a usage error" 2
cr_run bash "$ctl" thesis "$RUN_ID" no-such-action
cr_rc "an unknown thesis action is a usage error" 2
cr_run bash "$ctl" thesis "$RUN_ID" list extra
cr_rc "thesis list with a stray argument is a usage error" 2
cr_run bash "$ctl" thesis "$RUN_ID" --done extra
cr_rc "thesis --done with a stray argument is a usage error" 2
cr_run bash "$ctl" signpost "$RUN_ID"
cr_rc "signpost without add is a usage error" 2
cr_run bash "$ctl" catalyst "$RUN_ID" no-such-action
cr_rc "an unknown catalyst action is a usage error" 2
cr_run bash "$ctl" verify "$RUN_ID" extra
cr_rc "verify with a stray argument is a usage error" 2
cr_run bash "$ctl" help
cr_rc "help exits 0" 0
cr_out "help lists verify" 'crypto_research_ctl\.sh verify '
cr_out "help lists thesis" 'crypto_research_ctl\.sh thesis '
cr_out "help lists signpost" 'crypto_research_ctl\.sh signpost '
cr_out "help lists catalyst" 'crypto_research_ctl\.sh catalyst '

# ---- thesis text numbers, signpost format, and precise self+unchecked citation gate (r034/r035 lessons)
# Run 1: registration-time refusals and positives
cr_run bash "$ctl" init "论点数字与路标闸" --asset HYPE
cr_rc "numgate init exits 0" 0
RID1="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RD1="$home/$RID1"
perl -I"$CR_ROOT/scripts/ledger" -MLedger=facts_upsert,claims_append,state_set,reseal -e '
    my ($r) = @ARGV;
    facts_upsert($r, ["circ_supply", 1580635, "枚", "CoinGecko", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
    claims_append($r, ["inflation", "供应存在持续增发", "https://example.test/supply", "-", "未核验"]);
    claims_append($r, ["value_capture", "协议年费用约 50 万美元", "https://example.test/fees", "-", "未核验"]);
    open my $h, "+<", "$r/claims.tsv" or die $!; local $/; my $txt = <$h>; seek $h, 0, 0;
    my @l = split /\n/, $txt;
    my @c1 = split /\t/, $l[0]; $c1[5] = "已确认"; $c1[7] = "ok"; $c1[8] = "attested"; $l[0] = join("\t", @c1);
    my @c2 = split /\t/, $l[1]; $c2[5] = "已确认"; $c2[7] = "ok"; $c2[8] = "attested"; $l[1] = join("\t", @c2);
    print {$h} join("\n", @l) . "\n"; close $h;
    state_set($r, $_, "done") for qw(scope market fundamentals);
    reseal($r);
' "$RD1"
s1="$(cat "$RD1/seal")"
cr_run bash "$ctl" thesis "$RID1" add --text "VVV 代币通胀率经核验：年化约 6.22%，确认有大额解锁预期" --claims c01
cr_rc "thesis add refuses an orphan percentage not in cited claim or facts (6.22%)" 1
cr_out "orphan-number refusal names 6.22 and how to fix" '6\.22'
cr_eq "refused orphan-number thesis wrote nothing" "$s1" "$(cat "$RD1/seal")"
cr_run bash "$ctl" thesis "$RID1" add --text "[推断] 年化通胀率或达 6.22%" --claims c01
cr_rc "thesis marked [推断] may carry derived numbers" 0
cr_run bash "$ctl" thesis "$RID1" add --text "流通约 158 万枚" --facts circ_supply
cr_rc "cited fact value matches written number under 万 scale (158万≈158.0635万)" 0
cr_run bash "$ctl" thesis "$RID1" add --text "年费用 50 万美元口径已核" --claims c02
cr_rc "number present in cited claim text is accepted" 0

cr_run bash "$ctl" thesis "$RID1" add --text "供应稀释论" --claims c01
cr_rc "fourth thesis registers for signpost tests" 0
t_last="$(perl -I"$CR_ROOT/scripts/ledger" -MLedger=judgments_rows -e 'my @t = grep { $_->[1] eq "thesis" } judgments_rows($ARGV[0]); print $t[-1][0]' "$RD1")"
cr_run bash "$ctl" signpost "$RID1" add --thesis "$t_last" --observe "日费用" --threshold "低于预算阈值" --at "2027-03-31"
cr_rc "signpost refuses a threshold with no number" 1
cr_run bash "$ctl" signpost "$RID1" add --thesis "$t_last" --observe "日费用" --threshold "低于 100 万美元" --at "下个季度"
cr_rc "signpost refuses unanchored 下个季度 timing" 1
cr_run bash "$ctl" signpost "$RID1" add --thesis "$t_last" --observe "日费用" --threshold "低于 100 万美元" --at "2027-03-31"
cr_rc "signpost with numeric threshold and concrete date passes" 0

# Run 2: self+unchecked confirmed claim cannot be a thesis's effective support; attested+unchecked can
cr_run bash "$ctl" init "self 与 attested 未核对引句边界" --asset HYPE
cr_rc "selfgate init exits 0" 0
RID2="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RD2="$home/$RID2"
perl -I"$CR_ROOT/scripts/ledger" -MLedger=claims_append,state_set,reseal -e '
    my ($r) = @ARGV;
    claims_append($r,
        ["inflation", "供应存在持续增发", "https://a.example/1", "-", "未核验"],
        ["value_capture", "协议年费用约 50 万美元", "https://b.example/2", "-", "未核验"]);
    open my $h, "+<", "$r/claims.tsv" or die $!; local $/; my $txt = <$h>; seek $h, 0, 0;
    my @l = split /\n/, $txt;
    my @c1 = split /\t/, $l[0]; @c1[5,6,7,8,9] = ("已确认", "research:x/c01", "unchecked", "self", "引句未核对"); $l[0] = join("\t", @c1);
    my @c2 = split /\t/, $l[1]; @c2[5,6,7,8,9] = ("已确认", "research:x/c02", "unchecked", "attested", "引句未核对"); $l[1] = join("\t", @c2);
    print {$h} join("\n", @l) . "\n"; close $h;
    state_set($r, $_, "done") for qw(scope market fundamentals);
    state_set($r, "thesis_verify", "ok");
    reseal($r);
' "$RD2"
cr_run bash "$ctl" thesis "$RID2" add --text "仅靠自查且引句未核对支撑的论点" --claims c01
cr_rc "self-only thesis registers (gate judges support)" 0
cr_run bash "$ctl" signpost "$RID2" add --thesis t01 --observe "供应" --threshold "高于 10%" --at "2027-03-31"
cr_rc "signpost for self-only thesis registers" 0
cr_run bash "$ctl" thesis "$RID2" --done
cr_rc "thesis --done rejects a thesis supported only by self+unchecked confirmed claims" 3
cr_out "thesis gate names t01 and the self/quote-unchecked cause" 't01.*(self|引句未核对)'
cr_run bash "$ctl" thesis "$RID2" add --text "协议年费用 50 万美元" --claims c02
cr_rc "attested thesis registers" 0
cr_run bash "$ctl" signpost "$RID2" add --thesis t02 --observe "费用" --threshold "低于 40 万美元" --at "2027-03-31"
cr_rc "attested thesis signpost registers" 0
cr_run bash "$ctl" thesis "$RID2" --done
cr_rc "self-only t01 still blocks the gate while t02 also exists" 3
cr_run bash "$ctl" thesis "$RID2" drop --thesis t01 --reason "换成独立核验支撑"
cr_rc "dropping the self-only thesis exits 0" 0
cr_run bash "$ctl" thesis "$RID2" --done
cr_rc "attested+unchecked c02 remains valid support so gate now passes" 0
