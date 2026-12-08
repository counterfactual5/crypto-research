# 20_init_ledger.sh — what init leaves behind, and the tamper contract on readers and writers through the entry.
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
home="$(cr_tmp)"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="bash $home/no-such-fetch.sh" # never run by this case

cr_run bash "$ctl" init "HYPE 现在能不能买" --asset HYPE
cr_rc "init exits 0" 0
run_id="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
run="$home/$run_id"

cr_eq "run.id holds the run id" "$run_id" "$(cat "$run/run.id")"
cr_eq "question.txt holds the question verbatim" "HYPE 现在能不能买" "$(cat "$run/question.txt")"
cr_eq "state.tsv opens with scope todo" "todo" "$(awk -F'\t' '$1 == "scope" { print $2 }' "$run/state.tsv")"
cr_eq "state.tsv opens with market todo" "todo" "$(awk -F'\t' '$1 == "market" { print $2 }' "$run/state.tsv")"
cr_eq "scope.tsv opens with the ticker row" "HYPE" "$(awk -F'\t' '$1 == "ticker" { print $2 }' "$run/scope.tsv")"
cr_has "scope.tsv's ticker row carries a basis" "$run/scope.tsv" '^ticker\tHYPE\t.+'
cr_has "the seal is v2:<sha256>" "$run/seal" '^v2:[0-9a-f]{64}$'

cr_run bash "$ctl" facts "$run_id"
cr_rc "facts on a fresh run exits 0" 0
cr_run bash "$ctl" next "$run_id"
cr_rc "next on a fresh run exits 0" 0
cr_out "next offers the scope stage first" '^NEXT: bash scripts/crypto_research_ctl.sh scope'

# one changed byte in each sealed file: readers and writers exit 12 and print LEDGER TAMPER, nothing runs
tamper() { # <file>: flip the first byte
    perl -0pi -e 'substr($_, 0, 1) = (substr($_, 0, 1) eq "a" ? "b" : "a")' "$run/$1"
}
for f in state.tsv scope.tsv run.id question.txt; do
    cp -p "$run/$f" "$home/orig-$f"
    tamper "$f"
    cr_run bash "$ctl" facts "$run_id"
    cr_rc "facts after tampering $f exits 12" 12
    cr_out "facts after tampering $f prints LEDGER TAMPER" 'LEDGER TAMPER'
    cr_run bash "$ctl" next "$run_id"
    cr_rc "next after tampering $f exits 12" 12
    cr_run bash "$ctl" market "$run_id"
    cr_rc "market after tampering $f exits 12" 12
    cr_out "market after tampering $f prints LEDGER TAMPER" 'LEDGER TAMPER'
    cp -p "$home/orig-$f" "$run/$f"
done
cr_run bash "$ctl" facts "$run_id"
cr_rc "facts after restoring everything exits 0 again" 0
cr_run bash "$ctl" next "$run_id"
cr_out "next works again after the restore" '^NEXT: bash scripts/crypto_research_ctl.sh scope'
