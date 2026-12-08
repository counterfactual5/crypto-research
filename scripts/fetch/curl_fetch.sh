#!/usr/bin/env bash
# curl_fetch.sh — the default fetch command of the skill: <url> <outfile>. Writes the response body to the
# file (a non-2xx body too), prints the HTTP status code on the first line of stdout and exits 0 whenever
# there is a response; exits non-zero when there is no response (offline, timeout, DNS). See
# docs/design/pipeline.md §2. The tests never run this script: they replace CRYPTO_RESEARCH_FETCH with a stub.
set -u
export LC_ALL=C
PATH="/usr/bin:/bin:/usr/sbin:/sbin${PATH:+:$PATH}"

[[ $# -eq 2 ]] || { echo "usage: curl_fetch.sh <url> <outfile>" >&2; exit 2; }
url="$1" out="$2"

code="$(curl -sS -L --connect-timeout 10 --max-time 25 -o "$out" -w '%{http_code}' -- "$url" 2>/dev/null)"
rc=$?
if [[ "$rc" -ne 0 ]]; then
    exit "$rc" # no response: curl's own exit code (6 DNS, 7 connect, 28 timeout, ...)
fi
case "$code" in
    ''|*[!0-9]*) exit 1 ;; # curl claimed success without a usable status line: no response to report
esac
printf '%s\n' "$code"
exit 0
