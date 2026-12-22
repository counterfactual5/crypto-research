#!/usr/bin/env bash
# tests/acceptance/r7_skill_closure.sh — the acceptance probe of roadmap stage R7 (SKILL.md 收口).
#   bash tests/acceptance/r7_skill_closure.sh              run from any directory
#   bash tests/acceptance/r7_skill_closure.sh --selftest   only this probe's own machinery
# Exit: 0 every assertion passed | 1 at least one failed | 2 the probe itself could not run.
#
# It reuses the R1 assertion helpers read-only (CR_R6_LIB=1 makes the earlier probes define their
# functions and stop before their scenarios) and adds:
#   - lines_of / longest_char: the size of the entry file, lines and characters of its longest line
#   - old_doc_assertions: the documentation assertions of the six earlier probes, read out of their own
#     source and run against the entry file as it is now, so a line dropped in the closure cannot slip by
#   - a copy of the repository without .git in which one linked file is deleted: `make lint` must refuse it
# Scenarios:
#   C1 entry file   at most 60 lines and 240 characters on a line; each of the eight reference files is linked
#   C2 kept words   every documentation assertion of r1 to r6 about the entry file and its closure still passes, and there are many
#   C3 references   the first line of each of the eight reference files states its boundary
#   C4 link check   a copy with a deleted linked file, and copies with a broken link inside two reference files,
#                    make `make lint` exit non-zero naming each; the real tree lints clean
shopt -s nullglob
export LC_ALL=C
# CR_R6_LIB=1 makes the R6 probe (and through it the earlier ones) define its functions and stop before its scenarios
# shellcheck source=r6_report.sh
CR_R6_LIB=1 . "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)/r6_report.sh"
unset CR_R6_LIB

# ---------------------------------------------------------------- this stage's own readers

lines_of() { wc -l < "$1" | tr -d ' '; }                                    # <file>: its lines, the last one ending in a newline
longest_char() { perl -CSD -ne 'chomp; $m = length($_) if length($_) > $m; END { print $m + 0 }' "$1"; } # <file>: characters of its longest line
at_most() { # <name> <limit> <got>
    if [[ "$3" -le "$2" ]]; then ok "$1（$3，上限 $2）"; else notok "$1" "got: $3, at most $2"; fi
}
at_least() { # <name> <floor> <got>
    if [[ "$3" -ge "$2" ]]; then ok "$1（$3，下限 $2）"; else notok "$1" "got: $3, at least $2"; fi
}
OLD_PROBES='r1_pipeline.sh r2_fundamentals.sh r3_thesis.sh r4_valuation.sh r5_risk.sh r6_report.sh'
doc_lines_of() { # <probe file>: the assertion lines it makes about the entry file — the check_* calls whose subject is
    # the entry file's text or path, or the closure text, and the for loop over the stage table — in file order
    awk -v s='skill="$CR_ROOT/SKILL.md"' '
        index($0, s) { on = 1; next }
        on && /^[ \t]*fi[ \t]*$/ { on = 0 }
        on && /^[ \t]*check_(re|nore|has)[ \t]/ && ($0 ~ /"\$text"/ || $0 ~ /"\$closure"/ || $0 ~ /\$skill/) { print }
        on && /^[ \t]*for a in / { print }
        on && /^[ \t]*done[ \t]*$/ { print }' "$1"
}
old_doc_assertions() { # runs the six earlier probes' documentation assertions against the entry file as it is now
    local p lines
    skill="$CR_ROOT/SKILL.md"
    text="$(cat "$skill")"
    closure="$(closure_text "$skill")"
    for p in $OLD_PROBES; do
        lines="$(doc_lines_of "$CR_ROOT/tests/acceptance/$p")"
        # shellcheck disable=SC2312  # the lines are the earlier probes' own assertion calls, read from tracked files
        eval "$lines"
    done
}

# ---------------------------------------------------------------- this stage's own machinery

copy_tree() { # <destination>: the working tree without .git, workspace and docs/.local
    mkdir -p "$1"
    ( cd "$CR_ROOT" && tar --exclude=.git --exclude=workspace --exclude=docs/.local -cf - . ) | ( cd "$1" && tar -xf - )
}
FIRST_LINE_SHAPE='^# \S.+ — 边界：.+；不回答：\S.+$'
selftest7() { # this probe's own machinery must be right before its red can mean anything
    local d="$WORK/self7" out rc n p
    rm -rf "$d"; mkdir -p "$d"
    printf 'a\nb\nc\n' > "$d/three.txt"
    check_eq "自检：lines_of 数出三行" 3 "$(lines_of "$d/three.txt")"
    printf 'ab\n%s\n' "$(head -c 240 /dev/zero | tr '\0' 'x')" > "$d/long.txt"
    check_eq "自检：longest_char 数出最长一行的字符数" 240 "$(longest_char "$d/long.txt")"
    printf '短\n%s\n' "$(perl -e 'print "字" x 241')" > "$d/cjk.txt"
    check_eq "自检：longest_char 数的是字符，不是字节" 241 "$(longest_char "$d/cjk.txt")"
    printf '# 主题 — 边界：回答甲；不回答：乙\n' > "$d/ok.md"
    printf '# 只是标题\n' > "$d/bad.md"
    out="$( ( check_re 自检 "$FIRST_LINE_SHAPE" "$(head -n 1 "$d/ok.md")" ) 2>&1 )"; check_nore "自检：首行形状放过写了边界的那一行" '^not ok' "$out"
    out="$( ( check_re 自检 "$FIRST_LINE_SHAPE" "$(head -n 1 "$d/bad.md")" ) 2>&1 )"; check_re "自检：首行形状查出只有标题的那一行" '^not ok' "$out"
    # the extraction: every earlier probe yields documentation assertions, and the stage-table loop comes out whole
    n=0
    for p in $OLD_PROBES; do
        n=$((n + $(doc_lines_of "$CR_ROOT/tests/acceptance/$p" | wc -l)))
    done
    at_least "自检：六支旧探针里抽出的 SKILL.md 文档断言行不少于 55" 55 "$n"
    check_eq "自检：r1 的阶段表循环整段抽了出来（for 行、断言行、done 行都在）" 3 \
        "$(doc_lines_of "$CR_ROOT/tests/acceptance/r1_pipeline.sh" | /usr/bin/grep -cE '^[ \t]*(for a in |check_re "SKILL.md 的阶段表有|done[ \t]*$)')"
    # a command dropped from the whole closure (the entry file and every reference file) makes an extracted
    # assertion fail
    rm -rf "$d/closure"; mkdir -p "$d/closure"
    cp "$CR_ROOT/SKILL.md" "$d/closure/SKILL.md"
    cp -R "$CR_ROOT/references" "$d/closure/references"
    find "$d/closure" -name '*.md' -exec perl -ni -e 'print unless /crypto_research_ctl\.sh catalyst |\x60catalyst[\x60 ]/' {} +
    # shellcheck disable=SC2034  # closure is read by the eval'ed assertion lines, not by name here
    out="$( ( skill="$d/closure/SKILL.md"; text="$(cat "$skill")"; closure="$(closure_text "$skill")"; eval "$(doc_lines_of "$CR_ROOT/tests/acceptance/r3_thesis.sh")" ) 2>&1 )"
    check_re "自检：旧探针的文档断言在抽掉催化命令的闭包上会红" '^not ok .*T7 闭包写了登记催化的命令' "$out"
    # the link scenario's machinery on a stand-in tree the selftest builds itself (the real tree gets
    # its checker from the stage): an untouched tree lints clean, a deleted linked file is refused and named
    mkdir -p "$d/standin/tests" "$d/standin/references"
    printf 'lint:\n\t@bash tests/doc_links.sh\n' > "$d/standin/Makefile"
    cat > "$d/standin/tests/doc_links.sh" <<'STANDIN'
#!/usr/bin/env bash
set -u
status=0
for f in SKILL.md references/*.md; do
    while IFS= read -r t; do
        [[ -e "$(dirname "$f")/$t" ]] || { printf 'broken link: %s -> %s\n' "$f" "$t"; status=1; }
    done <<< "$(perl -ne 'while (/\]\(([^)\s]+)\)/g) { print "$1\n" }' "$f")"
done
exit "$status"
STANDIN
    printf '见 [ledger.md](references/ledger.md)。\n' > "$d/standin/SKILL.md"
    printf '# ledger\n' > "$d/standin/references/ledger.md"
    out="$(make -C "$d/standin" lint 2>&1)"; rc=$?
    check_eq "自检：原样的替身树 make lint 退出 0" 0 "$rc"
    rm "$d/standin/references/ledger.md"
    out="$(make -C "$d/standin" lint 2>&1)"; rc=$?
    check_re "自检：删掉被链接的文件后 make lint 退出非 0" '^[1-9][0-9]*$' "$rc"
    check_has "自检：lint 点名断掉的链接" "broken link: SKILL.md -> references/ledger.md" "$out"
    rm -rf "$d"
}

# ---------------------------------------------------------------- scenarios

c1_entry_file() {
    local skill="$CR_ROOT/SKILL.md" text f n
    if [[ ! -f "$skill" ]]; then notok "C1 SKILL.md 在" "missing: $skill"; return 0; fi
    text="$(cat "$skill")"
    n="$(lines_of "$skill")"
    at_most "C1 SKILL.md 不超过 60 行" 60 "$n"
    n="$(longest_char "$skill")"
    at_most "C1 SKILL.md 单行不超过 240 个字符" 240 "$n"
    for f in ledger market fundamentals thesis valuation risk report orchestration; do
        check_re "C1 SKILL.md 链接到 references/$f.md" "\]\(references/$f\.md\)" "$text"
    done
}

c2_kept_words() {
    local p n=0
    for p in $OLD_PROBES; do n=$((n + $(doc_lines_of "$CR_ROOT/tests/acceptance/$p" | wc -l))); done
    at_least "C2 六支旧探针里抽出的 SKILL.md 文档断言行不少于 55（抽取本身没坏）" 55 "$n"
    old_doc_assertions
}

c3_references() {
    local f first
    for f in "$CR_ROOT"/references/*.md; do
        first="$(head -n 1 "$f")"
        check_re "C3 $(basename "$f") 的首行写明了边界" "$FIRST_LINE_SHAPE" "$first"
    done
    check_eq "C3 references 正好八个文件" 8 "$(ls "$CR_ROOT"/references/*.md | wc -l | tr -d ' ')"
}

c4_link_check() {
    local d="$WORK/c4" out rc
    out="$(make -C "$CR_ROOT" lint 2>&1)"; rc=$?
    check_eq "C4 真实树上 make lint 退出 0" 0 "$rc"
    check_has "C4 lint 的输出里有链接检查那一行" 'doc links:' "$out"
    copy_tree "$d/copy" || { notok "C4 拷出一份不带 .git 的副本" "tar failed"; return 0; }
    ok "C4 拷出一份不带 .git 的副本"
    rm "$d/copy/references/valuation.md"
    out="$(make -C "$d/copy" lint 2>&1)"; rc=$?
    check_re "C4 删掉一个被链接的文件后副本的 make lint 退出非 0" '^[1-9][0-9]*$' "$rc"
    check_has "C4 lint 点名断掉的链接" "broken link: SKILL.md -> references/valuation.md" "$out"
    # a link inside a reference file and one inside another reference file are checked too
    printf '\n见 [不存在的文件](no-such-file.md)。\n' >> "$d/copy/references/ledger.md"
    printf '\n见 [另一个不存在的文件](another-missing.md)。\n' >> "$d/copy/references/market.md"
    out="$(make -C "$d/copy" lint 2>&1)"; rc=$?
    check_re "C4 两个 reference 文件里的断链也让 make lint 退出非 0" '^[1-9][0-9]*$' "$rc"
    check_has "C4 lint 点名 references 里的断链" "broken link: references/ledger.md -> no-such-file.md" "$out"
    check_has "C4 lint 点名另一个 reference 里的断链" "broken link: references/market.md -> another-missing.md" "$out"
    rm -rf "$d"
}

# ---------------------------------------------------------------- main

if [[ "${CR_R7_LIB:-}" == 1 ]]; then return 0 2>/dev/null || exit 0; fi
if [[ "$#" -gt 1 ]] || { [[ "$#" -eq 1 && "$1" != --selftest ]]; }; then
    echo "usage: bash tests/acceptance/r7_skill_closure.sh [--selftest]" >&2
    exit 2
fi
build_kit
if [[ "${1:-}" == --selftest ]]; then
    selftest7
else
    c1_entry_file
    c2_kept_words
    c3_references
    c4_link_check
fi
printf '# %d assertions, %d failed\n' "$N" "$FAILED"
[[ "$FAILED" -eq 0 ]]
