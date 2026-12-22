#!/usr/bin/env bash
# tests/doc_links.sh — every relative link in the entry file and the reference files must point at a file
# that exists (AGENTS.md asks for a link check). The design documents under docs/design/ are the maintainer's
# local notes and are checked too when they are present. `make lint` runs it.
# Links to the web, mail addresses and pure anchors (#…) are not this check's business; an anchor
# after a path (#…) is dropped before the path is resolved. Exit: 0 every link resolves | 1 at least
# one broken link, each named | 2 the check itself could not run.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"

status=0
checked=0
for f in "$root/SKILL.md" "$root"/references/*.md "$root"/docs/design/*.md; do
    [[ -f "$f" ]] || continue
    dir="$(dirname "$f")"
    rel="${f#"$root"/}"
    # Inline destinations (including balanced parentheses and optional titles) and reference definitions.
    targets="$(perl -0777 -ne '
        my $bare = qr{((?:\\[^\r\n]|[^()\s<>\\]|(?<parens>\((?:\\[^\r\n]|[^()\s<>\\]|(?&parens))*\)))+)};
        my $dest = qr{(?:<([^<>\r\n]*)>|$bare)};
        my $title = qr{(?:"(?:\\.|[^"\\])*"|\x27(?:\\.|[^\x27\\])*\x27|\((?:\\.|[^)\\])*\))};
        s/^ {0,3}(`{3,}|~{3,})[^\n]*\n.*?^ {0,3}\1[ \t]*$//msg;
        while (/\]\(\s*$dest(?:\s+$title)?\s*\)|^ {0,3}\[[^\]\n]+\]:[ \t]*(?:\n[ \t]*)?$dest(?=\s|$)/mg) {
            my $target = $1 // $2 // $4 // $5;
            $target =~ s/\\([[:punct:]])/$1/g;
            $target =~ s/%([0-9a-fA-F]{2})/chr(hex($1))/eg;
            print "$target\n";
        }
    ' "$f")" || exit 2
    while IFS= read -r t; do
        [[ -n "$t" ]] || continue
        case "$t" in http://*|https://*|mailto:*|\#*) continue ;; esac
        t="${t%%\#*}"
        [[ -n "$t" ]] || continue
        checked=$((checked + 1))
        if [[ ! -e "$dir/$t" ]]; then
            printf 'broken link: %s -> %s\n' "$rel" "$t"
            status=1
        fi
    done <<< "$targets"
done
printf 'doc links: %d checked, %s\n' "$checked" "$([[ "$status" -eq 0 ]] && printf 'all resolve' || printf 'some broken')"
exit "$status"
