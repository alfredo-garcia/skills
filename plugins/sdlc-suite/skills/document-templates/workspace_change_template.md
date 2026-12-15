# Template: Workspace Change

> **What this is:** the spec of a change to the workspace itself (protocol §16): the root files, the workspace documents, `.github/`, `platform/`, `tools/`. It plays the role a PRD plays for a feature: the code gate allows workspace code only on the branch `<workspace_id>/<id>-<slug>` whose change document says `Status: Approved`.
>
> **Produced by:** the role that owns the zone (platform-engineer for CI and `platform/`, tech-lead for checks and standards, release-manager for release automation…), with the user's approval. **Path:** `<changes_root>/<id>_<slug>.md`, ID minted with `next_feature_id.sh <changes_root>`.
>
> A workspace PR is **not high-risk by itself** (protocol §8): it gets `risk:high`, and only the owner merges it, when it changes something on that list (CI write permissions, secrets, infrastructure…). Otherwise the session merges it (squash) once CI is green, the logs are read and the reviewer has no open findings. A change may also touch projects in the same PR (one PR per change).

---

## Structure

```markdown
# Workspace Change: [Title]

> Workspace: `<workspace_id>` · Change: `<workspace_id>/<id>`
> Owner role: platform-engineer / tech-lead / release-manager / ux-designer / product-manager
> ADR: `<docs_root>/architecture/adr/NNN_<slug>.md` (accepted YYYY-MM-DD) / n/a
> Issue: #n (label `ws`)
> Status: Draft / Approved (YYYY-MM-DD)

## 1. Why
The need, and which project or document asked for it.

## 2. Scope
Exactly what changes (files, zones). What does NOT change.

## 3. Zones touched
root files / docs / .github / platform / tools / … (protocol §16 zones and owners)

## 4. Projects affected
Which projects feel it and how (e.g. "every app: new required check"); `review needed` lines to set.

## 5. Verification
How we know it works (dry runs, a test PR, a fixture), and the checks that must stay green.

## 6. Rollback
How to undo it, and what happens to projects in flight meanwhile.

## 7. Open Questions
```
