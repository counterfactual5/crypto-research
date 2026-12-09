# tests/lib.sh — assertion helpers for tests/cases/*.sh, sourced by tests/run.sh in a subshell per case.
# A failed assertion prints the case, the assertion, want and got, then exits the case subshell with 1: the later
# assertions of a case usually depend on the earlier ones, so a case stops at its first failure.
# State of a case: CR_CASE and CR_ROOT come from tests/run.sh; CR_OUT / CR_RC hold the last cr_run; CR_TMPDIRS
# lists the directories cr_tmp made (tests/run.sh removes them when the case ends), and CR_TMPDIRS_FILE is the
# manifest it writes them to as well, for the callers that run cr_tmp in a subshell of their own.

CR_OUT=""; CR_RC=0; CR_TMPDIRS=()

cr_root() { printf '%s\n' "$CR_ROOT"; }

cr_tmp() { # -> a new empty directory under $TMPDIR. The path is recorded twice: in CR_TMPDIRS, and in the
           # manifest CR_TMPDIRS_FILE when the runner set one. A caller that takes the path through a command
           # substitution runs this function in a subshell, and an array appended there does not survive; a line
           # written to a file does.
    local d
    d="$(mktemp -d "${TMPDIR:-/tmp}/crypto-research-test.XXXXXX")" || return 1
    CR_TMPDIRS+=("$d")
    if [[ -n "${CR_TMPDIRS_FILE:-}" ]]; then printf '%s\n' "$d" >> "$CR_TMPDIRS_FILE"; fi
    printf '%s\n' "$d"
}

cr_run() { # <command...>: keep the merged output in CR_OUT and the exit code in CR_RC
    CR_OUT="$( "$@" 2>&1 )"; CR_RC=$?
    return 0
}

cr_fail() { # <assertion> <detail lines...>
    local l
    printf 'FAIL %s: %s\n' "$CR_CASE" "$1"
    shift
    for l in "$@"; do printf '     %s\n' "$l"; done
    printf '     --- last output (rc=%s) ---\n' "$CR_RC"
    printf '%s\n' "$CR_OUT" | tail -n 15 | sed 's/^/     /'
    exit 1
}

cr_rc() { # <assertion> <want exit code>
    [[ "$CR_RC" == "$2" ]] || cr_fail "$1" "want exit code $2"
    printf 'ok   %s\n' "$1"
}

cr_out() { # <assertion> <ERE>: some line of CR_OUT matches
    printf '%s\n' "$CR_OUT" | grep -Eq -- "$2" || cr_fail "$1" "want a line matching: $2"
    printf 'ok   %s\n' "$1"
}

cr_no_out() { # <assertion> <ERE>: no line of CR_OUT matches
    if printf '%s\n' "$CR_OUT" | grep -Eq -- "$2"; then cr_fail "$1" "want no line matching: $2"; fi
    printf 'ok   %s\n' "$1"
}

cr_eq() { # <assertion> <want> <got>
    [[ "$2" == "$3" ]] || cr_fail "$1" "want: $2" "got:  $3"
    printf 'ok   %s\n' "$1"
}

cr_file() { # <assertion> <path>
    [[ -e "$2" ]] || cr_fail "$1" "missing: $2"
    printf 'ok   %s\n' "$1"
}

cr_nofile() { # <assertion> <path>
    [[ ! -e "$2" ]] || cr_fail "$1" "must not exist: $2"
    printf 'ok   %s\n' "$1"
}

cr_has() { # <assertion> <path> <ERE>: some line of the file matches
    grep -Eq -- "$3" "$2" || cr_fail "$1" "want a line matching: $3" "in: $2"
    printf 'ok   %s\n' "$1"
}
