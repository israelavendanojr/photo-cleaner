#!/usr/bin/env bash
# Decides which UI tests a CI run needs, for the ui-plan job in .github/workflows/ci.yml.
#
#   full      the nightly run, a manual run with `full`, or a PR labelled run-ui-tests: the four shards
#             of scripts/ui-shards.txt
#   affected  a PR by default, or a manual run with `only`: the classes scripts/ui-test-affected.sh picks
#             (or `only`), up to 4 on one shard, more spread across at most 4 shards
#   none      nothing affected, or a push to main (its PR already ran the affected tests)
#
# Reads EVENT (github.event_name), FULL and ONLY (the manual run's inputs), LABELLED (true when the PR
# has the run-ui-tests label) and BASE_REF (the PR's base branch). Writes mode, only, shards (the matrix
# as a JSON array of {"shard": n, "only": "..."}) and reason to $GITHUB_OUTPUT, and a short report to
# $GITHUB_STEP_SUMMARY. Without them, it prints both to stdout, to try it locally:
#
#   EVENT=pull_request BASE_REF=main scripts/ui-plan.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

event=${EVENT:-pull_request}
max_shards=4
per_shard=4
mode=none
only=""
reason=""
why=""

if [[ "$event" == schedule ]]; then
    mode=full reason="the nightly run on main"
elif [[ "$event" == workflow_dispatch && "${FULL:-false}" == true ]]; then
    mode=full reason="a manual run with full"
elif [[ "$event" == workflow_dispatch && -n "${ONLY:-}" ]]; then
    mode=affected only=$(tr -s ', ' ',' <<< "$ONLY" | sed 's/^,//; s/,$//') reason="a manual run with only"
elif [[ "$event" == pull_request && "${LABELLED:-false}" == true ]]; then
    mode=full reason="the PR has the run-ui-tests label"
elif [[ "$event" == pull_request || "$event" == workflow_dispatch ]]; then
    base="origin/${BASE_REF:-main}"
    why_file=$(mktemp)
    only=$(scripts/ui-test-affected.sh "$base" 2> "$why_file")
    why=$(cat "$why_file")
    rm -f "$why_file"
    if [[ -n "$only" ]]; then
        mode=affected reason="the UI tests this change affects (diff against $base)"
    else
        reason="no UI tests affected (diff against $base)"
    fi
elif [[ "$event" == push ]]; then
    reason="a push to main: its PR ran the affected UI tests, and main runs the full suite nightly"
else
    reason="no UI tests for a $event run"
fi

# The shard matrix, as JSON. Names are test classes or Class/testMethod, so they need no escaping.
entries=()
if [[ "$mode" == full ]]; then
    while read -r shard; do
        entries+=("{\"shard\":$shard,\"only\":\"\"}")
    done < <(awk '!/^[[:space:]]*#/ && NF { print $1 }' scripts/ui-shards.txt | sort -un)
elif [[ "$mode" == affected ]]; then
    IFS=',' read -r -a names <<< "$only"
    count=$(( (${#names[@]} + per_shard - 1) / per_shard ))
    (( count > max_shards )) && count=$max_shards
    lists=()
    for i in "${!names[@]}"; do
        n=$(( i % count ))
        lists[n]="${lists[n]:+${lists[n]},}${names[i]}"
    done
    for n in "${!lists[@]}"; do
        entries+=("{\"shard\":$((n + 1)),\"only\":\"${lists[n]}\"}")
    done
fi
shards="[$(IFS=,; echo "${entries[*]:-}")]"

out=${GITHUB_OUTPUT:-/dev/stdout}
{
    echo "mode=$mode"
    echo "only=$only"
    echo "shards=$shards"
    echo "reason=$reason"
} >> "$out"

summary=${GITHUB_STEP_SUMMARY:-/dev/stdout}
{
    echo "### UI test plan: $mode"
    echo
    echo "Why: $reason."
    if [[ "$mode" == full ]]; then
        echo "Runs the whole suite in the shards of \`scripts/ui-shards.txt\`."
    elif [[ "$mode" == affected ]]; then
        echo
        echo "| Shard | Tests |"
        echo "|---|---|"
        for n in "${!lists[@]}"; do
            echo "| $((n + 1)) | ${lists[n]//,/, } |"
        done
    else
        echo "No UI tests run. Add the \`run-ui-tests\` label to a PR for the full suite."
    fi
    if [[ -n "$why" ]]; then
        echo
        echo '```'
        echo "$why"
        echo '```'
    fi
} >> "$summary"
