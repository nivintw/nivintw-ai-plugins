---
title: dev-kit ship
description: Orchestrates a change from idea to review-ready draft PR in an isolated worktree.
---

The orchestrator. Drives a change from idea to a review-ready **draft PR** — plan and
sign-off first, work isolated in a dedicated worktree, rigorous token-aware execution in the
middle, hand-off at the end. The human holds both ends; ship executes everything between.

## Usage

```text
/dev-kit:ship <the change>                 # idea → plan → sign-off → implement → review → draft PR
/dev-kit:ship <the change>, and land it    # one grant covers sign-off AND the merge
```

Natural-language forms work too: *"ship this fix"*, *"take this from idea to a PR"*, *"ship
and land it"*.

## What it does

One run, phases in order:

| Step | What happens |
| --- | --- |
| Start of run | `/dev-kit:cleanup-locally` — update the default branch, prune merged leftovers, and reconcile the tracking issues so the run branches off a current base. |
| Phase 0 — Continuity | Per-worktree `progress.md` + `state` managed via `ship-state.sh` under `/tmp/dev-kit-ship-<uid>/<sha256-of-gitdir>/` (uncommittable, sandbox-writable without `.git/` prompts, isolated across parallel worktrees); a Stop hook backstops against yielding mid-run. |
| Phase 1 — Plan | Fan out read-only research agents, write a concrete plan, open/link the tracking issue, then **stop for sign-off**. |
| Phase 2 — Worktree | Enter a dedicated git worktree onto a fresh branch — never `main`, never the primary checkout. |
| Phase 3 — Implement | Fan out subagents/workflows; route each chunk to the cheapest fitting model tier (including local Ollama offload where available); checkpoint commits. |
| Phase 4 — Simplify | Dedicated simplification pass before any review — and a suppression is a finding, not a cleanup. |
| Phase 5 — Docs | `/dev-kit:generate-docs` so docs never drift (skip only if the repo has no docs). |
| Phase 6 — Review | `/dev-kit:review-pr`, right-sized to the diff — code-review always; security + adversarial passes added by risk. Apply the must-fixes. |
| Phase 7 — Local gate | Infer the repo's checks (prek, tests, linters) and run them green. |
| Phase 8 — Commit + PR | Conventional-commit draft PR, converge an automated Copilot review, then flip to ready — that flip *is* the hand-off. |

By default ship **never merges** — it stops at a review-ready PR and the merge is the
human's call. The one exception is the explicit [`land`](../land/) verb, which drives the PR
through CI, review convergence, and a rebase-merge.

## When to reach for it

Reach for `ship` to start fresh work — any real change worth a planned, reviewed PR. It does
not resume an in-flight branch: an already-open PR is `land`'s job, a batch spanning
multiple repos is [`fleet-ship`](../fleet-ship/)'s job, and a trivial one-off commit or bare
"push this" doesn't need ship at all.

The human holds exactly two gates: **plan sign-off** (Phase 1) and the **hand-off** (Phase
8). *"Ship and land it"* collapses both into one up-front grant — ship then skips the
sign-off pause, decides-and-logs instead of asking (every call lands in the PR's *Decisions
made without asking* section), and carries the run through the merge.

:::note[Batching is a release question, not a `land` question]
Naming several discrete items auto-detects as a batch regardless of `land` — one PR vs.
several is decided by the repo's release/merge convention and risk-isolation, the same way
either way. `land` only governs whether ship drives the resulting PR(s) to merge: without
it, the grouping is proposed as part of the plan for sign-off; with it, the grouping is
logged as a decision — in each resulting PR if the batch splits into several, and mirrored
onto every tracking issue in the batch, not just the PR(s) themselves.
:::

## Related

- [`land`](../land/) — the explicit opt-in path where ship merges; standalone entry point to
  the `land` verb.
- [`fleet-ship`](../fleet-ship/) — the cross-repo layer above `ship` for multi-repo batches.
- [`review-pr`](../review-pr/) — the Phase 6 battery ship runs before opening the PR.
- [`cleanup-locally`](../cleanup-locally/) — bookends every run: start-of-run reconcile and
  post-merge teardown.
- [`handle-task-tracking`](../handle-task-tracking/) — the issue lifecycle ship delegates to
  at every phase (open, `in-progress`, `in-review`, verified closed).
