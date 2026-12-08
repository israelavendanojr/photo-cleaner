---
name: ci-results
description: Use after opening PRs, before saying a PR or a stack is done, and whenever asked to "check CI", "why is my PR red", "are the checks green", "fix the stack" or "fix CI on my PRs". Finds the PRs and their checks, reads the UI job summaries first, tells real failures from flakes, fixes a real failure on the PR that broke it, carries the fix up a stack by merging (never rebasing), and reports what's still red.
argument-hint: "[PR numbers or branch names; default: your open PRs]"
---

# Read CI results and fix the PR that broke

CI is described in `docs/ci.md`: a `test` job (build and unit tests), `ui-plan` (picks the UI tests), `ui-build`, up to four `ui-shard (n)` jobs (one retry per failed test) and a `lint` job that only warns. Every PR gets CI whatever its base, so each PR in a stack has its own checks.

A PR runs only the UI tests its change affects, often none. **Skipped `ui-build` and `ui-shard` jobs are normal**: `ui-plan` picked `none`. Its job summary (on the run's page, or `gh run view <id> --job <ui-plan job-id> --log`, under "Plan the UI tests") says the mode (`full`, `affected` or `none`), why, and which tests each shard runs. The full suite runs nightly on main, and on a PR only when the owner adds the `run-ui-tests` label; don't add it yourself.

## 1. Find the PRs and their checks

- Given PR numbers or branches, use those. Otherwise list your open PRs: `gh pr list --author @me --state open --json number,headRefName,baseRefName,title`.
- Work out the stack from `baseRefName`: a PR whose base is another PR's head branch sits above it. Handle the stack bottom first.
- For each PR: `gh pr checks <n>`. Pending checks: say so and come back later (a run with the full UI suite takes about 25 minutes; one with few or no UI tests is quicker); don't wait in a loop. Green: nothing to do. `lint` never fails a PR; mention its warnings only if asked.

## 2. Read the failure, cheapest first

1. **The annotations and summary.** Each `ui-shard` turns its results into annotations: an error per failed test, at its `file:line` with the message, and a warning per flaky test (failed, then passed on its retry). Get the run ID from `gh pr checks <n>` (each link ends in `/runs/<id>/job/<job-id>`); `gh run view <id>` lists the jobs and then every annotation. The same results, as Markdown, are the shard's job summary on the run's page, and the "Summary" step's log: `gh run view <id> --job <job-id> --log | grep -A40 'UI tests, shard'`.
2. **The failed step's log**, only if the summary doesn't say enough (a build error, a shard that didn't start): `gh run view <id> --log-failed | tail -200`.
3. **The `.xcresult`**, only for a UI failure you can't explain from the message: `gh run download <id> -n ui-shard-<n>-xcresult -D build/ci/<id>`, then `xcrun xcresulttool get test-results tests --path build/ci/<id>/<bundle>.xcresult` for details, or `xcrun xcresulttool export attachments --path … --output-path build/ci/<id>/att --only-failures` for screenshots and the UI hierarchy at the failure.

## 3. Real failure or flake?

- **Flaky:** listed under "Flaky (passed on retry)", or a failure that passes when rerun alone locally (`make test-ui ONLY=Class/testMethod`, twice). Also check the known-flake list in `docs/ci.md`. A flake gets a Linear ticket, **after asking the owner**, not a code change on the PR. Note it in the report.
- **Real:** fails on its retry in CI and again when rerun alone locally. Before blaming the PR, check whether its base fails the same way (rerun the test on the base branch, or look at the base's own CI). A failure the base already has belongs to the PR that introduced it.

## 4. Fix it on that PR's branch

- Use the PR's own worktree if one exists (`git worktree list`), otherwise `git switch <branch>` in a clean tree. Never fix a lower PR's failure on a higher branch.
- Rerun the failing tests with `make test-ui ONLY=…` (or `make test-unit` for a unit failure), fix, and rerun until they pass. Then `make verify`, plus `make test-ui-affected` if the fix touched views.
- Commit with the branch's issue key (`bug(scope): … [JUN-NN]`) and `git push`. Never force-push: it's denied in this repo.

## 5. Carry the fix up the stack by merging

Rebasing a stack needs force pushes, which are denied. So for each branch above the fixed one, bottom to top:

```sh
git switch <branch above>          # or work in its worktree
git merge --no-edit <fixed branch>
# resolve conflicts if any, run the affected tests, then:
git push
```

Each push starts CI again on that PR. Go back to step 1 for the PRs that changed.

## 6. Report

For each PR: its number and title, its checks (green / red / pending), what failed, what you changed (commit and branch), and what's still red and why. List flakes separately with the ticket you'd suggest. Don't merge anything, and don't change Linear statuses.
