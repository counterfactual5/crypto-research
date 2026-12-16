# 51_claims_unit.sh — the claim command's contract the probe leaves to the unit suite: ids allocated in
# order, every refusal one by one (nothing written), the note folded into the text cell, list output, and
# tamper detection on claims.tsv. Offline: a temp research home, a fetch command that never runs.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="bash $tmp/no-such-fetch.sh" # claim never fetches

cr_run bash "$ctl" init "主张命令单测" --asset HYPE
cr_rc "init exits 0" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
RUN_DIR="$home/$RUN_ID"
claims() { awk -F'\t' 'END { print NR + 0 }' "$RUN_DIR/claims.tsv" 2>/dev/null; }
rowc() { awk -F'\t' -v r="$1" -v c="$2" 'NR == r { print $c }' "$RUN_DIR/claims.tsv"; }

cr_run bash "$ctl" claim "$RUN_ID" list
cr_rc "claim list on a run without claims exits 0" 0
cr_eq "an empty list prints nothing" "" "$CR_OUT"

cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "年化排放约 2.7%，逐月递减" --source "https://docs.example/tokenomics" --date 2026-12
cr_rc "the first claim exits 0" 0
cr_eq "the first claim prints c01" "c01" "$CR_OUT"
cr_eq "the row holds the topic" "inflation" "$(rowc 1 2)"
cr_eq "the row holds the text" "年化排放约 2.7%，逐月递减" "$(rowc 1 3)"
cr_eq "the row holds the source" "https://docs.example/tokenomics" "$(rowc 1 4)"
cr_eq "the row holds the month" "2026-12" "$(rowc 1 5)"
cr_eq "the row is 未核验" "未核验" "$(rowc 1 6)"

cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "2027 年 1 月解锁 860 万枚" --source "docs/unlocks.md" --date 2027-01
cr_eq "the second claim gets c02" "c02" "$CR_OUT"

cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "回购开关存在" --source "docs/token.md" --note "2026 年未开启，公告见附录"
cr_rc "a claim with a note exits 0" 0
cr_eq "the third claim gets c03" "c03" "$CR_OUT"
cr_eq "the note is folded into the text cell" "回购开关存在（备注：2026 年未开启，公告见附录）" "$(rowc 3 3)"

cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "质押有奖励" --source "docs/staking.md"
cr_rc "a claim without --date (not unlocks) exits 0" 0
cr_eq "no date is stored as -" "-" "$(rowc 4 5)"
cr_eq "four claims written" "4" "$(claims)"

cr_run bash "$ctl" claim "$RUN_ID" list
cr_rc "claim list exits 0" 0
cr_out "claim list shows every claim" 'c01'
cr_out "claim list shows the unlocks month" '2027-01'

# ---- the refusals, one by one; nothing is written
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "已知主题照常通过" --source "docs/known.md"
cr_rc "a known topic passes" 0
cr_eq "the control add gets c05" "c05" "$CR_OUT"
n_before="$(claims)"
cr_run bash "$ctl" claim "$RUN_ID" add --topic rumour --text "主题不对" --source "docs/x.md"
cr_rc "an unknown topic is a usage error" 2
cr_run bash "$ctl" claim "$RUN_ID" add --text "没有 topic" --source "docs/x.md"
cr_rc "a missing --topic is a usage error" 2
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --source "docs/x.md"
cr_rc "a missing --text is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "" --source "docs/x.md"
cr_rc "an empty text is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "$(printf 'a\tb')" --source "docs/x.md"
cr_rc "a tab in the text is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "$(printf 'a\nb')" --source "docs/x.md"
cr_rc "a newline in the text is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "没有来源" 
cr_rc "a missing --source is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "空来源" --source ""
cr_rc "an empty source is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "备注带制表符" --source "docs/x.md" --note "$(printf 'a\tb')"
cr_rc "a tab in the note is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "没有月份的解锁" --source "docs/x.md"
cr_rc "an unlock without a month is refused" 1
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "日期形状不对" --source "docs/x.md" --date 2026
cr_rc "a malformed --date is a usage error" 2
cr_eq "the refusals wrote nothing" "$n_before" "$(claims)"

cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "检索范围内未发现" --source "https://docs.example/unlocks-search"
cr_rc "unlocks 检索范围内未发现 without --date registers" 0
cr_eq "not-found unlocks stores date as -" "-" "$(rowc "$(claims)" 5)"

cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "合规的主张" --source "docs/ok.md"
cr_eq "a claim after the refusals continues the id sequence" "c07" "$CR_OUT"

# ---- tamper detection on claims.tsv
orig="$tmp/claims.orig"
cp -p "$RUN_DIR/claims.tsv" "$orig"
perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$RUN_DIR/claims.tsv"
cr_run bash "$ctl" facts "$RUN_ID"
cr_rc "facts after tampering claims.tsv exits 12" 12
cr_out "facts prints LEDGER TAMPER" 'LEDGER TAMPER'
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "往被改过的账本里写" --source "docs/z.md"
cr_rc "claim add after tampering exits 12" 12
cr_run bash "$ctl" claim "$RUN_ID" list
cr_rc "claim list after tampering exits 12 too" 12
cp -p "$orig" "$RUN_DIR/claims.tsv"
cr_run bash "$ctl" facts "$RUN_ID"
cr_rc "restoring claims.tsv recovers the seal" 0

# ---- usage surface
cr_run bash "$ctl" claim
cr_rc "claim without an action is a usage error" 2
cr_run bash "$ctl" claim "$RUN_ID" no-such-action
cr_rc "an unknown claim action is a usage error" 2
cr_run bash "$ctl" claim "$RUN_ID" list extra
cr_rc "claim list with a stray argument is a usage error" 2
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "悬空的标志" --source
cr_rc "a dangling --source is a usage error" 2
