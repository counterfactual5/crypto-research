# 10_usage.sh — argument parsing and the exit-code contract of the entry (0 ok | 1 refused | 2 usage).
ctl="$(cr_root)/scripts/crypto_research_ctl.sh"
home="$(cr_tmp)"
export CRYPTO_RESEARCH_HOME="$home"
export CRYPTO_RESEARCH_FETCH="bash $home/no-such-fetch.sh" # a fetch command is never run by these cases

cr_run bash "$ctl" version
cr_rc "version exits 0" 0
cr_out "version prints the skill name and version" '^crypto-research [0-9]+\.[0-9]+\.[0-9]+$'

cr_run bash "$ctl" help
cr_rc "help exits 0" 0
for subcmd in init next scope market facts version; do
    cr_out "help lists every subcommand ($subcmd)" "crypto_research_ctl.sh $subcmd"
done

cr_run bash "$ctl"
cr_rc "no subcommand is a usage error" 2
cr_run bash "$ctl" no-such-subcommand
cr_rc "an unknown subcommand is a usage error" 2

cr_run bash "$ctl" init
cr_rc "init without a question is a usage error" 2
cr_run bash "$ctl" init "问题"
cr_rc "init without --asset is a usage error" 2
cr_run bash "$ctl" init "问题" --asset
cr_rc "init with a dangling --asset is a usage error" 2
cr_run bash "$ctl" init "" --asset HYPE
cr_rc "init with an empty question is a usage error" 2
cr_run bash "$ctl" init "问题" --asset "H YPE"
cr_rc "init with a non-alphanumeric ticker is a usage error" 2
cr_run bash "$ctl" init "问题" "HYPE" extra
cr_rc "init with a second positional argument is a usage error" 2

cr_run bash "$ctl" next
cr_rc "next without a run id is a usage error" 2
cr_run bash "$ctl" next no-such-format
cr_rc "next with a malformed run id is a usage error" 2
cr_run bash "$ctl" next r999-20260101
cr_rc "next with a missing run is refused" 1
cr_run bash "$ctl" scope
cr_rc "scope without a run id is a usage error" 2
cr_run bash "$ctl" market
cr_rc "market without a run id is a usage error" 2
cr_run bash "$ctl" facts
cr_rc "facts without a run id is a usage error" 2
cr_run bash "$ctl" facts r999-20260101
cr_rc "facts with a missing run is refused" 1
cr_run bash "$ctl" scope r999-20260101 --id abc extra
cr_rc "scope with a stray extra argument is a usage error" 2

# init leaves exactly one run directory, seeded by init alone (no fetch command runs here)
cr_run bash "$ctl" init "第一个问题" --asset HYPE
cr_rc "init exits 0" 0
run_id="$(printf '%s\n' "$CR_OUT" | grep -v '^[[:space:]]*$' | tail -n 1)"
cr_eq "the last line of init is the run id" "$run_id" "$(printf '%s\n' "$CR_OUT" | grep -E '^r[0-9]{3}-[0-9]{8}$' | tail -n 1)"
found="$(ls -d "$home"/r[0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9] 2>/dev/null | wc -l | tr -d ' ')"
cr_eq "init created exactly one run directory" 1 "$found"
cr_run bash "$ctl" init "第二个问题" --asset HYPE
run_id2="$(printf '%s\n' "$CR_OUT" | tail -n 1)"
cr_eq "a second init gets a different run id" "different" "$([[ "$run_id" != "$run_id2" ]] && echo different || echo same)"

# valuation register verbs are top-level commands; nesting them under valuation exits 2 and names the top-level form
j_before="$(cat "$home/$run_id2/judgments.tsv" 2>/dev/null || true)"
p_before="$(cat "$home/$run_id2/peers.tsv" 2>/dev/null || true)"
for verb in peer assumption scenario ruling; do
    cr_run bash "$ctl" valuation "$run_id2" "$verb" add
    cr_rc "valuation <run> $verb ... is a usage error (exit 2)" 2
    cr_out "valuation <run> $verb ... names the top-level $verb command form" "用法提示：crypto_research_ctl\.sh $verb <运行编号> .*${verb} 是顶层命令"
done
cr_eq "nested valuation register attempts wrote no judgments" "$j_before" "$(cat "$home/$run_id2/judgments.tsv" 2>/dev/null || true)"
cr_eq "nested valuation register attempts wrote no peers" "$p_before" "$(cat "$home/$run_id2/peers.tsv" 2>/dev/null || true)"
cr_run bash "$ctl" valuation "$run_id2" assumption add --key supply_12m --value 51100000 --basis "解锁表推算" --evidence circ_supply
cr_rc "long nested valuation assumption add (triggers arity precheck) exits 2" 2
cr_out "long nested valuation assumption add also prints the top-level hint" '用法提示：crypto_research_ctl\.sh assumption <运行编号> add .*assumption 是顶层命令'
cr_run bash "$ctl" valuation "$run_id2" --window 15d
cr_rc "an invalid --window value still exits 2" 2
cr_no_out "an invalid --window value does not print a top-level verb hint" '是顶层命令'
