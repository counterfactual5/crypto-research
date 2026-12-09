#!/usr/bin/env bash
# tests/acceptance/r8_smoke.sh — the acceptance probe of roadmap stage R8 (联网端到端冒烟).
#   bash tests/acceptance/r8_smoke.sh              run from any directory
#   bash tests/acceptance/r8_smoke.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 to R6 probes read-only (CR_R6_LIB=1) for their fetch stub, the fundamentals fixtures and the
# three peers. scripts/smoke.sh is run the way the user runs it, with the stub as the fetch command: the path the
# real network takes, offline. A proxy variable that answers nothing is handed to it as well, so that even a smoke
# which dropped the fetch command could not leave the machine.
# Scenarios:
#   S1 seven stages     with the stub's three peers the smoke ends with DONE: 报告完成, says that it is canned
#                       content and that it took the unverified degrade, reports the facts count, the chapters and
#                       the last line; its temporary home is gone; a research home set beforehand is not touched;
#                       peers the sources do not know are reported one by one and the smoke stops honestly; with
#                       some peers known and some not it goes on with the ones it got
#   S2 usage            --peers mistakes, an unknown option, a second ticker: exit 2, nothing left behind
#   S3 stopped early    an asset the sources do not know: the smoke fails, still ends with its banner, leaves nothing
#   S4 documents        docs/design/data-sources.md §4 holds the dated live run; docs/SPEC.md, SKILL.md and
#                       docs/design/pipeline.md state the new stop
#   S5 interrupted      Ctrl-C in the middle of a run: exit 130, still ends with its banner, leaves nothing
shopt -s nullglob
export LC_ALL=C
# CR_R6_LIB=1 makes the R6 probe (and through it the earlier ones) define its functions and stop before its scenarios
# shellcheck source=r6_report.sh
CR_R6_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r6_report.sh"
unset CR_R6_LIB

# ---------------------------------------------------------------- this stage's own machinery

BANNER="冒烟用的固定内容，不是投研结论。"
DEAD_PROXY="http://127.0.0.1:9" # nothing listens here: curl fails at once instead of reaching the network
USER_HOME=""; SMOKE_OUT=""; SMOKE_RC=0

smoke() { # <arguments...>: scripts/smoke.sh the way the user runs it — the stub as its fetch command, a home of the
          # probe's own as the user's, the dead proxy; SMOKE_OUT and SMOKE_RC hold what came back
    SMOKE_OUT="$(cd "$CR_ROOT" && env CRYPTO_RESEARCH_HOME="$USER_HOME" https_proxy="$DEAD_PROXY" http_proxy="$DEAD_PROXY" \
        all_proxy="$DEAD_PROXY" bash scripts/smoke.sh "$@" 2>&1)"; SMOKE_RC=$?
    printf '%s\n' "$SMOKE_OUT" > "$WORK/smoke-last.log"
}
usage_case() { # <name> <arguments...>: a usage error, exit 2
    local name="$1"; shift
    smoke "$@"
    check_eq "$name 退出 2" 2 "$SMOKE_RC"
}
make_user_home() { # a research home the user set beforehand: a sentinel file and the shell of an earlier run
    USER_HOME="$WORK/user-home"
    mkdir -p "$USER_HOME/r000-20260101"
    printf 'sentinel\n' > "$USER_HOME/keep.txt"
    printf 'r000-20260101\n' > "$USER_HOME/r000-20260101/run.id"
    printf 'v2:0000\n' > "$USER_HOME/r000-20260101/seal"
}
first_line() { printf '%s\n' "$1" | grep -v '^[[:space:]]*$' | head -n 1; }
smoke_home() { printf '%s\n' "$1" | sed -n 's/^运行 [^ ]*（临时家目录 \(.*\)）$/\1/p' | head -n 1; }
last_route() { printf '%s\n' "$1" | /usr/bin/grep -E '^(NEXT|DONE):' | tail -n 1; } # the last instruction next gave
summary_line() { printf '%s\n' "$1" | /usr/bin/grep '^事实表 ' | tail -n 1; }
facts_count() { printf '%s\n' "$(summary_line "$1")" | sed -n 's/^事实表 \([0-9]*\) 行.*/\1/p'; }
banner_count() { printf '%s\n' "$1" | /usr/bin/grep -cxF "$BANNER"; }
smoke_dirs() { # how many crypto-research-smoke.* directories the temp folder holds right now
    local d
    d=("${TMPDIR:-/tmp}"/crypto-research-smoke.*)
    printf '%d\n' "${#d[@]}"
}
tree_digest() { # <dir>: one checksum over every file below the directory, names included
    find "$1" -type f | LC_ALL=C sort | while IFS= read -r f; do
        printf '%s\t%s\n' "${f#"$1"/}" "$(sha256_of "$f")"
    done | perl -MDigest::SHA -e 'local $/; my $t = <STDIN> // ""; print Digest::SHA::sha256_hex($t)'
}

# ---------------------------------------------------------------- this probe's own machinery must be right

selftest8() {
    local sample short d a b sd
    sample="$(printf '%s\n' "$BANNER" '冒烟资产 HYPE；协议标识 hyperliquid；同业 a:b' '' \
        '运行 r001-20261209（临时家目录 /no/such/home）' '阶段：范围' \
        'NEXT: bash scripts/crypto_research_ctl.sh scope r001-20261209' '行情完成' \
        'DONE: 报告完成，七个阶段都已过闸' '事实表 107 行；报告 10 章；末行：研究记录，不构成投资建议' "$BANNER")"
    check_eq "自检：首行" "$BANNER" "$(first_line "$sample")"
    check_eq "自检：末行" "$BANNER" "$(last_line "$sample")"
    check_eq "自检：固定内容这句话数得出两处" "2" "$(banner_count "$sample")"
    check_eq "自检：从运行那一行取到临时家目录" "/no/such/home" "$(smoke_home "$sample")"
    check_eq "自检：路由的最后一行是 DONE" "DONE: 报告完成，七个阶段都已过闸" "$(last_route "$sample")"
    check_eq "自检：统计行取得出来" "事实表 107 行；报告 10 章；末行：研究记录，不构成投资建议" "$(summary_line "$sample")"
    check_eq "自检：事实表行数读出来是 107" "107" "$(facts_count "$sample")"

    # an output the way the old smoke left it: no banner, stopped when next offered verify
    short="$(printf '%s\n' '运行 r001-20261209（家目录 /tmp/x）' '阶段：论点' \
        'NEXT: bash scripts/crypto_research_ctl.sh verify r001-20261209' '论点阶段需要模型驱动 research 核验主张（verify），冒烟不覆盖，到此为止。' 'price\t55')"
    check_eq "自检：旧式输出里固定内容这句话出现 0 次" "0" "$(banner_count "$short")"
    check_eq "自检：旧式输出取不出临时家目录" "" "$(smoke_home "$short")"
    check_eq "自检：旧式输出没有统计行" "" "$(summary_line "$short")"
    check_eq "自检：旧式输出的事实表行数读不出来" "" "$(facts_count "$short")"
    if printf '%s\n' "$(last_route "$short")" | /usr/bin/grep -Eq '^DONE:'; then notok "自检：旧式输出没有走到 DONE" "got: $(last_route "$short")"
    else ok "自检：旧式输出没有走到 DONE"; fi

    d="$WORK/self-home"; mkdir -p "$d/r000-20260101"
    printf 'sentinel\n' > "$d/keep.txt"; printf 'r000-20260101\n' > "$d/r000-20260101/run.id"
    a="$(tree_digest "$d")"; b="$(tree_digest "$d")"
    check_eq "自检：目录摘要可重复" "$a" "$b"
    touch "$d/keep.txt"; check_eq "自检：只改修改时间摘要不变" "$a" "$(tree_digest "$d")"
    printf 'sentinel two\n' > "$d/keep.txt"
    if [[ "$a" != "$(tree_digest "$d")" ]]; then ok "自检：改一个字节摘要就变"; else notok "自检：改一个字节摘要就变" "digest unchanged"; fi
    printf 'sentinel\n' > "$d/keep.txt"; check_eq "自检：改回去摘要复原" "$a" "$(tree_digest "$d")"

    a="$(smoke_dirs)"; sd="${TMPDIR:-/tmp}/crypto-research-smoke.selftest"; mkdir "$sd"; b="$(smoke_dirs)"
    check_eq "自检：临时目录数得出多出来的那个" "$((a + 1))" "$b"
    rmdir "$sd"; check_eq "自检：临时目录删掉后数回去" "$a" "$(smoke_dirs)"
}

# ---------------------------------------------------------------- scenarios

s1_seven_stages() {
    local before home n0 line n
    use_home4 "$WORK/home/s1" ok ok ok
    make_user_home
    before="$(tree_digest "$USER_HOME")"; n0="$(smoke_dirs)"
    smoke HYPE --peers peera:peer-a,peerb:peer-b,peerc:peer-c
    check_eq "S1 取数桩下冒烟退出 0" 0 "$SMOKE_RC"
    check_eq "S1 第一行写明这是冒烟用的固定内容" "$BANNER" "$(first_line "$SMOKE_OUT")"
    check_eq "S1 末行再写一遍这是冒烟用的固定内容" "$BANNER" "$(last_line "$SMOKE_OUT")"
    check_eq "S1 固定内容这句话首尾各一次" "2" "$(banner_count "$SMOKE_OUT")"
    check_eq "S1 next 给出的最后一条指令是 DONE: 报告完成" "DONE: 报告完成，七个阶段都已过闸" "$(last_route "$SMOKE_OUT")"
    local w
    for w in 行情完成 基本面完成 论点完成 估值完成 风险完成 报告完成; do
        check_re "S1 路上打印了 $w" "^$w\$" "$SMOKE_OUT"
    done
    check_re "S1 写明 research 入口指到了不存在的路径" 'research 入口指到不存在的路径' "$SMOKE_OUT"
    check_re "S1 写明走了核验源不可用的降级、主张停在未核验" '核验源不可用.*未核验' "$SMOKE_OUT"
    check_re "S1 核验那一步确实记了核验源不可用" '^核验源不可用（未装 research：' "$SMOKE_OUT"
    home="$(smoke_home "$SMOKE_OUT")"
    if [[ -n "$home" ]]; then ok "S1 输出里报出了临时家目录"; else notok "S1 输出里报出了临时家目录" "no 运行 line with a home"; fi
    if [[ -n "$home" && ! -e "$home" ]]; then ok "S1 临时家目录在跑完后不存在"
    else notok "S1 临时家目录在跑完后不存在" "home read: '$home'"; fi
    check_eq "S1 临时目录没有留在临时文件夹里" "$n0" "$(smoke_dirs)"
    check_eq "S1 用户预置的 CRYPTO_RESEARCH_HOME 里的内容不被改动" "$before" "$(tree_digest "$USER_HOME")"
    line="$(summary_line "$SMOKE_OUT")"
    check_re "S1 打印了事实表行数、报告章数与末行" '^事实表 [0-9]+ 行；报告 10 章；末行：研究记录，不构成投资建议$' "$line"
    n="$(facts_count "$SMOKE_OUT")"
    if [[ "$n" =~ ^[0-9]+$ ]] && [[ "$n" -ge 60 ]]; then ok "S1 事实表行数不少于 60（读到 $n）"
    else notok "S1 事实表行数不少于 60" "count read: '$n'"; fi
    check_re "S1 事实表本身也打印了" "^price"$'\t' "$SMOKE_OUT"
    check_eq "S1 打印的事实表行数等于它自己打印出的事实行数" "$(printf '%s\n' "$SMOKE_OUT" | awk -F'\t' 'NF >= 8' | wc -l | tr -d ' ')" "$n"
    check_re "S1 打印了冒烟用的三个同业" '同业 peera:peer-a,peerb:peer-b,peerc:peer-c' "$SMOKE_OUT"
    # the canned assumptions put the two methods more than 20% apart under the stub: the gate asks for a ruling once
    check_eq "S1 两法相差超过两成时闸门要过一次裁定" "1" "$(printf '%s\n' "$SMOKE_OUT" | /usr/bin/grep -c '^GATE: 两法目标价相差 [0-9.]*%，超过两成，需要一条裁定')"
    check_re "S1 冒烟登记了写死的裁定" '^r01$' "$SMOKE_OUT"

    # peers the sources do not know: each one is reported, and with none left the smoke stops at the valuation stage
    smoke HYPE
    check_eq "S1 同业一个都登记不上时冒烟以 1 结束" 1 "$SMOKE_RC"
    check_eq "S1 三个没登记上的同业各报了一次" "3" "$(printf '%s\n' "$SMOKE_OUT" | /usr/bin/grep -c '没有登记上')"
    check_re "S1 停在估值阶段并写明还没有同业" '^GATE: 估值还没有同业' "$SMOKE_OUT"
    check_eq "S1 同业登记不上时也以冒烟用的固定内容收尾" "$BANNER" "$(last_line "$SMOKE_OUT")"
    check_eq "S1 用户预置的家目录这一次也没被改动" "$before" "$(tree_digest "$USER_HOME")"

    # some peers known, some not: the ones that fail are reported one by one, the valuation goes on with the rest
    smoke HYPE --peers peera:peer-a,uniswap:uniswap,lido-dao:lido
    check_eq "S1 同业只登记上一部分时冒烟仍以 0 结束" 0 "$SMOKE_RC"
    check_eq "S1 同业只登记上一部分时最后一条指令是 DONE: 报告完成" "DONE: 报告完成，七个阶段都已过闸" "$(last_route "$SMOKE_OUT")"
    check_eq "S1 两个没登记上的同业各报了一次" "2" "$(printf '%s\n' "$SMOKE_OUT" | /usr/bin/grep -c '没有登记上')"
    check_re "S1 登记上的那个同业进了事实表" '^p01_' "$SMOKE_OUT"
    check_nore "S1 事实表里没有第二个同业的行" '^p0[23]_' "$SMOKE_OUT"
    check_eq "S1 同业只登记上一部分时用户预置的家目录没被改动" "$before" "$(tree_digest "$USER_HOME")"
    check_eq "S1 同业只登记上一部分时也没有留下临时目录" "$n0" "$(smoke_dirs)"
}

s2_usage() {
    local n0
    use_home4 "$WORK/home/s2" ok ok ok
    make_user_home
    n0="$(smoke_dirs)"
    usage_case "S2 --peers 没有值" --peers
    usage_case "S2 --peers 少了冒号" --peers peera
    usage_case "S2 --peers 少了协议标识" --peers peera:
    usage_case "S2 --peers 少了 CoinGecko id" --peers :peer-a
    usage_case "S2 --peers 带空白" --peers "peera:peer-a, peerb:peer-b"
    usage_case "S2 未知选项" --no-such-option
    usage_case "S2 第二个 ticker" HYPE BTC
    usage_case "S2 --llama 没有配 --basis" BTC --llama some-protocol
    check_eq "S2 用法错误不留临时目录" "$n0" "$(smoke_dirs)"
    check_nore "S2 用法错误时不打印固定内容这句话" '冒烟用的固定内容' "$SMOKE_OUT"
}

s3_stopped_early() {
    local before home
    use_home4 "$WORK/home/s3" ok ok ok
    make_user_home
    before="$(tree_digest "$USER_HOME")"
    smoke NOPE
    check_eq "S3 资产在数据来源里找不到时冒烟以 1 结束" 1 "$SMOKE_RC"
    check_eq "S3 第一行仍是冒烟用的固定内容" "$BANNER" "$(first_line "$SMOKE_OUT")"
    check_eq "S3 中途失败也以冒烟用的固定内容收尾" "$BANNER" "$(last_line "$SMOKE_OUT")"
    home="$(smoke_home "$SMOKE_OUT")"
    if [[ -z "$home" || ! -e "$home" ]]; then ok "S3 中途失败也没有留下临时家目录"
    else notok "S3 中途失败也没有留下临时家目录" "home read: '$home'"; fi
    check_eq "S3 中途失败时用户预置的家目录没被改动" "$before" "$(tree_digest "$USER_HOME")"
    check_nore "S3 中途失败时没有打印 DONE" '^DONE:' "$SMOKE_OUT"
}

s4_documents() {
    local text
    text="$(awk '/^## 4\./ { on = 1 } /^## 5\./ { on = 0 } on' "$CR_ROOT/docs/design/data-sources.md" 2>/dev/null)"
    check_re "S4 data-sources.md 第 4 节记了带日期的 HYPE 联网实跑，走到报告完成" \
        '^- 2026-[0-9]{2}-[0-9]{2}[^·]*· HYPE · `bash scripts/smoke\.sh HYPE[^`]*`.*报告完成' "$text"
    text="$(cat "$CR_ROOT/docs/SPEC.md" 2>/dev/null)"
    check_re "S4 docs/SPEC.md 的冒烟那一句写的是七个阶段到报告完成" '冒烟.*七个阶段.*报告完成' "$text"
    check_nore "S4 docs/SPEC.md 不再说冒烟只跑通行情阶段" '冒烟命令，对一个真实资产跑通行情阶段' "$text"
    text="$(cat "$CR_ROOT/SKILL.md" 2>/dev/null)"
    check_re "S4 SKILL.md 的冒烟命令写到报告完成" 'smoke\.sh.*报告完成' "$text"
    check_re "S4 SKILL.md 的冒烟命令带了 --peers" 'smoke\.sh.*--peers' "$text"
    text="$(cat "$CR_ROOT/docs/design/pipeline.md" 2>/dev/null)"
    check_re "S4 pipeline.md 写了冒烟用的固定内容不是投研结论" 'smoke\.sh.*不是投研结论' "$text"
    check_re "S4 pipeline.md 写了冒烟把 research 入口指到不存在的路径" 'smoke\.sh.*不存在的路径' "$text"
}

# ---------------------------------------------------------------- S5: interrupted in the middle of a run

write_launcher() { # a launcher in the probe's own work directory: smoke.sh in a process group of its own, with
                   # SIGINT and SIGTERM deliverable. A non-interactive shell starts a background job with SIGINT
                   # ignored, and a signal ignored on entry cannot be trapped; a blocked signal mask survives
                   # exec as well. Neither can be undone from the probe's own bash, so perl resets both before it
                   # hands over: perl core POSIX only (AGENTS.md: perl core modules, no python, no jq).
    cat > "$WORK/launch_int.sh" <<'LAUNCH'
#!/usr/bin/env bash
exec perl -MPOSIX -e 'my $s = POSIX::SigSet->new(POSIX::SIGINT(), POSIX::SIGTERM());
    POSIX::sigprocmask(POSIX::SIG_UNBLOCK(), $s); $SIG{INT} = "DEFAULT"; $SIG{TERM} = "DEFAULT";
    POSIX::setpgid(0, 0); exec @ARGV;' bash "$1/scripts/smoke.sh" HYPE --peers peera:peer-a,peerb:peer-b,peerc:peer-c
LAUNCH
}

s5_interrupted() {
    local before n0 log pid tries rc home out
    use_home4 "$WORK/home/s5" ok ok ok
    make_user_home
    before="$(tree_digest "$USER_HOME")"; n0="$(smoke_dirs)"
    write_launcher
    log="$WORK/s5.log"
    env CRYPTO_RESEARCH_HOME="$USER_HOME" https_proxy="$DEAD_PROXY" http_proxy="$DEAD_PROXY" \
        all_proxy="$DEAD_PROXY" bash "$WORK/launch_int.sh" "$CR_ROOT" >"$log" 2>&1 &
    pid=$!
    # the signal goes once the smoke is past mktemp: the 运行 line names its temporary home
    tries=300 # 30 s at most for that line to show up
    while [[ "$tries" -gt 0 ]]; do
        /usr/bin/grep -q '^运行 ' "$log" 2>/dev/null && break
        tries=$((tries - 1)); sleep 0.1
    done
    kill -INT -- "-$pid" 2>/dev/null || true # what a terminal sends to the whole foreground group on Ctrl-C
    tries=100 # 10 s at most for it to stop
    while [[ "$tries" -gt 0 ]]; do
        kill -0 "$pid" 2>/dev/null || break
        tries=$((tries - 1)); sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
        kill -KILL -- "-$pid" 2>/dev/null || true # a smoke that did not stop must not hang the probe
    fi
    wait "$pid"; rc=$?
    out="$(cat "$log")"
    check_eq "S5 中断后冒烟以 130 结束" 130 "$rc"
    check_eq "S5 中断后末行仍是冒烟用的固定内容" "$BANNER" "$(last_line "$out")"
    check_eq "S5 中断后固定内容这句话首尾各一次" "2" "$(banner_count "$out")"
    check_nore "S5 中断后没有打印 DONE" '^DONE:' "$out"
    home="$(smoke_home "$out")"
    if [[ -z "$home" || ! -e "$home" ]]; then ok "S5 中断后没有留下临时家目录"
    else notok "S5 中断后没有留下临时家目录" "home read: '$home'"; fi
    check_eq "S5 中断后没有留下临时目录" "$n0" "$(smoke_dirs)"
    check_eq "S5 中断后用户预置的家目录没被改动" "$before" "$(tree_digest "$USER_HOME")"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R8_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r8_smoke.sh [--selftest]" >&2
    exit 2
fi
build_kit
build_kit2
build_kit3
build_kit4
if [[ "${1:-}" == --selftest ]]; then
    selftest8
else
    s1_seven_stages
    s2_usage
    s3_stopped_early
    s4_documents
    s5_interrupted
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
