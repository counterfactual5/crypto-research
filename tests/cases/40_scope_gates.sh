# 40_scope_gates.sh — the scope stage's gates the probe does not pin: a search without any candidate
# (the stub answers 404) is 检索范围内未发现 and exit 3; --id outside the candidates is refused; and after
# a refused scope, next still offers the scope command and nothing was written.
probe="$CR_ROOT/tests/acceptance/r1_pipeline.sh"
# shellcheck source=../../acceptance/r1_pipeline.sh
CR_R1_LIB=1 . "$probe"
build_kit
for v in ok ambiguous; do perl "$WORK/gen.pl" "$WORK/fx/$v" "$v"; done

# ---- no candidate at all: a fetch stub that answers 200 with an empty candidate list
fake="$(cr_tmp)/empty-search-fetch.sh"
printf '%s\n' '#!/usr/bin/env bash' '# a fetch stub that answers every URL with an empty candidate list' \
    "printf '%s\n' 200" "printf '%s' '{\"coins\":[]}' > \"\$2\"" 'exit 0' > "$fake"
home="$(cr_tmp)/home-empty"
use_home "$home" ok
export CRYPTO_RESEARCH_FETCH="bash $fake"
cr_run bash "$CTL" init "一个没有候选的资产" --asset NOPE
cr_rc "init exits 0 (no candidate at all)" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "scope with an empty candidate list exits 3" 3
cr_out "scope names the empty result 检索范围内未发现" '检索范围内未发现'
cr_eq "no coingecko_id was written" "" "$(awk -F'\t' '$1 == "coingecko_id" { print $2 }' "$home/$RUN_ID/scope.tsv")"
cr_run bash "$CTL" next "$RUN_ID"
cr_out "next still offers the scope stage" '^NEXT: bash scripts/crypto_research_ctl.sh scope'
unset CRYPTO_RESEARCH_FETCH

# ---- --id pointing outside the candidates is refused (back to the probe's stub fetch)
home="$(cr_tmp)/home-id"
use_home "$home" ok
export CRYPTO_RESEARCH_FETCH="bash $WORK/stub.sh" # use_home does not reset the fetch command
cr_run bash "$CTL" init "点名一个不在候选里的 id" --asset HYPE
cr_rc "init exits 0 (--id outside the candidates)" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID" --id hypetoken
cr_rc "--id outside the symbol-matching candidates exits 3" 3
cr_out "--id refusal names the rejected id" 'hypetoken'
cr_eq "still no coingecko_id written" "" "$(awk -F'\t' '$1 == "coingecko_id" { print $2 }' "$home/$RUN_ID/scope.tsv")"

# ---- the named candidate wins when the ticker has several
home="$(cr_tmp)/home-id2"
use_home "$home" ambiguous
cr_run bash "$CTL" init "两个候选共用一个 ticker" --asset HYPE
cr_rc "init exits 0 (two candidates share a ticker)" 0
RUN_ID="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_run bash "$CTL" scope "$RUN_ID"
cr_rc "several candidates refuse without --id" 3
cr_run bash "$CTL" scope "$RUN_ID" --id hypetoken
cr_rc "--id on a real candidate exits 0" 0
cr_eq "the named candidate is recorded" "hypetoken" "$(awk -F'\t' '$1 == "coingecko_id" { print $2 }' "$home/$RUN_ID/scope.tsv")"
cr_has "every scope row carries a basis" "$home/$RUN_ID/scope.tsv" '\t.+\t.+'
cr_eq "after a confirmed scope, scope.tsv holds exactly the five scope keys" "as_of,coingecko_id,currency,name,ticker" \
    "$(awk -F'\t' '{ print $1 }' "$home/$RUN_ID/scope.tsv" | sort | paste -sd, -)"
