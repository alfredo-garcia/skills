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
- The PR touches only its project (or only the workspace); `check_pr_scope.sh` passes. A consumer migration changes consumers only as far as the migration needs, and only technically (a user-visible change for a consumer must pin it and open an issue instead).
- No T1 rule of the workspace baseline is broken; a T2 deviation exists only with an accepted ADR in the project.
- Dependency direction respected (apps → shared domain → shared base; no app imports another app); nothing re-implements what a shared project offers; UI components use lower atomic levels and tokens only.
- Shared projects: the declared `Bump:` matches the public surface diff; a major carries its migration guide and the contract's `Current version` and §6 are updated.
- No commit made with `--no-verify`; local hooks evidence present.

## High-risk changes (flag them; they need the user's explicit approval)
A PR is high-risk if it touches any of:
- data migrations or anything that deletes or rewrites stored data;
- authentication, sessions, authorization or permissions;
- payments, billing or money amounts;
- collection, storage or sharing of personal data;
- changes that break or could break deployed client versions (API, events, deep links);
- infrastructure, secrets, environment configuration;
- the standards, the Enforcement Map, CI configuration, the checks themselves, or the reviewers' definitions;
- **any workspace PR** (branch `<workspace_id>/<id>`: root files, `.github/`, `platform/`, `tools/`, workspace documents), except typo-only fixes in documents;
- a **consumer migration** (a shared project's PR that changes consumers, label `migration:consumers`);
- **retiring an API version** (always the user's approval, even with telemetry supporting it).
Say which item applies. When in doubt, flag it. **Exception:** a PR that only carries documents the user already approved (its body says `Approved by the user: <document> (date)`) inherits that approval and isn't flagged again (protocol §8b.6). A high-risk PR's description must start with the "Para aprobar" block (`work_tracking_guide.md` §9); missing or vague (no rollback, no evidence): should-fix.

## Output
Findings as blocker / should-fix / nit, each with file:line and the requirement, rule or plan item it refers to. Then the risk classification (normal / high, with the reason). "Approved" only with zero blockers. A high-risk PR is "Approved, pending the user's approval", never merged on the review alone.
