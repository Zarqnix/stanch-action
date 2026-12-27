#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
# Runs "stanch verify" on the pull request's receipt and writes the job summary.
set -euo pipefail
fail() {
    echo "::error::$1" >&2
    printf '### Stanch receipt: not accepted\n\n%s\n' "$1" >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
    exit 1
}
bin=${STANCH_BIN:?install.sh has not run}
receipt=${INPUT_RECEIPT:-stanch_receipt.json}
args=(verify "$receipt" --repo .)
ids=0
for id in $(tr ',\n\r\t' '    ' <<<"${INPUT_ALLOWED_KEY_IDS:-}"); do
    [[ $id =~ ^[0-9a-f]{64}$ ]] || fail "allowed-key-ids must hold key IDs of 64 lowercase hexadecimal digits"
    args+=(--allowed-key-id "$id")
    ids=$((ids + 1))
done
[ "$ids" -gt 0 ] || fail "allowed-key-ids is empty. Without a pinned key, a receipt signed by anyone would pass."
[ -f "$receipt" ] || fail "The pull request has no receipt (stanch_receipt.json)."
# The commit in the event can be older than the branch is now. A pull request could then
# undo what was merged since, and still be accepted.
if [ -z "${INPUT_BASE:-}" ] && [ -n "${BASE_BRANCH:-}" ]; then
    INPUT_BASE=$(git rev-parse --verify --quiet --end-of-options "refs/remotes/origin/$BASE_BRANCH^{commit}") ||
        fail "The branch that this pull request targets is missing here. Check out with fetch-depth: 0."
fi
# Without both, Stanch would check less than a gate needs, and still say VALID.
full_id='^([0-9a-f]{40}|[0-9a-f]{64})$'
for name in base head; do
    value=${INPUT_BASE:-}
    [ "$name" = base ] || value=${INPUT_HEAD:-}
    [[ $value =~ $full_id ]] || fail "There is no full commit ID for \"$name\". Run this action on pull_request events, or set it yourself."
done
args+=(--base "$INPUT_BASE" --head "$INPUT_HEAD")
[ -z "${INPUT_CHAIN_ROOT:-}" ] || args+=(--chain-root "$INPUT_CHAIN_ROOT")
code=0
out=$("$bin" "${args[@]}" 2>&1) || code=$?
# Nothing in a receipt may be taken for a command to the runner.
stop=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
printf '::stop-commands::%s\n%s\n::%s::\n' "$stop" "$out" "$stop"
# The receipt comes from the pull request, so nothing in it may be read as markup.
escaped=$(printf '%s' "$out" | sed -e 's/&/\&amp;/g' -e 's/</\&lt;/g' -e 's/>/\&gt;/g')
{
    if [ "$code" = 0 ]; then echo "### Stanch receipt: accepted"; else echo "### Stanch receipt: not accepted"; fi
    printf '\n<pre>\n%s\n</pre>\n' "$escaped"
} >>"${GITHUB_STEP_SUMMARY:-/dev/null}"
exit "$code"
