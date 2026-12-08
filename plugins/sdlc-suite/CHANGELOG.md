# Changelog — sdlc-suite

## 4.1.0 (2026-12-08)

Good practice: **quick actions catalog**, a terminal menu (`tools/quick/`) with the commands a human runs by hand, grouped by topic, kept up to date by every PR.

- **New reference files** in `document-templates`: `quick_actions_guide.md` (what it is, catalog format, the four topics infrastructure / Claude / tests & checks / manual tasks, the maintenance rule), `quick/quick` (the runner: numbered menu, `quick <id>`, `quick -l`, `quick --check`; bash 3.2, no sudo, per-worktree root) and `quick/actions_template.sh` (the catalog: `category` and `action <id> "<label>" '<command>' [--needs <path>] [--cmd <executable>] [--confirm]`). Format taken from the first workspace that adopted it (`ws/014`).
- **platform-engineer:** Mode A creates `tools/quick/` when it sets up a project's development environment; Mode A-W creates the **one** catalog of the whole workspace at the repo root (projects add their actions to it, never a catalog of their own). Platform Foundations §1 records local development and the catalog. Runbooks and new manual procedures point to `quick <id>`.
- **engineering-lead:** the Definition of Done of every task and the review checklist (used by `pr-reviewer` and the CI review) require that a PR introducing a command a human runs by hand adds its action to the catalog in the same PR (missing action: should-fix). `tech_standards_template.md` §15 carries the same item; `pr-reviewer` runs `quick --check`.
- **Every role (protocol §5):** before suggesting a manual command to the user, check the catalog; give `quick <id>` when it's there, otherwise propose adding it.
- **Monorepo scope:** `tools/quick/actions.sh` is the one workspace file a project's PR may touch (its own actions). `check_pr_scope.sh` and the `prd_gate.py` hook allow it on a project branch; the runner and the rest of `tools/` stay workspace changes.

## 4.0.0 (2026-12-04)

Monorepo workspaces (`WORKSPACE.md`): common strategy, a technical baseline every project inherits (T1/T2/T3), versioned shared pieces (`latest` by default, pins), one-PR-one-project scope, cross-project dependencies, ideas → initiatives. Earlier versions: see the git history.
