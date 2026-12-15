# Fitness Functions: Standards as Automated Checks (Mode E)

A fitness function is an automated check that fails when the code drifts from an architectural rule. In a large codebase written mostly by agents, rules that only live in prose erode one change at a time. Rules that a machine checks on every PR don't.

## Principles
1. **Automate what a machine can judge;** send the rest to the independent reviewer (engineering-lead Mode C) as review-only rules. Nothing is "enforced by memory".
2. **Highest drift risk first:** module boundaries, the API contract, forbidden dependencies, UI-kit usage, logging of personal data.
3. **Fast or it gets skipped:** PR checks fit in the CI time budget agreed with platform-engineer and qa-engineer; slow checks run nightly and report.
4. **Rules point to checks and checks point to rules:** every §17 row names its config path, and every config file references the rule (section) it enforces, in a comment.
5. **Use the stack's own tools,** chosen like any tool (one per purpose, ADR when there are real alternatives). The tool families below are examples to evaluate, not mandates.
6. **Start as warning, then block:** a new check runs in report mode until the existing violations are fixed or explicitly baselined, then it becomes blocking. A baseline is a tracked list with a deadline, never a permanent exemption.

## Catalog: rule families and typical checks

| Rule family | What the check verifies | Typical tool families (evaluate per stack) |
|---|---|---|
| Module boundaries & layering | Allowed imports between modules/layers; no cycles; domain doesn't import infrastructure | Dependency-rule tools (e.g. dependency-cruiser, import-linter, ArchUnit/Konsist, depguard, Swift package boundaries) |
| Approved dependencies only | Every third-party dependency is in the approved lists (core §1, surface §2); nothing on the "not allowed" list | A dependency allowlist check over manifests/lockfiles (often a small script) |
| API contract | No breaking change without a version/ADR; implementation matches the schema; clients generated from the schema are up to date | Schema diff tools (e.g. OpenAPI diff), schema validation in tests, "generated code is fresh" check |
| Coding conventions | Formatting, naming, forbidden constructs | The surface's formatter and linter, plus custom rules |
| Logging & privacy | No raw print/console logging; structured logger only; no known personal-data fields in log calls | Custom lint rules; log-schema tests |
| Observability | Required fields/propagation present (e.g. request ID middleware registered) | Tests or custom lint rules |
| UI kit & design tokens | Only kit components are used; no direct imports of the underlying library outside the kit; no hardcoded colors/spacing instead of tokens | Custom lint rules; stylelint-like token rules; registry ↔ code check |
| Security | No secrets in the repo; dependency vulnerabilities; risky APIs | Secret scanners, dependency audit, SAST |
| Performance budgets | Bundle/binary size, startup time, API latency on a benchmark | Size-limit-style checks, benchmark jobs (nightly) |
| Migrations | Backward-compatible with the running version (no drop/rename without the expand-contract steps) | Migration linting, review-only for complex cases |
| Tests & traceability | Every acceptance criterion of the feature has a tagged test; no `skip`/`only` left; no test removed without approval | A small script over test tags (with qa-engineer); lint rules for skip/only |
| Docs coherence | Each feature in the PR has an approved PRD; UI changes have a UX Flow or exemption | Checks wired in SDLC-04 (mechanical gates) |
| **Change scope** (workspace) | One PR per change: it may touch the workspace and several projects; every zone it touches carries its kind label; the branch names the main zone | `TEMPLATES/scripts/check_pr_scope.sh` as a required status check |
| **Dependency direction** (workspace) | `apps → shared (domain) → shared (base)`; no app imports another app; no shared piece imports an app; base never imports domain | The dependency-rule tool of each stack, configured from the registry (`shared_layer`) |
| **No re-implementation** (workspace) | Apps don't import the third-party SDKs a shared piece wraps (auth, payments, logging…) | Banned-import lint rules per shared capability; exceptions only by a deviation ADR |
| **UI kit hierarchy** (workspace) | A component imports only lower atomic levels (atom < molecule < organism < template); tokens only | Custom lint over the kit's folders + registry ↔ code check |
| **Breaking-change detection** (shared) | The public surface diff (package API, API contract) is not larger than the declared `Bump:` | API-extractor-like or type-surface diff for packages; schema diff for APIs |
| **Local hooks** (all) | Formatter, linter, types and affected unit tests run before every commit; `--no-verify` never used | Pre-commit hook manager of the stack; the reviewer flags `--no-verify` in history |
| **Duplication between apps** (workspace, non-blocking) | Repeated code across apps is reported as a "candidate for shared" on the feature PR | A copy-paste detector over `apps_root` |

## Mode E steps (summary; full flow in SKILL.md)
1. List every rule in core and surface standards; classify each as automatable / review-only / manual.
2. For automatable rules: propose the check (tool family, where it runs, blocking or not), highest drift risk first.
3. Write §17 (Enforcement Map), with "Activates with" per rule; approved with its technical group.
4. Implement only the `now` checks; every other check lands in the PR of the first feature that needs it. Never write a check for code that doesn't exist yet. Wire into CI with platform-engineer (report mode first for existing code).
5. Baseline existing violations (tracked, with a deadline), then switch to blocking.
6. Keep it alive: every ADR that changes a rule updates §17; code-health audits drift later.

## CI mode (protocol §8)

Where each check runs follows `ci_mode`: with `hybrid`, task PRs run the fast families only (formatting, lint, types, affected unit tests, local-hook evidence); the feature PR to the base branch runs every blocking family, the scope check, the consumers on `latest` when a shared project changes, and the CI review. With `feature_only`, task PRs run nothing in CI. Release branches run everything plus signed mobile builds. Keep every check runnable locally, so agents catch failures before CI.

## Rigor
- `personal`: formatter + linter + approved-dependency check, blocking on PR. Everything else is optional.
- `production`: every rule classified; the families in bold risk (boundaries, approved dependencies, API contract, logging & privacy, UI kit, security, tests & traceability) become active and blocking in the PR of the first feature that touches them ("Activates with"), never before the code exists.
