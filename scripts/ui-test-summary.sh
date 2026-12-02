#!/usr/bin/env bash
# Writes a Markdown summary of one or more .xcresult bundles: each failed test with file:line and its
# message, then the tests that failed and passed on a retry (flaky). CI appends it to the job summary and
# the step's log.
#
#   scripts/ui-test-summary.sh "Shard 1" build/results/ui-1.xcresult >> "$GITHUB_STEP_SUMMARY"
#
# With ANNOTATE=1 it prints GitHub annotations instead (an error per failure, a warning per flaky test),
# which `gh run view <run>` lists with their file and line: the ci-results skill reads those first.
#
# Exits 0 whatever the results say; the test step's own exit status fails the job.
set -euo pipefail

title=${1:?usage: ui-test-summary.sh <title> <bundle.xcresult>...}
shift

annotate=${ANNOTATE:-0}
if [[ "$annotate" != 1 ]]; then
    echo "### $title"
    echo
fi
if [[ $# -eq 0 ]]; then
    echo "No result bundle: the tests didn't run (see the step's log)."
    exit 0
fi

for bundle in "$@"; do
    if [[ ! -d "$bundle" ]]; then
        echo "No result bundle at \`$bundle\`: the tests didn't run (see the step's log)."
        continue
    fi
    xcrun xcresulttool get test-results tests --path "$bundle" \
        | ANNOTATE="$annotate" python3 -I -c '
import json, os, sys

data = json.load(sys.stdin)
repo = os.environ.get("GITHUB_WORKSPACE") or os.getcwd()
failed, flaky, passed = [], [], 0

def messages(node):
    """Failure messages under a node, with where they happened, repo-relative."""
    found = []
    for child in node.get("children", []):
        if child.get("nodeType") == "Failure Message":
            loc = child.get("sourceLocation") or {}
            path = loc.get("filePath", "")
            if path.startswith(repo + "/"):
                path = path[len(repo) + 1:]
            line = loc.get("lineNumber")
            where = f"{path}:{line}" if path else "unknown location"
            # The first line says what failed; XCTest can follow it with the whole element list.
            text = child.get("name", "").strip().split("\n")[0]
            found.append((where, text[:300] + ("…" if len(text) > 300 else "")))
        else:
            found.extend(messages(child))
    return found

def walk(node):
    global passed
    if node.get("nodeType") == "Test Case":
        name = node.get("nodeIdentifier", node.get("name", "?")).removesuffix("()")
        result = node.get("result")
        notes = messages(node)
        if result == "Failed":
            failed.append((name, notes))
        elif result in ("Passed", "Mixed") and notes:
            flaky.append((name, notes))
        elif result == "Passed":
            passed += 1
        return
    for child in node.get("children", []):
        walk(child)

for node in data.get("testNodes", []):
    walk(node)

if os.environ.get("ANNOTATE") == "1":
    def escape(text):
        return text.replace("%", "%25").replace("\r", "%0D").replace("\n", "%0A")
    def annotation(kind, name, where, text):
        path, _, line = where.rpartition(":")
        place = f" file={path},line={line}," if path and line.isdigit() else " "
        print(f"::{kind}{place}title={escape(name)}::{escape(text)}")
    for name, notes in failed:
        for where, text in notes or [("unknown location", "no failure message recorded")]:
            annotation("error", name, where, text)
    for name, notes in flaky:
        annotation("warning", f"Flaky (passed on retry): {name}", *notes[0])
    sys.exit(0)

print(f"{passed + len(flaky)} passed, {len(failed)} failed, {len(flaky)} flaky (passed on retry).")
print()
if failed:
    print("**Failed**")
    print()
    for name, notes in failed:
        print(f"- `{name}`")
        for where, text in notes or [("unknown location", "no failure message recorded")]:
            print(f"  - `{where}`: {text}")
    print()
if flaky:
    print("**Flaky (passed on retry)**: give each a ticket rather than ignoring it.")
    print()
    for name, notes in flaky:
        where, text = notes[0]
        print(f"- `{name}`, first try failed at `{where}`: {text}")
    print()
'
done
