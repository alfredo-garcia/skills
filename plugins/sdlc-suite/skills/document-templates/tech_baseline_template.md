# Template: Workspace Technical Baseline

> **What this is:** the technical standard every project of a workspace inherits, live (protocol §16). It has the **same structure as `tech_standards_template.md`** (sections 1–17, with per-surface files from `tech_standards_surface_template.md`), with these differences:
>
> - Every rule carries its tier: `[T1]` invariant (only a workspace ADR changes it; no project may deviate) or `[T2]` default stack (a project may deviate per surface with its own ADR). A rule without a tier is a quality defect.
> - §2 Repository Structure describes the whole repo: `apps_root`, `shared_root` (one folder per domain, `shared_layer: domain | base`), `platform/` (reusable infrastructure modules), `tools/`, the root files, and the dependency direction `apps → shared (domain) → shared (base)`.
> - §17 Enforcement Map is the **workspace** map: the checks that run the same for every project (T1 and T2 families, project scope, dependency direction, banned re-implementations, UI kit hierarchy and tokens, breaking-change detection, duplication between apps as non-blocking). A project's own map only adds its T3 rules.
> - A **Consistency Register** (below) with the five layers for every cross-cutting concern.
> - The drivers come from the Strategy (W.1) and the kinds of products it describes; the baseline is validated against the first real app (`Validated against:` header line).
>
> **Produced by:** `tech-lead` Mode A-W (W.2). **Paths:** `<workspace docs_root>/architecture/tech_baseline.md`, `…/tech_baseline/<surface>.md`, `…/reference_architecture.md` (structure of `hl_architecture_template.md`, describing the reference architecture apps follow), ADRs in `…/architecture/adr/`.

---

## Header

```markdown
# Technical Baseline: [Workspace Name]

> Workspace: `<workspace_id>`
> Derived from: Strategy (approved YYYY-MM-DD)
> Validated against: `<project_id>` vision (approved YYYY-MM-DD)
> Surfaces covered: [backend, web, android, ios…]
> Status: Draft / Approved (YYYY-MM-DD)
```

## Consistency Register (mandatory)

One row per cross-cutting concern. A row with an empty layer blocks approval (protocol §16).

| Concern | Tier | 1. Defined (section) | 2. Implemented once (shared project, or "n/a: convention") | 3. Checked (§17 check, or review-only + reason) | 4. Reviewed (checklist item) | 5. Changed by |
|---|---|---|---|---|---|---|
| Logging | T1 | §5 | `shared-observability` logger | banned direct logger imports, PII lint | "does this log leak personal data?" | workspace ADR |
| … | | | | | | |

## Deviations (projects, generated)

Not written by hand: `workspace_registry.sh` lists every project's deviations from their
`tech_standards.md` "Deviations" table. Several projects deviating on the same surface means the
baseline must be reviewed (tech-lead Mode H).

## Project delta (what a project's tech_standards.md contains)

```markdown
# Tech Standards: [Project Name]

> Project: `<project_id>`
> Inherits: workspace tech_baseline (live) — approved YYYY-MM-DD
> Status: Draft / Approved (YYYY-MM-DD)

## Deviations (T2 only, each with an accepted ADR)
| Surface | Baseline rule (T2) | ADR | What is lost | What is kept |
|---|---|---|---|---|

## 1.–17. (same numbering as the baseline)
Each section either says "Inherited (baseline §N)" or adds this project's T3 rules.
```
