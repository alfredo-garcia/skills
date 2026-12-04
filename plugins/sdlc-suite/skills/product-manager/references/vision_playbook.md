# Vision Playbook (Mode 0)

The question bank for building a Product Vision. Pick the questions that expose real gaps in what the user has said; don't run it as a form. Silence on a question you didn't ask isn't an answer, so never fill it in yourself.

## Problem
- What exactly hurts today, and for whom? Describe the last time it happened.
- How do they cope now (tool, spreadsheet, nothing)? Why isn't that good enough?
- If this product never existed, what would they lose?

## Persona
- Who is the *first* user, specifically? (If the answer is "everyone", push: who'd use it first and most?)
- Are you the user yourself? Fine, but say so; it's a different validation story.
- What would make this persona switch from their current alternative?

## MVP
- What do we need to *learn or prove* with the first version? (That's the hypothesis.)
- If you could only ship three capabilities, which ones, and would it still test the hypothesis?
- What are you most tempted to include that could wait? (Name 2-3 explicitly; they go to "out of scope".)
- What observable condition means "the MVP is done"? (Not a date: a state.)
- How will you know it worked: a metric, or a qualitative signal? What's the target?

## Constraints (feed tech-lead directly)
- Who builds this? Which languages and frameworks do they already know well?
- How much time per week? Any target date?
- Monthly budget for hosting and services? Are paid tools OK?
- Any legal or regulatory angle: personal data, payments, health, minors?
- Must it integrate with or run on something specific?

## Scale & quality (the main guard against over-architecture)
- Realistically, how many users at launch? In 12 months? (Order of magnitude is enough.)
- How often will they use it? Are there peaks?
- What data is stored? Is any of it sensitive? How long must it be kept?
- If it's down for an hour, is that annoying, costly, or unacceptable?
- Do you truly need offline use, real time, or multi-device sync, or would it just be nice?

## Product principles
- When two options conflict (speed vs. completeness, simplicity vs. flexibility), which wins by default?

## Quality bar before approval
- The hypothesis is testable and the MVP done-condition is observable.
- Every "MVP: yes" backlog item maps to the MVP in-scope list, and vice versa.
- Scale & quality has real numbers, or an explicit "unknown, assume small".
- Out of scope names the most tempting deferrals.
- No technology choices anywhere (those are tech-lead's job); technology *constraints* are fine in §9.

## Strategy (Mode W, workspace)
- What should this workspace be in 2–3 years? Separate the dream from the realistic plan (products, markets, revenue order of magnitude).
- What must an idea show before it becomes a new product? Who decides, with what evidence?
- When do you freeze or close a product? Name the signal and the deadline now, before any product exists.
- Which product principles hold for every product, and which wins when two conflict?
- How will products charge (subscription, fee per transaction, in-app)? Do store rules apply (in-app purchases for digital goods)?
- First market, expansion options, and what they imply (languages, currencies, privacy laws, invoicing).
- Brand: does each product stand alone, or under a common brand?
- Reuse: what must be identical everywhere (tier 1), what is a default a product may change (tier 2), what is each product's own? Shared pieces only for a named product's need.
- Who builds, who decides, what is always approved by you (product, money, accounts, high-risk changes)?
- Budget per phase; what are you willing to pay for, and when (CI speed, monitoring, paid tiers)?
- What went wrong in past attempts, and how should this setup prevent it?
