#!/usr/bin/env bash
# Records one test run as a GitHub issue labelled test-run: open while red,
# closed when green. Usage: scripts/record-run.sh <run directory>
# The run directory comes from scripts/e2e.sh: summary.md and results.xml.
set -euo pipefail
dir=${1:?run directory}
dir=${dir%/}
[ -f "$dir/results.xml" ] && [ -f "$dir/summary.md" ] || { echo "not a run directory: $dir" >&2; exit 1; }

attr() { grep -o "<testsuites[^>]*" "$dir/results.xml" | grep -o "$1=\"[0-9]*\"" | head -1 | tr -dc '0-9'; }
tests=$(attr tests); failures=$(attr failures); errors=$(attr errors); skipped=$(attr skipped)
bad=$(( ${failures:-0} + ${errors:-0} ))
result=$([ "$bad" -eq 0 ] && echo passed || echo failed)
commit=$(git rev-parse --short HEAD)
id=$(basename "$dir")

for label in test-run "run:passed" "run:failed"; do
    gh label create "$label" --force >/dev/null 2>&1 || true
done

# The summary as the issue takes it. GitHub refuses a body over 65536 characters, and a full
# round with the Mac half is over 100 kB of rows: then the rows that are ok or skipped are left
# out of the results table and counted under it, per kind. Every row is in the run directory.
summary() {
    if [ "$(wc -c < "$dir/summary.md")" -le 60000 ]; then cat "$dir/summary.md"; return; fi
    local row='/^## Results/ { table = 1 }
        { quiet = 0 }
        table && NF >= 6 { kind = $2; result = $5; gsub(/ /, "", kind); gsub(/ /, "", result)
                           quiet = (result == "ok" || result == "skipped") }'
    awk -F'|' "$row !quiet { print }" "$dir/summary.md"
    printf '\nRows that are ok or skipped are left out here (the issue would be too long); all are in the run directory:\n\n'
    awk -F'|' "$row quiet { n[kind \" \" result]++ } END { for (k in n) print \"- \" k \": \" n[k] }" "$dir/summary.md" | sort
}

if [ -n "${RUN_URL:-}" ]; then
    where="[workflow run]($RUN_URL); logs, screenshots and traces are its artifacts"
else
    where="local run; logs, screenshots and traces are in \`$id\` on the machine that ran it"
fi
body="| | |
|---|---|
| Result | **$result** |
| Commit | \`$commit\` |
| Tests | ${tests:-0} total, $bad failed, ${skipped:-0} skipped |
| Run | $where |

$(summary)"
# Through the REST API, and asked again when GitHub does not answer: `gh issue create` looks the
# labels up through GraphQL first, and on 2026-12-11 that answered 502 once (run 48767666565),
# which left a run that had passed unrecorded and its job red. An issue is made by one request
# here, so a request that failed made none and asking again makes no second one.
again() { # <command...>: up to four times, 10, 20 and 40 s apart
    local wait=10 try
    for try in 1 2 3 4; do
        "$@" && return 0
        [ "$try" = 4 ] && break
        echo "GitHub did not take the request (attempt $try): asking again in $wait s" >&2
        sleep "$wait"; wait=$((wait * 2))
    done
    return 1
}
repo=${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}
text=$(mktemp); trap 'rm -f "$text"' EXIT
printf '%s' "$body" > "$text"
issue=$(again gh api "repos/$repo/issues" -f title="Run $id: $result @ $commit" \
    -f "labels[]=test-run" -f "labels[]=run:$result" -F body=@"$text" --jq '[.number, .html_url] | @tsv')
number=${issue%%$'\t'*}; url=${issue#*$'\t'}
if [ "$result" = passed ]; then
    again gh api -X PATCH "repos/$repo/issues/$number" -f state=closed -f state_reason=completed --silent
fi
echo "$url"
