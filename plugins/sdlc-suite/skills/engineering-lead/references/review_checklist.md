# Independent Review Checklist

The reviewer reads the PR diff and description, the task row in the implementation plan, and the referenced specs. It never trusts the author's summary as evidence.

## Scope
- The PR does one task; size within budget (or the reason is in the plan).
- No unrelated changes, no drive-by refactors outside the task.

## Requirements
- Every FR/AC the task claims is actually implemented, as the PRD states it (including negative paths and third-party failure behavior).
- No behavior beyond the PRD (scope creep) and no silent deviation.

## UX (if UI)
- Matches the UX Flow: components used are the ones it lists (registry names, or the announced `Tmp` ones), every state is handled, conditional rendering as specified.
- No new component that wasn't announced.

## Tests
- The task's tests exist, are tagged with the feature and AC IDs, and pass.
- No test deleted, skipped, or weakened (assertions removed, timeouts inflated, expectations loosened) compared with the approved test plan.
- New logic has tests at the right level.
- When CI has run: its job logs show no report-mode failures behind a green check (`continue-on-error` steps, warnings or errors in non-blocking checks, skipped or quarantined tests, steps that didn't run), protocol §8b.2. A finding is a blocker unless the Enforcement Map accepts it in report mode with a date.

## Standards
- The review-only rules from tech_standards §17 (Enforcement Map), one by one.
- Definition of Done (§15): observability added (logs/metrics/traces per the standards), analytics events, flags, migrations safe.
- **Quick actions catalog:** if the PR introduces a command a human runs by hand (start something, a maintenance task, a new script, a new package script meant to be run by hand), its action is added to the quick actions catalog (`tools/quick/actions.sh`; in a monorepo, the workspace's one) in the same PR, with `--needs`/`--cmd`/`--confirm` where they apply, and `quick --check` passes. Missing action: should-fix. A repo without `tools/quick/` yet: a nit pointing to `platform-engineer`.
- No dependency outside the approved lists; no secrets.

## Compatibility & safety
- Works with the oldest supported client versions (API additive or versioned).
- Migrations are backward-compatible with the running code.
- Behind a flag if the slice isn't user-ready.

## Workspace & versioning (protocol §10, §16)
- One PR per change: every zone the PR touches is listed in the spec (PRD "Zones touched" or the workspace change document) and carries its label; `check_pr_scope.sh` passes. The change isn't split into chained PRs. Migrating a consumer is only technical (a user-visible change for a consumer must pin it and open an issue instead).
- No T1 rule of the workspace baseline is broken; a T2 deviation exists only with an accepted ADR in the project.
- Dependency direction respected (apps → shared domain → shared base; no app imports another app); nothing re-implements what a shared project offers; UI components use lower atomic levels and tokens only.
- Shared projects: the declared `Bump:` matches the public surface diff; a major carries its migration guide and the contract's `Current version` and §6 are updated.
- No commit made with `--no-verify`; local hooks evidence present.
- Red-tests manifest (`<features_root>/<id>_red_tests.json`, protocol §8): it only **grows** in the tests' commit (new tests only, paths from the repo root, `feature` = `<project_id>/<id>`) and only **shrinks** afterwards, each entry removed in the commit that makes its file green; it is **absent from the PR diff to `base_branch`** (blocker if present).

## High-risk changes (label `risk:high`; only the owner merges them)
A PR is high-risk if it changes any of:
- what the end user sees or does (product);
- money: payments, billing, amounts;
- personal data: collection, storage, sharing;
- authentication or security: sessions, authorization, permissions;
- secrets, infrastructure, or **the CI's write permissions** (a workflow that can push, merge or publish);
- **destructive** data migrations (anything that deletes or rewrites stored data);
- a **break for consumers**: deployed client versions, API, events, deep links, a shared project's contract (retiring an API version included);
- or the owner asked to review it.
**Not high-risk by themselves:** changes to technical standards, the Enforcement Map, checks or CI (other than write permissions), the reviewers' definitions, and workspace PRs in general. Say which item applies. When in doubt, flag it. **Exception:** a PR that only carries documents the user already approved (its body says `Approved by the user: <document> (date)`) inherits that approval and isn't flagged again (protocol §8b.6). A high-risk PR's description must start with the "Para aprobar" block (`work_tracking_guide.md` §9); missing or vague (no rollback, no evidence): should-fix.

## Output
Findings as blocker / should-fix / nit, each with file:line and the requirement, rule or plan item it refers to. Then the risk classification (normal / high, with the reason). "Approved" only with **no open findings** (each one fixed, or answered and closed by you on re-review): that is what lets the session merge (squash) once CI is green and its logs are read. A high-risk PR is "Approved, pending the owner's merge", never merged by the session.
