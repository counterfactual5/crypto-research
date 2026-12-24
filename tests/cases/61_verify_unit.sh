# 61_verify_unit.sh — the verify command against a local stand-in for research_ctl.sh (STUB_VMODE picks
# what export-refs does): the byte-for-byte import with quote check and independence kept as exported, the
# 标注 flags, the ten-column widening, the unmatched listing, the repeat that must not init again, claims
# added after the verdict joining the ten-column shape, the 源不可用 forms (absent entry, refusing export,
# crashing export) with the 未独立核验 flag they leave on every open claim and the install hint the absent
# entry prints, the flag's removal once research answers afterwards, the 无已确认主张 exit 3, the
# no-unverified-claims short circuit, and the gate under an ok verdict. Also: a non-empty export confirming
# zero ledger claims is 核验未完成 (not ok) and names the still-unverified ledger ids; repeat verifies compute
# independence and dispute summaries over all confirmed rows; reference docs state the verbatim-text rule. Expected values are hand-copied
# from the fixture rows below. Offline: a temp research home, no fetches, no real research skill.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
tmp="$(cr_tmp)"
home="$tmp/home"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="$tmp/no-such-fetch.sh" # verify never fetches

RID='r9346897fdc46391b'
# export rows: run id, claim id, source id, URL, quality, quote check, independence, claim, quote,
# vote dispute (10th col; `-` = clean). Legacy nine-column rows still import.
cat > "$tmp/export-refs.tsv" <<'FIXTURE'
r9346897fdc46391b	c01	s01	https://docs.example/hip	primary	ok	attested	HIP 是供应量有上限的标准	HIP is a capped supply standard.	-
r9346897fdc46391b	c02	s02	https://docs.example/okx	secondary	unchecked	attested	OKX 称 97% 的手续费用于回购	OKX: 97% of fees go to buybacks.	争议:1refuted/2upheld
r9346897fdc46391b	c03	s02	https://docs.example/okx	secondary	ok	self	没有任何主张匹配这一行	No registered claim matches this row.	-
FIXTURE
cat > "$tmp/stub.sh" <<'STUB'
#!/usr/bin/env bash
# the stand-in for research_ctl.sh: STUB_VMODE picks what export-refs does
# (ok = replay the fixture | empty | gate | crash); every call is logged tab separated
set -u
sub="${1:-}"; dir="${2:-}"
[[ -n "$sub" && -d "$dir" ]] || { echo "error: directory not found" >&2; exit 2; }
base="$dir/docs/.local/research"
# the question goes on one log line: a line break inside it becomes the two characters \n
q="${3:-}"; q="${q//$'\n'/\\n}"
printf '%s\t%s\t%s\t%s\n' "$sub" "$dir" "$q" "${4:-}" >> "$STUB_LOG"
case "$sub" in
    init) mkdir -p "$base"; printf '%s\n' 'r9346897fdc46391b' > "$base/run.id"; exit 0 ;;
    run) [[ -f "$base/run.id" ]] && { cat "$base/run.id"; exit 0; }; exit 1 ;;
    export-refs) [[ -f "$base/run.id" ]] || exit 2
        case "${STUB_VMODE:-ok}" in
            ok) cat "$STUB_FIXTURE"; exit 0 ;;
            empty) exit 0 ;;
            gate) echo "VERIFY GATE: 1 claim(s) on the verify list lack a verdict" >&2; exit 3 ;;
            crash) echo "stub: export exploded" >&2; exit 2 ;;
            # SIGKILL and not SIGTERM: a non-interactive shell inherits an ignored SIGTERM as ignored, so a
            # stub that dies of SIGTERM under such a harness survives and the export looks like a
            # successful empty run. SIGKILL cannot be ignored, so the death is the same in every harness.
            signal) kill -KILL $$ ;;
        esac ;;
    *) exit 2 ;;
esac
STUB
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh" STUB_LOG="$tmp/stub.log" STUB_FIXTURE="$tmp/export-refs.tsv"

new_run() { # <question>: a run with scope/market/fundamentals done; prints the run id
    local out id
    out="$(bash "$ctl" init "$1" --asset HYPE)" || { echo "init failed" >&2; exit 1; }
    id="$(printf '%s\n' "$out" | tail -n 1)"
    perl -I"$CR_ROOT/scripts/ledger" -e '
        use Ledger qw(facts_upsert state_set reseal);
        my ($run) = @ARGV;
        facts_upsert($run, ["fees_30d", 123000000, "USD", "DefiLlama", "-", "2026-12-07T00:00:00Z", "2026-12-07T00:00:00Z", ""]);
        state_set($run, $_, "done") for qw(scope market fundamentals);
        reseal($run);
    ' "$home/$id"
    printf '%s\n' "$id"
}
claim_col() { awk -F'\t' -v k="$1" -v c="$2" '$1 == k { print $c; exit }' "$home/$RUN_ID/claims.tsv"; }

# ---- the happy path: two matches, one claim that matches nothing, one export row that matches nothing
RUN_ID="$(new_run "核验单测 A")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "OKX 称 97% 的手续费用于回购" --source "https://docs.example/okx"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "2027 年 3 月解锁 400 万枚" --source "https://docs.example/unlock" --date 2027-03
: > "$STUB_LOG"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify exits 0" 0
cr_eq "c01 confirmed with the research reference" "已确认|research:$RID/c01" "$(claim_col c01 6)|$(claim_col c01 7)"
cr_eq "c01 keeps the exported quote check and independence" "ok|attested" "$(claim_col c01 8)|$(claim_col c01 9)"
cr_eq "c01 attested on both counts has no flag" "-" "$(claim_col c01 10)"
cr_eq "c02 keeps unchecked as its quote check" "unchecked" "$(claim_col c02 8)"
cr_eq "c02 is flagged 引句未核对 and contested votes" "引句未核对；核验有争议票（争议:1refuted/2upheld）" "$(claim_col c02 10)"
cr_has "state books thesis_verify_disputes for c02" "$home/$RUN_ID/state.tsv" 'thesis_verify_disputes\tc02'
cr_eq "c03 unmatched stays 未核验 with dashes" "未核验|-|-|-|-" "$(claim_col c03 6)|$(claim_col c03 7)|$(claim_col c03 8)|$(claim_col c03 9)|$(claim_col c03 10)"
cr_eq "every claims row is ten columns now" "" "$(awk -F'\t' 'NF != 10 { print $1 }' "$home/$RUN_ID/claims.tsv")"
cr_eq "state records thesis_verify ok" "ok" "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "verify lists an imported claim with its reference" "已确认 c01：research:$RID/c01"
cr_out "verify lists the unmatched export row" "未匹配 research:$RID/c03"
cr_eq "research was inited once" "1" "$(awk -F'\t' '$1 == "init"' "$STUB_LOG" | wc -l | tr -d ' ')"
cr_eq "the research run lives under the run directory" "$home/$RUN_ID/research" "$(awk -F'\t' '$1 == "init" { print $2; exit }' "$STUB_LOG")"
cr_eq "the research run is the light profile" "light" "$(awk -F'\t' '$1 == "init" { print $4; exit }' "$STUB_LOG")"
cr_has "the init question lists the first claim" "$STUB_LOG" 'HIP 是供应量有上限的标准'

# ---- the repeat: export again, no second init, the verdict re-recorded, the rows unchanged
before="$(cat "$home/$RUN_ID/claims.tsv")"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "a repeated verify exits 0" 0
cr_eq "the repeat does not init again" "1" "$(awk -F'\t' '$1 == "init"' "$STUB_LOG" | wc -l | tr -d ' ')"
cr_eq "the repeat exported again" "2" "$(awk -F'\t' '$1 == "export-refs"' "$STUB_LOG" | wc -l | tr -d ' ')"
cr_eq "the repeat left the rows as the oracle expects" "$before" "$(cat "$home/$RUN_ID/claims.tsv")"
cr_out "the repeat still lists the export row no claim carries" "未匹配 research:$RID/c03"
cr_no_out "the repeat does not report the claims it confirmed before as unmatched" "未匹配 research:$RID/c01"

cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "排放逐月递减" --source "https://docs.example/e"
cr_eq "a claim added after verify joins the ten-column shape" "10" "$(awk -F'\t' '$3 == "排放逐月递减" { print NF; exit }' "$home/$RUN_ID/claims.tsv")"

cr_run bash "$ctl" next "$RUN_ID"
cr_out "after an ok verdict next offers the thesis gate" '^NEXT: bash scripts/crypto_research_ctl.sh thesis .* --done$'

# ---- the gate under an ok verdict: every thesis needs one confirmed claim among its citations
cr_run bash "$ctl" thesis "$RUN_ID" add --text "供应有上限叠加回购" --claims c01
cr_run bash "$ctl" thesis "$RUN_ID" add --text "解锁会压价" --claims c03
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t02 --observe "解锁量" --threshold "高于 800 万" --at "2027 年 3 月公告"
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-03-15 --source "https://docs.example/unlock" --text "解锁落地" --impact high
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "the gate refuses a thesis citing only an unconfirmed claim" 3
cr_out "the gate names that thesis as unconfirmed-only" 't02.*已确认|已确认.*t02'
cr_no_out "the confirmed thesis is not named" 't01'
cr_run bash "$ctl" thesis "$RUN_ID" drop --thesis t02 --reason "c03 没有核验通过"
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "after the drop the gate passes on the ok verdict" 0
cr_out "the gate prints 论点完成" '论点完成'
cr_no_out "an ok verdict is not reported as 源不可用" '源不可用'

# ---- once the thesis stage is done, verify no longer rewrites the verdict (pipeline.md §3)
seal_before="$(cat "$home/$RUN_ID/seal")"
claims_before="$(cat "$home/$RUN_ID/claims.tsv")"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify after the thesis stage is done exits 3" 3
cr_out "the refusal carries the GATE line" '^GATE: 论点阶段已完成，核验结果不再改写；要补做核验，另起一个新运行$'
cr_eq "verify after done leaves the claims untouched" "$claims_before" "$(cat "$home/$RUN_ID/claims.tsv")"
cr_eq "verify after done leaves the seal untouched" "$seal_before" "$(cat "$home/$RUN_ID/seal")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "2027 年 5 月解锁 200 万枚" --source "https://docs.example/u" --date 2027-05
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify stays 3 with a claim waiting for a verdict" 3
cr_eq "the new claim stays 未核验" "未核验" "$(awk -F'\t' '$3 == "2027 年 5 月解锁 200 万枚" { print $6; exit }' "$home/$RUN_ID/claims.tsv")"

# ---- self independence on a matched claim: verdict is ok（非独立）, thesis gate still accepts it
RUN_ID="$(new_run "核验单测 self")"
cat > "$tmp/export-self.tsv" <<'FIXTURE'
r9346897fdc46391b	c01	s01	https://docs.example/hip	primary	ok	self	HIP 是供应量有上限的标准	HIP is a capped supply standard.
FIXTURE
export STUB_FIXTURE="$tmp/export-self.tsv" STUB_VMODE=ok
: > "$STUB_LOG"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify with self independence exits 0" 0
cr_eq "self independence records ok（非独立）" "ok（非独立）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "the self claim is flagged 非独立核验（self）" "非独立核验（self）" "$(claim_col c01 10)"
cr_run bash "$ctl" thesis "$RUN_ID" add --text "供应有上限" --claims c01
cr_run bash "$ctl" signpost "$RUN_ID" add --thesis t01 --observe "费用" --threshold "低于 1 亿" --at "月初"
cr_run bash "$ctl" catalyst "$RUN_ID" add --date 2027-03-15 --source "https://docs.example/x" --text "解锁落地" --impact high
cr_run bash "$ctl" thesis "$RUN_ID" --done
cr_rc "thesis gate accepts ok（非独立） when a confirmed claim is cited" 0
cr_out "thesis gate prints 论点完成 under ok（非独立）" '论点完成'
export STUB_FIXTURE="$tmp/export-refs.tsv" STUB_VMODE=ok

# ---- the absent entry
RUN_ID="$(new_run "核验单测 B")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "2027 年 3 月解锁 400 万枚" --source "https://docs.example/unlock" --date 2027-03
export CRYPTO_RESEARCH_RESEARCH="$tmp/absent/research_ctl.sh"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify with an absent entry exits 0" 0
cr_out "verify says 源不可用 with the missing command" '源不可用（未装 research：.*/absent/research_ctl.sh）'
cr_out "verify says the claims are not independently verified" '未独立核验'
cr_out "verify points at installing the research skill" '装上 research skill'
cr_eq "the verdict records the absent entry" "1" "$(awk -F'\t' '$1 == "thesis_verify" && $2 ~ /^源不可用（未装 research：.+）$/' "$home/$RUN_ID/state.tsv" | wc -l | tr -d ' ')"
cr_eq "claims stay 未核验 but ten columns wide" "2" "$(awk -F'\t' 'NF == 10 && $6 == "未核验"' "$home/$RUN_ID/claims.tsv" | wc -l | tr -d ' ')"
cr_eq "every open claim carries the 未独立核验 flag" "未独立核验|未独立核验" "$(claim_col c01 10)|$(claim_col c02 10)"
cr_eq "the flag leaves the reference, quote check and independence at dashes" "-|-|-" "$(claim_col c01 7)|$(claim_col c01 8)|$(claim_col c01 9)"
cr_run bash "$ctl" next "$RUN_ID"
cr_out "after 源不可用 next offers the thesis gate" '^NEXT: bash scripts/crypto_research_ctl.sh thesis .* --done$'

# ---- research installed afterwards: the verdict becomes ok, the claim research confirms carries no flag,
# and the one it never confirmed is back to dashes — a flag outliving the degrade would misread as an ok run
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh" STUB_VMODE=ok
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify after installing research exits 0" 0
cr_eq "the verdict is ok now" "ok" "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "the confirmed claim carries no flag" "-" "$(claim_col c01 10)"
cr_eq "the claim research never confirmed drops the 未独立核验 flag" "-" "$(claim_col c02 10)"
cr_eq "that claim stays 未核验" "未核验" "$(claim_col c02 6)"

# ---- a bare command name: looked up on PATH the way a shell would, not reported as not installed
# (the copy has to be executable: a bare name is exec'd by the shell, not handed to bash)
mkdir -p "$tmp/bin"; cp "$tmp/stub.sh" "$tmp/bin/research_ctl.sh"; chmod +x "$tmp/bin/research_ctl.sh"
export PATH="$tmp/bin:$PATH" CRYPTO_RESEARCH_RESEARCH="research_ctl.sh" STUB_VMODE=crash
RUN_ID="$(new_run "核验单测 裸命令名")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" verify "$RUN_ID"
cr_eq "a bare command name found on PATH is run, not reported as not installed" \
    "源不可用（导出失败：退出码 2：stub: export exploded）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh" STUB_VMODE=ok

# ---- the export gate (research refuses to export) and a crash
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh"
RUN_ID="$(new_run "核验单测 C")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
export STUB_VMODE=gate
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "a refusing export still exits 0" 0
cr_eq "the verdict keeps the exit code and research's own first line" \
    "源不可用（导出失败：退出码 3：VERIFY GATE: 1 claim(s) on the verify list lack a verdict）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "an export failure flags the open claim 未独立核验 too" "未独立核验" "$(claim_col c01 10)"
cr_no_out "an installed research is not asked to be installed" '装上 research skill'
export STUB_VMODE=crash
cr_run bash "$ctl" verify "$RUN_ID"
cr_eq "a crashing export keeps its exit code and first line too" \
    "源不可用（导出失败：退出码 2：stub: export exploded）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
# an entry killed by a signal is a failure too, and the reason names the signal. The exit code alone
# already fails the export (128 + signal), so what this pins is the reason
export STUB_VMODE=signal
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "an export killed by a signal still exits 0" 0
cr_eq "a signalled export is booked as an export failure naming the signal" \
    "源不可用（导出失败：退出码 137：被信号终止（信号 9），没有输出）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
export STUB_VMODE=ok

# ---- research answers but confirms nothing (empty export = 核验未完成, exit 0)
RUN_ID="$(new_run "核验单测 D")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
export STUB_VMODE=empty
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "an export without rows exits 0 as 核验未完成" 0
cr_eq "the verdict says 核验未完成" "核验未完成（轻档已就绪：请完成 research 检索与两名独立核验者投票后重跑 verify）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "stdout names 核验未完成" '核验未完成'
cr_out "stdout prints NEXT verify" '^NEXT: bash scripts/crypto_research_ctl.sh verify '
cr_eq "claims stay unwidened (six columns)" "6" "$(awk -F'\t' 'END { print NF; exit }' "$home/$RUN_ID/claims.tsv")"
cr_run bash "$ctl" next "$RUN_ID"
cr_out "after 核验未完成 next offers verify again" '^NEXT: bash scripts/crypto_research_ctl.sh verify '
export STUB_VMODE=ok

# ---- nothing to verify at all: verify refuses and never calls research
RUN_ID="$(new_run "核验单测 E")"
: > "$STUB_LOG"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "verify without any unverified claim exits 3" 3
cr_eq "no claim means research is never called" "0" "$(grep -c . "$STUB_LOG")"
cr_eq "nothing was written into state" "" "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"

# ---- ledger-matching invariants: a non-empty export confirming ZERO ledger claims is 核验未完成 (never a
# vacuous ok), names the still-unverified ledger ids and keeps next/wave on verify; a repeat with zero NEW
# matches recomputes verdict and disputes from all confirmed rows instead of an empty %updates. Expected
# strings below are derived by hand from the fixture rows at the top of this file.

# (1) zero matches against non-empty export-refs.tsv (none of its three texts appear in these two claims)
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh" STUB_FIXTURE="$tmp/export-refs.tsv" STUB_VMODE=ok
RUN_ID="$(new_run "核验单测 零匹配")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "账本长段一：初始供应 100M 且年排放 14M" --source "https://docs.example/a"
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "账本长段二：回购规模由公司裁量" --source "https://docs.example/b"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "zero-match verify exits 0" 0
cr_eq "zero-match verdict is 核验未完成 naming 0 条" "1" \
    "$(awk -F'\t' '$1 == "thesis_verify" && $2 ~ /^核验未完成（.*0 条/ { n++ } END { print n + 0 }' "$home/$RUN_ID/state.tsv")"
cr_eq "zero-match keeps disputes at dash" "-" \
    "$(awk -F'\t' '$1 == "thesis_verify_disputes" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "zero-match leaves open claims 未核验 with no degrade flag" "未核验|-|未核验|-" \
    "$(claim_col c01 6)|$(claim_col c01 10)|$(claim_col c02 6)|$(claim_col c02 10)"
cr_out "zero-match names the still-unverified ledger ids" "^未核验账本主张（未匹配原文）：c01、c02\$"
cr_out "zero-match prints NEXT verify for the main run id" "^NEXT: bash scripts/crypto_research_ctl.sh verify $RUN_ID\$"
cr_run bash "$ctl" next "$RUN_ID"
cr_out "zero-match next offers verify, not thesis --done" "^NEXT: bash scripts/crypto_research_ctl.sh verify $RUN_ID\$"
cr_run bash "$ctl" wave "$RUN_ID"
cr_out "zero-match wave stays on W_thesis_verify" '^READY: W_thesis_verify$'

# (2) ok（非独立） on the board, then an unmatched claim is added and verify repeats with zero new matches:
# %updates is empty, but the confirmed self claim still makes the verdict ok（非独立）
RUN_ID="$(new_run "核验单测 重复自核")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
export STUB_FIXTURE="$tmp/export-self.tsv"
cr_run bash "$ctl" verify "$RUN_ID"
cr_eq "setup records ok（非独立） for the self claim" "ok（非独立）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "账本里另一条未匹配的解锁句" --source "https://docs.example/c" --date 2027-03
export STUB_FIXTURE="$tmp/export-refs.tsv"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "repeat with zero new matches exits 0" 0
cr_eq "repeat with zero new matches keeps ok（非独立）" "ok（非独立）" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "repeat lists only c02 among still-unverified ledger ids" "^未核验账本主张（未匹配原文）：c02\$"
cr_no_out "repeat does not put confirmed c01 on the unverified line" "^未核验账本主张（未匹配原文）：.*c01"

# (3) partial first match with disputes: ok stands despite open c03, and after adding c04 a zero-new-match
# repeat keeps ok and keeps c02's thesis_verify_disputes summary rather than wiping it to `-`.
# c02 text `OKX 称 97% 的手续费用于回购` is 18 characters (< 24), so no ellipsis is appended.
RUN_ID="$(new_run "核验单测 重复争议")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "OKX 称 97% 的手续费用于回购" --source "https://docs.example/okx"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "解锁四百万枚的账本独有表述" --source "https://docs.example/u" --date 2027-03
cr_run bash "$ctl" verify "$RUN_ID"
cr_eq "partial match with two confirmed claims records ok" "ok" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "partial match books c02 dispute summary" "c02（OKX 称 97% 的手续费用于回购；争议:1refuted/2upheld）" \
    "$(awk -F'\t' '$1 == "thesis_verify_disputes" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "partial match lists still-unverified c03" "^未核验账本主张（未匹配原文）：c03\$"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "第三条新增未匹配短句" --source "https://docs.example/u2" --date 2027-04
cr_run bash "$ctl" verify "$RUN_ID"
cr_eq "zero-new-match repeat keeps ok (not 核验未完成)" "ok" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_eq "zero-new-match repeat keeps the earlier dispute summary" "c02（OKX 称 97% 的手续费用于回购；争议:1refuted/2upheld）" \
    "$(awk -F'\t' '$1 == "thesis_verify_disputes" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "repeat lists both still-unverified ids c03、c04" "^未核验账本主张（未匹配原文）：c03、c04\$"
cr_run bash "$ctl" next "$RUN_ID"
cr_out "repeat with ok still offers the thesis gate on next" '^NEXT: bash scripts/crypto_research_ctl.sh thesis .* --done$'

# ---- the rule docs pin the cause of zero-match imports: light claims copy the ledger's column 3 verbatim
# (no scout paraphrase/translation as new light claims), claim add writes atomic claims with $ protected
# by single quotes, and zero-match imports stay 核验未完成. Checked on tracked reference files only.
printf '%s\n' "$(cat "$CR_ROOT/references/thesis.md")" > "$tmp/doc-thesis.md"
printf '%s\n' "$(cat "$CR_ROOT/references/waves/W_thesis_verify.md")" > "$tmp/doc-wave.md"
printf '%s\n' "$(cat "$CR_ROOT/references/fundamentals.md")" > "$tmp/doc-fund.md"
cr_has "thesis.md requires verbatim ledger text in light claims" \
    "$tmp/doc-thesis.md" '第 3 列.*逐字|逐字.*第 3 列'
cr_has "thesis.md says zero-match non-empty export stays 核验未完成" \
    "$tmp/doc-thesis.md" '0 条.*核验未完成|核验未完成.*0 条'
cr_has "thesis.md warns $ in claim add --text needs single quotes" \
    "$tmp/doc-thesis.md" '单引号'
cr_has "wave W_thesis_verify requires verbatim ledger claim text" \
    "$tmp/doc-wave.md" '逐字'
cr_has "wave W_thesis_verify mentions the light central-claim budget" \
    "$tmp/doc-wave.md" 'central.*6|6.*central'
cr_has "fundamentals.md claim add asks for atomic claims with single-quoted $" \
    "$tmp/doc-fund.md" '原子'
cr_has "fundamentals.md claim add warns single quotes around text with $" \
    "$tmp/doc-fund.md" '单引号'

# ---- Task #26 (red tests): verify prints an exact light-profile command chain on empty export and read-only
# per-claim mismatch reasons from the light ledger TSVs (claims.tsv [0]id [1]sid [2]imp [3]text, votes.tsv [0]cid
# [1]no [2]verdict, fetch.tsv [0]sid [1]quality, profile.tsv col 0). Never writes into light ledger files.
export CRYPTO_RESEARCH_RESEARCH="bash $tmp/stub.sh" STUB_FIXTURE="$tmp/export-refs.tsv" STUB_VMODE=empty
RUN_ID="$(new_run "核验单测 空导出指引")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "初始供应为 100M 枚" --source "https://docs.example/a"
lb="$home/$RUN_ID/research/docs/.local/research"
mkdir -p "$lb"
printf 'light\n' > "$lb/profile.tsv"
printf 'c01\ts01\tsupporting\t非核心的背景补充句\tquote\tok\tabc\n' > "$lb/claims.tsv"
before_lclaims="$(cat "$lb/claims.tsv")"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "empty export with pre-existing light claims still exits 0" 0
cr_out "empty export names exact light plan.md path" 'docs/\.local/research/plan\.md'
cr_out "empty export gives self-cast fullwidth-colon template 派发不可用：" '派发不可用：'
cr_out "empty export warns light claim add uses positional arguments" '位置参数'
cr_out "empty export command chain includes light verify done" 'verify done'
cr_out "empty export shows source fetch quality token primary|secondary rather than high" 'primary\|secondary'
cr_out "empty export prints 轻档现状 summary of light ledger claims" '^轻档现状：'
cr_eq "verify never wrote into pre-existing light claims.tsv" "$before_lclaims" "$(cat "$lb/claims.tsv")"
export STUB_VMODE=ok

# Non-empty export, zero matches: five ledger claims each failing for a different documented reason.
RUN_ID="$(new_run "核验单测 分类诊断")"
lb="$home/$RUN_ID/research/docs/.local/research"
mkdir -p "$lb"
printf 'r9346897fdc46391b\n' > "$lb/run.id"
printf 'light\n' > "$lb/profile.tsv"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "账外长段：供应 100M 且排放 14M" --source "https://docs.example/a"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "被反驳的排放数字为 99M" --source "https://docs.example/b"
cr_run bash "$ctl" claim "$RUN_ID" add --topic unlocks --text "超出六条预算的第七条中心主张" --date 2027-06-01 --source "https://docs.example/c"
cr_rc "classification fixture unlocks claim registered" 0
cr_run bash "$ctl" claim "$RUN_ID" add --topic value_capture --text "重要性写成 supporting 的句子" --source "https://docs.example/d"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "轻档里多空格的一句 话" --source "https://docs.example/e"

# Hand-computed light ledger rows: s01..s05 and s08 are primary (priority 0), so verify_list's top 6 central
# claims are light c01,c02,c03,c04,c05,c08 (sorted by id among equal-quality central claims); c07 (s07, blog) and
# c10 (s10, blog) miss the 6-claim light budget, and c09 is supporting so it is not central at all.
{
    printf 'c01\ts01\tcentral\t账外无关轻档句 1\tq\tok\t-\n'
    printf 'c02\ts02\tcentral\t账外无关轻档句 2\tq\tok\t-\n'
    printf 'c03\ts03\tcentral\t账外无关轻档句 3\tq\tok\t-\n'
    printf 'c04\ts04\tcentral\t账外无关轻档句 4\tq\tok\t-\n'
    printf 'c05\ts05\tcentral\t账外无关轻档句 5\tq\tok\t-\n'
    printf 'c06\ts06\tcentral\t账外无关轻档句 6\tq\tok\t-\n'
    printf 'c07\ts07\tcentral\t超出六条预算的第七条中心主张\tq\tok\t-\n'
    printf 'c08\ts08\tcentral\t被反驳的排放数字为 99M\tq\tok\t-\n'
    printf 'c09\ts09\tsupporting\t重要性写成 supporting 的句子\tq\tok\t-\n'
    printf 'c10\ts10\tcentral\t轻档里多空格的一句话\tq\tok\t-\n'
} > "$lb/claims.tsv"
{
    for sid in s01 s02 s03 s04 s05 s08; do printf '%s\tprimary\t2026-12-20\n' "$sid"; done
    for sid in s06 s07 s10; do printf '%s\tblog\t2026-12-20\n' "$sid"; done
    printf 's09\tprimary\t2026-12-20\n'
} > "$lb/fetch.tsv"
printf 'c08\t1\trefuted\thigh\twrong number\tx\tdispatch:d1\nc08\t2\trefuted\thigh\twrong again\tx\tdispatch:d2\n' > "$lb/votes.tsv"
# export fixture returns one confirmed row on none of the ledger texts -> non-empty export, 0 matches
cat > "$tmp/export-other.tsv" <<'FIXTURE'
r9346897fdc46391b	c91	s01	https://docs.example/x	primary	ok	attested	轻档改写后的另一条无关表述	q	-
FIXTURE
export STUB_FIXTURE="$tmp/export-other.tsv" STUB_VMODE=ok
before_lc_all="$(cat "$lb/claims.tsv")"
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "classification-diagnosis verify exits 0" 0
cr_out "diag c01 says text not registered verbatim in light" '^原因 c01：.*(未在轻档逐字登记|没有逐字)'
cr_out "diag c02 explains refuted votes in light ledger" '^原因 c02：轻档 c08 .*反驳'
cr_out "diag c03 explains central over budget not on list" '^原因 c03：.*(预算|未进核验名单)'
cr_out "diag c04 explains supporting importance not voted" '^原因 c04：.*supporting'
cr_out "diag c05 explains whitespace-only text difference" '^原因 c05：.*空白'
cr_out "diag explains unmatched export row cause (rewritten text)" '改写'
cr_eq "verify left mock light claims.tsv untouched in diagnosis run" "$before_lc_all" "$(cat "$lb/claims.tsv")"
cr_eq "classification run keeps thesis_verify 核验未完成 status" "1" \
    "$(awk -F'\t' '$1 == "thesis_verify" && $2 ~ /^核验未完成（/ { n++ } END { print n + 0 }' "$home/$RUN_ID/state.tsv")"

# Partial-match run also prints reasons for the remaining unmatched claims while keeping ok.
RUN_ID="$(new_run "核验单测 部分匹配诊断")"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "HIP 是供应量有上限的标准" --source "https://docs.example/hip"
cr_run bash "$ctl" claim "$RUN_ID" add --topic inflation --text "这句主张从未写进轻档账本" --source "https://docs.example/u"
export STUB_FIXTURE="$tmp/export-refs.tsv" STUB_VMODE=ok
cr_run bash "$ctl" verify "$RUN_ID"
cr_rc "partial-match verify with diagnostics exits 0" 0
cr_eq "partial-match still books ok verdict" "ok" \
    "$(awk -F'\t' '$1 == "thesis_verify" { print $2 }' "$home/$RUN_ID/state.tsv")"
cr_out "partial-match prints 原因 line for remaining unmatched c02" '^原因 c02：'
