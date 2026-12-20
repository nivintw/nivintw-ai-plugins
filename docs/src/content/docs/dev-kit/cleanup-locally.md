---
title: dev-kit cleanup-locally
description: Reconciles your local clone with origin, removes merged worktrees and branches, and prunes orphaned ship state.
---

Reconcile the local clone with the remote after work merges — update the default branch,
prune merged worktrees, branches, and orphaned `ship` state — **without ever destroying
unmerged work**. When in doubt it keeps and reports rather than deletes.

## Usage

```text
/dev-kit:cleanup-locally                   # do it
/dev-kit:cleanup-locally -n                # dry run — print what would change, change nothing
/dev-kit:cleanup-locally --prune-remote    # also delete merged remote branches
```

Natural-language forms work too: *"clean up local branches"*, *"prune merged worktrees"*,
*"update main"*, *"tidy up after a merge"*.

## What it does

One script, one ordered pass:

1. **`git fetch --prune origin`** — refresh remote state; if the fetch fails the whole run
   aborts, so nothing is pruned against stale data.
2. **Update the default branch** — a dirty tree is stashed, unpushed commits are rebased
   forward onto `origin`, then the stash is popped back. A genuine conflict aborts that
   step with a warning; nothing is clobbered or silently dropped.
3. **Prune merged worktrees & orphaned ship state** — removes merged, clean worktrees under
   `.claude/worktrees/` (never the primary or current checkout), clears their external
   `ship-state.sh` directory, and prunes any orphaned ship state directories belonging to
   this repo whose worktree git dir no longer exists on disk.
4. **Prune merged branches** — deleted only when their commits are verified in the default
   branch, squash merges detected too. Unmerged branches are never deleted, even when
   their remote is gone.
5. **Report merged remote branches** on `origin`, one line each — or delete them with
   `--prune-remote` (dry-run honoured).

## When to reach for it

`ship` runs it automatically at the start of a run and again after you report a merge —
but it stands alone any time local branches or worktrees have drifted from the remote.
Lead with the dry run (`-n`) when the state is unfamiliar, then re-run for real.

:::note[Kept means kept for a reason]
If it held back something you wanted gone, that item is unmerged, dirty, or checked out
somewhere. The output says *why* it was kept — resolve that rather than forcing the delete
blindly.
:::

## Related

- [`ship`](../ship/) — calls this at the start of every run and again post-merge.
- [`land`](../land/) — finishes its merge-and-cleanup loop with this reconciliation.
