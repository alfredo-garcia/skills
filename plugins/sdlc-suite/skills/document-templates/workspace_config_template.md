# Template: WORKSPACE.md (workspace configuration)

> **What this is:** the identity card and configuration of a **workspace**: a git repo that holds several projects (apps and shared pieces) under common rules (`project_context_protocol.md` §16). Saved as `WORKSPACE.md` at the **repo root**. It holds configuration only; the workspace's documents (strategy, technical baseline, UI baseline, platform, release policy) live under its `docs_root`.
>
> **Created by:** Workspace Init (protocol §16), offered by `product-manager`. Edited afterwards only with the user's approval.
>
> **Parsing rules:** the same as `SDLC.md`: one `- key: value` per line, comments after ` #`, paths relative to the repo root, never absolute or with `..`.
>
> **Inheritance:** projects inherit every key marked *(inherited)* when their `SDLC.md` leaves it out.

---

## Structure

```markdown
# WORKSPACE — [Workspace Name]

> Configuration read by the SDLC skills for every project in this repo, and for workspace
> sessions (opened at the root, in .github/, platform/, tools/ or the workspace docs).

## Workspace
- workspace_id: ws                   # prefix of workspace branches and change ids: ws/<id>-<slug>
- name: My Workspace
- docs_language: es                  # (inherited) language of every document's prose
- rigor: production                  # (inherited) default rigor; a project may raise it, never lower it without the user's explicit choice
- base_branch: main
- code_gate: enforce                 # (inherited) enforce | warn | off (only the user sets off)

## Paths
- docs_root: docs                    # workspace documents (strategy/, architecture/, design/, platform/, release/)
- changes_root: docs/changes         # workspace changes: <id>_<slug>.md (workspace_change_template.md)
- apps_root: apps                    # where type: app projects live
- shared_root: shared                # where type: shared projects live, one folder per domain
- shared_prefix: shared-             # project_id prefix of shared projects (folder shared/identity → project_id shared-identity); empty = none
- workspace_areas: .github, platform, tools   # zones of the root owned by the workspace (the root files and docs_root always are)

## Phase 0 (workspace)
- strategy: pending                  # W.1 product-manager Mode W
- tech_baseline: pending             # W.2 tech-lead Mode A-W (after W.1 and the first app's vision)
- ui_baseline: pending               # W.3 ux-designer Mode 0-W (n/a if no project has a UI surface)
- platform_common: pending           # W.4 platform-engineer Mode A-W
- release_policy: pending            # W.5 release-manager Mode A-W

## Versioning (protocol §10)
- shared_support_window: 6m          # support of the previous major (N-1): security and critical fixes
- pin_max_duration: 6m               # a pin's review date is at most this far ahead

## CI (protocol §8)
- ci_mode: hybrid                    # per_task | hybrid | feature_only — one line to switch; the workflows read it
- ci_nightly: off                    # off | on (full run every night; usually on once the platform is in production)

## Work tracking
- work_tracker: github               # (inherited)
- github_repo: origin
- decision_label: needs-decision     # (inherited)
- decision_assignee: @me             # (inherited) assigned on every issue waiting for a decision; GitHub notifies natively
- board_url: none                    # (inherited) GitHub Projects v2 board of the whole repo (work_tracking_guide §5c):
                                     # https://github.com/orgs/<org>/projects/<n> or …/users/<user>/projects/<n>; none = no board
- board_status_field: Status         # (inherited) its single-select status field
- board_status_map: backlog=Backlog, planned=Todo, in_progress=In Progress, blocked=Blocked, in_review=In Review, done=Done   # (inherited) option per suite status
- board_project_field: none          # (inherited) optional single-select field naming the project, e.g. Proyecto
- board_project_map: none            # (inherited) kind label → option, e.g. app:recetas=Recetas, shared:identity=Identity, ws=Workspace
- board_auto_add: off                # (inherited) on = the board's auto-add workflow adds new issues; off = the skills add them
- board_token_env: none              # (inherited) NAME of an env var with a token that can write the board, if gh's can't
                                     # (needs the project scope). Never the token itself

## Decision mode
- technical_decisions: user          # (inherited) user | auto — auto ONLY on the user's own explicit request (protocol §14)

## Decision mode log
# Append-only. One line per change: - YYYY-MM-DD: <user|auto>, requested by <name>: "<reason>"

## Notes
- (optional free text)
```

## Root CLAUDE.md snippet (workspace)

Offered by Workspace Init for the repo's root `CLAUDE.md`. Each project's own `CLAUDE.md` (from `sdlc_config_template.md`) adds its project rules; Claude Code loads both.

```markdown
## Workspace sources of truth (SDLC)
- Workspace configuration: @WORKSPACE.md
- Strategy: docs/strategy/strategy.md
- Technical baseline (inherited by every project; [T1] rules are invariant): docs/architecture/tech_baseline.md
  plus docs/architecture/tech_baseline/<surface>.md for the surface you work on
- UI baseline: docs/design/ui_baseline.md · Platform: docs/platform/platform_common.md · Release policy: docs/release/release_policy.md

Rules:
- Every project folder with an SDLC.md is a project; work on one project per session, from its folder.
  Everything outside the projects belongs to the workspace (root files, docs/, .github/, platform/, tools/).
- One PR per change: a vertical change may touch the workspace and one or more projects in the same PR,
  with the label of every zone it touches (app:<id>, shared:<domain>, ws). Never split a change into chained PRs.
- Branches are named after the change's main zone: <project_id>/<id>-<slug> for features,
  <workspace_id>/<id>-<slug> for workspace changes.
- Only I merge PRs labeled risk:high: they change what the end user sees or does, money, personal data,
  authentication or security, secrets, infrastructure or the CI's write permissions, destructive data
  migrations, or a break for consumers, or I asked to review them. Every other PR (workspace PRs and changes
  to standards, checks or CI included) the session merges itself (squash) when CI is green, its logs are read
  (report-mode warnings included) and the <id>-pr-reviewer leaves no open findings.
- Merge base_branch in, never rebase or force push. A conflict only in the lockfile (or in it and package.json
  versions): take the base side, re-apply this branch's versions, regenerate the lockfile, run the hooks, tell me in one line.
- Dependency direction: apps → shared (domain) → shared (base). An app never imports from another app;
  never re-implement what a shared project offers.
- Shared projects are consumed at `latest` unless the app's SDLC.md pins a version (with reason and review date).
- Never add a technology outside the baseline: a project deviates per surface only through an ADR.
- Issues carry their kind label (app:<id>, shared:<domain> or ws). When an issue waits for my decision,
  label it with the decision label AND assign it to me.
- Keep the board in step with the documents: every checkpoint runs gh_board_sync.sh on the issues it touched
  (status, labels, "blocked by"). An approved Phase 0 step is closed by its PR, never by hand.
- Sessions map to issues (protocol §17): parent `Iniciativa #<n> · <title> — <goal>`, sub-sessions
  `#<n> <project_id>/<id> · <what> — <result>`; finished sub-sessions report to the parent and are archived;
  a parent never archives itself, but tells me clearly (✅) when all its work is done.
- Reports: ✅ done in 1-3 lines · ⏳ everything pending with its owner · 🔗 issues/PRs. Approvals in batches;
  a PR of documents I already approved needs no second approval.
```
