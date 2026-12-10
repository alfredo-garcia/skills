# Changelog — sdlc-suite

## 4.2.0 (2026-12-10)

The tracker keeps itself up to date: **GitHub Projects board, state labels and "blocked by" relations follow the documents.** Before, skills labeled and commented checkpoints but never moved the board nor mirrored the Phase 0 gates, so an initiative and its features could sit in Backlog while the work advanced.

- **`work_tracking_guide.md`:** new §5b, **one table "lifecycle moment → board status + labels + relations"**, applied by the skill that creates or closes the issue (initiative planned → in_progress with its first approved feature; feature in_progress, or blocked + `blocked` + "blocked by" the issue of the gate it waits for, both removed when it unblocks; Phase 0 steps backlog/planned → in_progress → in_review → done, the parent in_progress with its first child started and closed when every child is done or n/a; Phase 0 gate relations created with the children; pending decisions blocked on the board). New §5c **Board (GitHub Projects v2)**, binding when `board_url` is declared. Issues carry a hidden `sdlc-ref:` body line (§4) so scripts map them to their documents. The checkpoint (§6) gains a mandatory fourth step: board status updated.
- **Configuration:** `board_url`, `board_status_field`, `board_status_map`, `board_project_field`, `board_project_map`, `board_auto_add` and `board_token_env` (name of the env var with a token that can write the board) in `workspace_config_template.md` (inherited) and `sdlc_config_template.md`.
- **New script `scripts/gh_board_sync.sh`:** idempotent, dry run by default, `--apply` to change. Recalculates board status, project field, state labels, "blocked by" relations and the closing of Phase 0 steps from the documents (Phase 0 lines on the base branch and on other branches, feature definition and PRD headers, "Depends on", merged PRDs); lists what it can't decide. Every skill runs it at its checkpoint on the issues it touched (plus their parents); `tech-lead` Mode H runs it with `--all`. Offline tests in `tests/test_gh_board_sync.sh`.
- **Fixes:** an approved Phase 0 step is no longer closed by hand before the merge: it stays `in_review` and its PR closes it (`Closes #n`). Project Init inside a workspace hangs the project's Phase 0 from an open issue: the workspace's `[Phase 0]` while open, otherwise the umbrella `[Phase 0] Proyectos` (reused, reopened or created). product-manager Modes I and A update the parent initiative (status and checkpoint) whenever one of its features changes phase.
- **Feature definition template:** gains `> Status: Draft / Approved (YYYY-MM-DD)`.
- **Evals:** `product-manager/evals/tablero-iniciativa-shared` (promote an idea, create a shared project, approve its charter and a feature definition; expected board: initiative in_progress, feature blocked by 0.2, Phase 0 with its relations).

## 4.1.0 (2026-12-08)

Good practice: **quick actions catalog**, a terminal menu (`tools/quick/`) with the commands a human runs by hand, grouped by topic, kept up to date by every PR.

- **New reference files** in `document-templates`: `quick_actions_guide.md` (what it is, catalog format, the four topics infrastructure / Claude / tests & checks / manual tasks, the maintenance rule), `quick/quick` (the runner: numbered menu, `quick <id>`, `quick -l`, `quick --check`; bash 3.2, no sudo, per-worktree root) and `quick/actions_template.sh` (the catalog: `category` and `action <id> "<label>" '<command>' [--needs <path>] [--cmd <executable>] [--confirm]`). Format taken from the first workspace that adopted it (`ws/014`).
- **platform-engineer:** Mode A creates `tools/quick/` when it sets up a project's development environment; Mode A-W creates the **one** catalog of the whole workspace at the repo root (projects add their actions to it, never a catalog of their own). Platform Foundations §1 records local development and the catalog. Runbooks and new manual procedures point to `quick <id>`.
- **engineering-lead:** the Definition of Done of every task and the review checklist (used by `pr-reviewer` and the CI review) require that a PR introducing a command a human runs by hand adds its action to the catalog in the same PR (missing action: should-fix). `tech_standards_template.md` §15 carries the same item; `pr-reviewer` runs `quick --check`.
- **Every role (protocol §5):** before suggesting a manual command to the user, check the catalog; give `quick <id>` when it's there, otherwise propose adding it.
- **Monorepo scope:** `tools/quick/actions.sh` is the one workspace file a project's PR may touch (its own actions). `check_pr_scope.sh` and the `prd_gate.py` hook allow it on a project branch; the runner and the rest of `tools/` stay workspace changes.

## 4.0.0 (2026-12-04)

Monorepo workspaces (`WORKSPACE.md`): common strategy, a technical baseline every project inherits (T1/T2/T3), versioned shared pieces (`latest` by default, pins), one-PR-one-project scope, cross-project dependencies, ideas → initiatives. Earlier versions: see the git history.
