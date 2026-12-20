---
title: dev-kit fleet-ship
description: Cross-repo batch coordinator above ship — dependency-ordered, review-deduplicated multi-repo PRs.
---

The cross-repo layer above [`ship`](../ship/). Where `ship` batches multiple issues inside
**one** repository, `fleet-ship` coordinates a set of issues spanning **multiple**
repositories — per-repo worktrees and PRs, ordered upstream-before-downstream (including
release-gated Copier template adoptions), and reviewed without duplicating effort across
every downstream repo.

## Usage

```text
/dev-kit:fleet-ship <issues or cross-repo batch>
/dev-kit:fleet-ship <issues>, and land them
```

Natural-language forms work too: *"ship a batch across repos"*, *"coordinate a fleet ship"*,
*"land this template change and roll it out across the downstream repos"*.

## What it does

Coordinates per-repo `ship` runs while keeping one fleet-level plan:

1. **Inventory & dependency order** — map every issue to its repo, build the cross-repo
   dependency DAG (e.g. `copier-everything` template release before downstream `copier
   update` adoptions), and group issues per repo.
2. **One fleet-level plan sign-off** — present the full cross-repo order, per-repo PR plan,
   and optional `land` grant once up front (never re-asking per repo).
3. **Isolated per-repo execution** — run `ship` (and `land` when granted) in each repo's own
   worktree and PR in dependency order; wait for upstream merge and release tags before
   starting release-gated downstream adoptions.
4. **Deduplicated review** — review the upstream source change once in full; downstream
   adoption PRs review only the adoption diff and local reconciliation rather than
   re-reviewing identical logic in every repo.
5. **Sharded continuation state** — any cross-repo continuation marker is sharded strictly
   per arming-session token (never a hardcoded global constant) so concurrent sessions never
   clobber each other.

## When to reach for it

Reach for `fleet-ship` whenever one logical initiative spans more than one repository —
especially an upstream `copier-everything` or `repo-management` change followed by
downstream adoptions. For multiple issues inside a **single** repository, use
[`ship`](../ship/) directly (its Phase 1 auto-detects single-repo batches).

:::note[Human-in-the-loop boundaries stay intact]
`fleet-ship` lifts `ship`'s gates to the fleet level without lowering them. Without `land`,
it hands off each PR and surfaces the exact merge order for the human; under `land`, it
merges each repo in order only after green CI and converged review.
:::

## Related

- [`ship`](../ship/) — the per-repo orchestrator `fleet-ship` delegates each repository's
  worktree and PR to.
- [`land`](../land/) — drives each repo's PR to merged in dependency order when `land` is
  granted.
- [`template-reconcile`](../template-reconcile/) — verifies downstream template adoptions
  didn't silently drop template infrastructure.
- [`handle-task-tracking`](../handle-task-tracking/) — cross-repo issue tracking and
  dependency links (`Blocked by owner/repo#N`) that drive the fleet order.
