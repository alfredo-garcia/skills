# Template: Workspace Strategy

> **What this is:** the founding document of a workspace (protocol §16): the rules of the game common to every product built in it. It sits above each app's Product Vision: an app vision adds what is specific to that product and never contradicts the strategy without changing it first.
>
> **Produced by:** `product-manager` Mode W (W.1), with the same challenge discipline as a Product Vision. **Consumed by:** every app's vision (product-manager Mode 0), `tech-lead` Mode A-W (drivers of the technical baseline), `ux-designer` Mode 0-W, `platform-engineer` and `release-manager` Mode A-W.
>
> **Real instance path:** `<workspace docs_root>/strategy/strategy.md`. Status line in `WORKSPACE.md`: `strategy`.

---

## Structure

```markdown
# Strategy: [Workspace Name]

> Workspace: `<workspace_id>`
> Status: Draft / Approved (YYYY-MM-DD)

## 1. Purpose & Aspiration
Why this workspace exists and what it aims to be in 2–3 years (number of products, markets,
revenue or user orders of magnitude). Separate the aspiration from the realistic plan.

## 2. Entry & Exit of Products
- Entry: what an idea must show to become a new product (problem evidence, market, fit with the
  strategy, capacity to build and maintain it).
- Exit: observable signals and deadlines to freeze or close a product (e.g. "6 months after
  launch without X active users or Y revenue → freeze"). Decided in advance, not in the moment.

## 3. Common Product Principles
Rules every product follows (e.g. privacy by default, accessibility, i18n from day 1), and which
one wins when two conflict.

## 4. Business Models
Accepted ways to charge (subscription, transaction fee, in-app purchases…) and monetization
principles (store fees, web payments, pricing per market).

## 5. Markets & Expansion
Where products start, the expansion path, and what that implies (languages, currencies,
regulations, data residency).

## 6. Brand
How products relate to each other and to the workspace's name (independent brands, shared
umbrella brand…).

## 7. Reuse Philosophy
What is shared and how: the three tiers of the technical standard (T1 invariant / T2 default
stack, deviable per surface by ADR / T3 specific), shared pieces by domain built to survive a
deviation (services, tokens, contracts), versioning (`latest` by default, pins as the exception),
and the rule that a shared piece is born only when a named product needs it.

## 8. Quality Bar
What "done well" means for every product (rigor, tests first, independent review, standards
enforced by checks).

## 9. Development Model
Who builds and decides: what is delegated to agents, what the owner always approves (product,
money, accounts, high-risk changes), how decisions are batched, and `technical_decisions`.

## 10. Spending Principles
Budget per phase (exploration, MVP, growth, production), what is worth paying for and when
(e.g. CI speed, monitoring, paid tiers), and the cost-first defaults.

## 11. Founding Lessons (optional)
What past attempts taught and how this strategy prevents it from happening again.

## 12. Open Questions
```

## Quality bar before approval
- §2 and §10 have observable criteria (numbers, signals, deadlines), not adjectives.
- §5 names the first market and the expansion options.
- §7 is consistent with protocol §10 and §16 (no shared piece without a named consumer).
- No technology choices (those are `tech-lead`'s, in W.2); technology *constraints* are fine.
