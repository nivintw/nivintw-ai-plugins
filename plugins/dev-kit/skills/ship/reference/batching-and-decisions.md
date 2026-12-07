# Batching, up-front `land`, and decision logging

Deep-dive rules for Phase 1's up-front `land` carve-out, multi-item batching, and Phase 8's
mandatory decision log. `SKILL.md` points here whenever a run batches multiple items or runs
with `land` granted up front.

## Up-front `land` sign-off carve-out

**When the ask itself already says "ship and land it," "land these," or similar** — not bare
`ship` — that grant satisfies Phase 1's plan sign-off and every design/approach choice made
while executing it.

- Still write the concrete plan + checklist into the progress file (and the batch-grouping
  proposal, if this is a batch), but do not block on sign-off: skip past `gate:plan-signoff`
  and proceed straight to Phase 2.
- Treat every decision that would otherwise need a check-in the same way for the rest of the
  run — pick the reasonable default, log it (see *Decisions made without asking* below), and
  keep going, including when a delegated sub-flow would normally surface its own approach
  question (e.g. a plan-execution choice) — decide it yourself and log it rather than passing
  the question along.
- **Boundary of the carve-out:** It is scoped to *how* to build the agreed plan, never to
  *whether* the plan itself still fits. It does **not** relax destructive/irreversible actions
  (force-push, hard resets, deletions), and it does **not** relax *Confirm scope before you
  build it* or *if real scope turns out much larger than the ask, stop and check in*.
  Discovering the ask is actually bigger, or conflicts with itself in a way no default
  resolves, is not a design choice to log and proceed past; it is genuinely blocked — stop
  and ask.

## Batching multiple items into minimal PRs

When the request names more than one discrete item (several issue numbers, "these five," "the
batch"), auto-detect it as a batch — no special phrasing needed beyond that, and independent
of whether `land` was granted.

Whether one PR vs. several is the right split is a **release/repo-topology question, not a
merge-authority question** — decide it the same way either way:

1. Check the repo's release/version tooling and merge convention first. For example, per-item
   Conventional Commits + rebase-merge already let release-please attribute version bumps
   correctly across multiple package paths inside one PR, so combining rarely costs anything
   real there; a repo with a single-package release process, a different release tool, or
   squash-only merges may genuinely lose something by combining — weigh that before
   defaulting.
2. Default to **one PR for the whole batch** when that weighing comes out clean.
3. Split out a piece only for a concrete **risk-isolation** reason — a change unusually large,
   risky, or hard to revert relative to the rest of the batch — never for mere topical
   variety, and never because `land` was or wasn't granted.

`land` governs one thing only: whether ship drives the resulting PR(s) to merge, never
whether they're batched together in the first place:

- A bare `ship` batch (no `land`) can still land on one combined PR when the criteria above
  call for it — propose the grouping, including any split and why, as part of the Phase 1
  plan and get sign-off on it like any other plan decision, rather than silently defaulting
  to one PR per item.
- A `land`-granted batch of unrelated items can just as validly land on several separate PRs
  when the criteria call for that: log the grouping choice, including any split and why,
  under `## Decisions made without asking` in **each** resulting PR's body and mirror it onto
  **every tracking issue involved**, not just one.

## Decisions made without asking (under `land`)

When `land` is in effect (granted up front or invoked later), the PR body gets a **required,
fixed section: `## Decisions made without asking`.** This is the retrieval point — a
brand-new session, days later, must be able to answer "what did you decide and why" from the
PR (or the tracking issue) alone, with no dependency on this conversation.

Rules:

- **Always present**, even when there was nothing to decide — write `"None — every choice
  matched the plan already discussed"` rather than omitting the heading. Its absence must
  never be ambiguous between "nothing happened" and "forgot to document."
- **Built up incrementally** as decisions happen during the run (checkpoint commits already
  touch the PR description in-flight) — not authored once at hand-off from memory.
- **One bullet per decision**: what was decided, why (including any rejected alternative),
  and what's worth double-checking.
- **Mirrored on the tracking issue** — each decision gets a `Decision:`-prefixed bullet in an
  issue comment so it is greppable via `gh issue view <N> --json comments` without reading
  full history. Multiple decisions from the same checkpoint can share one comment (several
  `Decision:` bullets in it) rather than one API round-trip each.
- **Multi-issue batches:** When a PR closes more than one tracking issue, post batch-level
  decisions (the grouping choice, what got split out) on **every** issue the PR closes, not
  just one — any single issue must independently satisfy the retrieval guarantee.
- **Pre-existing PRs:** On a standalone `land #N` attaching to a PR without a
  `## Decisions made without asking` section, **create it** rather than assuming it exists.
