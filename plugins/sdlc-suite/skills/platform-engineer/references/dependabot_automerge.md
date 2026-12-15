# Dependabot: weekly groups and safe auto-merge

Dependency updates must not become a stream of PRs the owner approves one by one. `platform-engineer` sets this up in Mode A (project) or Mode A-W (workspace, one config at the repo root), adapted to the package ecosystems of the repo. The examples use npm; repeat the `updates` entry per ecosystem and directory.

## 1. Groups (`.github/dependabot.yml`)

Weekly, four kinds of PR:

| Group | What | Merge |
|---|---|---|
| `coupled` | any dependency whose update drags other changes in its PR (e.g. `@playwright/test` with its Docker image in CI) | the session, after completing the companion change in the same PR; never auto-merged |
| `dev-dependencies` | patches and minors of devDependencies | **auto-merge** (§2) |
| `prod-dependencies` | patches and minors of dependencies | the session (squash), like any other PR: CI green, logs read, reviewer without open findings |
| majors | each major on its own PR (not grouped) | the session; `risk:high` only if it breaks consumers or touches §8's list |

Dependabot puts a dependency in the **first** group that matches, so `coupled` goes first.

```yaml
version: 2
updates:
  - package-ecosystem: npm
    directory: "/"
    schedule:
      interval: weekly
    open-pull-requests-limit: 10
    groups:
      coupled:                      # updates that need a companion change in the same PR
        patterns: ["@playwright/test"]
      dev-dependencies:
        dependency-type: development
        update-types: [minor, patch]
      prod-dependencies:
        dependency-type: production
        update-types: [minor, patch]
    # majors match no group: one PR each
```

## 2. Auto-merge of `dev-dependencies` (`.github/workflows/dependabot-automerge.yml`)

Repos without branch protection (private repos on GitHub's free plan) have no native auto-merge, so a `workflow_run` workflow merges when the CI run finishes. It merges only when **all** of these hold:

1. the CI run concluded `success`, **report-mode warnings included**: every job succeeded and no job left `warning` or `failure` annotations (report-mode checks must emit their findings as `::warning::` annotations for this to see them);
2. the PR's author is `dependabot[bot]` and its branch is a `dev-dependencies` group branch;
3. the branch contains the base branch (nothing behind);
4. the commit that went green is the PR's **latest** head commit (`--match-head-commit`).

It **never checks out the PR's code**: it only reads metadata through the API, so nothing from the PR runs with write permissions. Introducing or changing this workflow is `risk:high` (it gives the CI write permissions, protocol §8): the owner merges that PR.

```yaml
name: dependabot-automerge
on:
  workflow_run:
    workflows: ["CI"]               # the name of the repo's CI workflow
    types: [completed]
permissions:
  contents: write
  pull-requests: write
  checks: read
  actions: read
jobs:
  merge:
    if: >-
      github.event.workflow_run.conclusion == 'success' &&
      github.event.workflow_run.event == 'pull_request' &&
      github.event.workflow_run.actor.login == 'dependabot[bot]'
    runs-on: ubuntu-latest
    steps:
      - name: Merge the dev-dependencies group when every condition holds
        env:
          GH_TOKEN: ${{ secrets.GITHUB_TOKEN }}
          REPO: ${{ github.repository }}
          RUN_ID: ${{ github.event.workflow_run.id }}
          HEAD_SHA: ${{ github.event.workflow_run.head_sha }}
          HEAD_BRANCH: ${{ github.event.workflow_run.head_branch }}
          BASE: main                # base_branch
        run: |
          set -euo pipefail
          case "$HEAD_BRANCH" in dependabot/*dev-dependencies*) ;; *) echo "not the dev-dependencies group"; exit 0 ;; esac
          pr=$(gh pr list --repo "$REPO" --head "$HEAD_BRANCH" --state open --json number,headRefOid,author --jq '.[0]')
          [ -n "$pr" ] || { echo "no open PR"; exit 0; }
          num=$(jq -r .number <<<"$pr")
          [ "$(jq -r .author.login <<<"$pr")" = "app/dependabot" ] || { echo "author is not dependabot"; exit 0; }
          [ "$(jq -r .headRefOid <<<"$pr")" = "$HEAD_SHA" ] || { echo "green commit is not the latest"; exit 0; }
          behind=$(gh api "repos/$REPO/compare/$BASE...$HEAD_SHA" --jq .behind_by)
          [ "$behind" = "0" ] || { echo "branch does not contain $BASE"; exit 0; }
          bad=0
          for j in $(gh api "repos/$REPO/actions/runs/$RUN_ID/jobs" --paginate --jq '.jobs[] | "\(.id):\(.conclusion)"'); do
            id=${j%%:*}; concl=${j#*:}
            [ "$concl" = "success" ] || { echo "job $id: $concl"; bad=1; }
            n=$(gh api "repos/$REPO/check-runs/$id/annotations" --jq '[.[] | select(.annotation_level=="warning" or .annotation_level=="failure")] | length')
            [ "$n" = "0" ] || { echo "job $id: $n warning(s) in report mode"; bad=1; }
          done
          [ "$bad" -eq 0 ] || { echo "not merging: CI not clean"; exit 0; }
          gh pr merge "$num" --repo "$REPO" --squash --match-head-commit "$HEAD_SHA"
```

When it doesn't merge, it says why in its log and exits cleanly; the PR stays for the session's normal flow (protocol §8). With branch protection available, native auto-merge with required checks is an alternative, but the four conditions above still apply.

## 3. Lockfile conflicts

A Dependabot PR (or any branch) whose only conflicts are in the lockfile, or in it and `package.json` version lines, is resolved by the session without asking (protocol §15): take the base side, re-apply the branch's versions, regenerate the lockfile, let the hooks run, one line in the report. Merge the base branch in; never rebase or force push. For a Dependabot PR, `@dependabot recreate` is the alternative when the session isn't working on it.
