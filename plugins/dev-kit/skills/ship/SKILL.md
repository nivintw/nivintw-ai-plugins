---
name: ship
description: >-
  Use when the user asks to "ship this", "ship a change/feature/fix", "take this to a PR",
  "open a PR for this", or "run the full dev workflow" — any change worth a planned, reviewed
  PR. Drives idea → review-ready PR through a disciplined workflow: plan + sign-off, an
  isolated worktree, token-conscious implementation (fans out subagents/workflows, delegates
  mechanical work to cheaper tiers), then simplification, docs, and review. Stops at hand-off
  and never merges unless `land` is granted.
---

# ship

The orchestrator for shipping a change well. Run the phases **in order**. The throughline:
keep the human in control at the ends (plan sign-off, and the merge decision) and do
rigorous, token-aware work in the middle. **By default ship never merges** — it hands off a
review-ready PR. The one exception is the explicit **`land`** verb (see *Land the PR*), where
you authorize ship to drive the PR all the way to merged; absent that, ship always stops at
hand-off. Granting `land` up front also folds Phase 1's plan sign-off into that same grant —
the human still controls both ends, just via one decision instead of two.

## Start of run — reconcile local state (`cleanup-locally`)

Before anything else, confirm the session is inside a git repository (`git rev-parse
--git-dir`); if not, stop immediately and report that the cwd isn't inside a git repo (name
the path) rather than proceeding — every step below assumes a repo.

Run the **`cleanup-locally`** skill from the primary checkout. It fetches, brings the default
branch up to date (stashing/rebasing any local work forward, never clobbering), and prunes
merged branches and worktrees so Phase 2 branches off a *current* base and leftovers don't
pile up. It is conservative (keeps anything unmerged, dirty, or checked out). If it isn't
installed, note the gap and continue.

Also **reconcile the tracker** for the issue(s) this run is about — `handle-task-tracking`'s
reconcile pass, kept cheap and scoped to the issues in play — so a stale `status:blocked` or
`status:in-*` is corrected before the run starts.

## Phase 0 — Continuity setup (do this first, maintain throughout)

Maintain two per-worktree continuity files via the shared **`ship-state.sh`** helper
([`scripts/ship-state.sh`](scripts/ship-state.sh), resolved from `${CLAUDE_PLUGIN_ROOT}/skills/ship/scripts/ship-state.sh`
on Claude Code or the directory containing this `SKILL.md` on Antigravity). State lives
under **`/tmp/dev-kit-ship-$(id -u)/<sha256-of-canonical-gitdir>/`** — uncommittable by
construction, sandbox-writable on both Claude Code and Antigravity without `.git/` prompts,
and strictly isolated 1:1 per worktree so parallel agent sessions in the same repo never
collide:

- **`progress.md`** (`ship-state.sh write-progress` / `read-progress`) — the plan, decisions
  made, what's done, and what's next, updated at **every phase boundary**. Re-read it after
  context compaction to resume losslessly; advise the user at long phase boundaries when
  it's a good moment to compact context.
- **`state`** (`ship-state.sh set-state <token>` / `get-state`) — a one-line token read by
  the dev-kit **Stop hook** (`hooks/ship-continue.sh`) to prevent yielding mid-run after a
  delegated sub-skill hands back:
  - `phase-*` (e.g. `phase-3-implement`, `phase-6-review`) — active phase, set **only inside
    the worktree** (Phase 2 onward) and bumped at every boundary.
  - `gate:plan-signoff` — parked awaiting plan sign-off in Phase 1.
  - `waiting:*` (`waiting:ci`, `waiting:copilot`, `waiting:agents`) — parked **only** while a
    harness-tracked async job that will automatically re-invoke you is running. Never set
    `waiting:*` in place of acting on a sub-skill hand-back.
  - `done` — handed off (Phase 8) or merged and cleaned up (`land`).

The hook blocks/continues **only** on `phase-*`; every other value falls through to allow.
Because entering a worktree in Phase 2 switches the resolved git dir to the worktree's own
git dir, re-establish `progress.md` and `state` there via `ship-state.sh` right after
entering. Full continuity and worktree rules:
[`reference/continuity-and-worktrees.md`](reference/continuity-and-worktrees.md).

## Phase 1 — Plan (the plan itself is never skipped; the sign-off is conditional)

Never skip writing the plan. Understand the ask, then **fan out read-only research subagents**
(e.g. Claude Code `Explore`, Antigravity `research`) to map relevant code, patterns, and prior
art so the main context stays lean. Write a concrete plan + checklist into `progress.md`:
what changes, which files, the approach, risks, and how it'll be verified. **Get the user's
sign-off on the plan before implementing** — unless `land` was already granted up front.
Surface genuine decisions now (don't bury them).

- **Up-front `land` carve-out & multi-item batches:** When the ask already grants `land`
  ("ship and land it", "land these"), still write the plan into `progress.md`, skip
  `gate:plan-signoff`, decide reasonable execution defaults, and log every decision under
  `## Decisions made without asking` (Phase 8) + on the tracking issue(s). When the ask names
  multiple items, auto-detect a batch and decide one PR vs. several by release/repo topology
  (defaulting to one PR unless risk isolation calls for a split). Read
  [`reference/batching-and-decisions.md`](reference/batching-and-decisions.md) before
  proceeding whenever `land` is granted up front or the run batches multiple items.
- **Confirm scope before you build it.** Separate what the user describes as requirements
  from the work to do now, and match the change to the request's *true* breadth — neither
  over-building a small ask nor silently downgrading a broad one (an audit, docs refresh, or
  "make this right"). Leave files as editable scaffolding when the user says they'll wire
  them up themselves. When unsure, ask rather than assume; up-front `land` never relaxes
  destructive actions or major scope surprises.

Delegate task tracking to the **`handle-task-tracking`** skill — find or open the GitHub
issue that tracks this work, record its number in `progress.md`, and capture key plan
decisions on the issue. Before yielding for sign-off, set `state` to `gate:plan-signoff`.

## Phase 2 — Worktree + branch (always)

Work inside a **dedicated git worktree** on a fresh feature branch — never on `main` or the
primary checkout.

- Use your harness's native worktree primitive when available (e.g. Claude Code
  `EnterWorktree({ name: "<type>/<short-name>" })`); otherwise create a linked worktree with
  `git worktree add -b <type>/<short-name> <path> <default-branch>` (or use an already
  isolated feature-branch workspace).
- Right after entering, confirm the real branch name (`git branch --show-current`),
  re-establish `progress.md` and `state` for the worktree via `ship-state.sh` (pass
  `--cwd <worktree-path>` when running commands from outside it), and arm your first active
  `phase-*` token (e.g. `phase-2-worktree`).
- Never nest worktrees; leave the worktree in place at hand-off (teardown happens
  post-merge). See [`reference/continuity-and-worktrees.md`](reference/continuity-and-worktrees.md)
  for base-ref checks, abort teardown, and Claude Code's optional `worktree-guard` companion.

## Phase 3 — Implement (fan out; delegate by cost)

Do the work. Be **thorough but token-conscious** — route each chunk to the cheapest tier that
fits, judged by *stakes × verification-cost × reasoning-depth* (not file count):

- **Cheapest / mechanical** — grep/inventory, renames, file moves, formatting, boilerplate,
  repetitive edits, running the gate, regenerating docs. Use a fast/lightweight tier or
  shell out to a local model (Ollama) when available — detect, route, verify, and log per
  [`reference/local-model-offload.md`](reference/local-model-offload.md); degrade silently
  when absent.
- **Mid** — contained, well-specified work: focused implementation, writing tests, scoped
  refactor, or a codegen script with a clear spec.
- **Top** — hard reasoning, design, cross-cutting changes, adversarial verification, and
  **synthesis**.

Workflow orchestration (parallel subagent fan-out / pipeline scripts, e.g. Antigravity
`run_workflow` or Claude Code `/workflows`) is orthogonal to tiers: reach for it whenever
independent chunks decompose cleanly.

Two rules keep delegation honest:

- **Delegate the work down, keep the judgment up.** Final synthesis — what's right, what's
  done, what to ship — stays with the driver.
- **Don't atomize.** Skip subagent round-trips for two-line edits; delegate chunks.

**Surface the routing** in one line for non-trivial chunks (where it went and why), and draw
on whatever relevant skills and agents the environment offers rather than a fixed list.

**Strip conversation-only comments.** Comments aimed only at this session ("no hardcoded key
as we discussed") are noise to future readers; write comments that stand on their own.

Update `progress.md`, make **checkpoint commits** as coherent pieces land, flip the tracking
issue to `status:in-progress` (via `handle-task-tracking`), and log notable decisions on it.

**Re-read the working tree at every phase boundary — the user may have edited it.** Check
both uncommitted edits (`git status`, `git diff HEAD`) **and** branch commits
(`git diff <base>...HEAD`, `git log <base>..HEAD`). Reconcile to the user's changes rather
than regenerating from your plan; when the user says *"take a look at what I did"*, their
files in the worktree are **authoritative** — build on top of them and never overwrite them.

## Phase 4 — Simplify (always)

Run a **simplification pass** on the change before review (invoke a simplify skill/command if
installed, e.g. `/simplify`, or perform a dedicated reuse, simplification, efficiency, and
altitude pass directly). **A suppression is not a cleanup**: any newly added `# noqa`,
`# type: ignore`, broad ignore rule, or similar is a finding — justify it with a one-line
rationale or remove it and fix the underlying issue. Remove any leftover conversation-only
comments here too.

## Phase 5 — Docs (default; skip only if no docs site)

Run the **`generate-docs`** skill so docs never drift from the change. It reconciles the
whole docs set against the codebase and shapes the site to the repo kind; skip only if the
repo genuinely has no docs to maintain.

## Phase 6 — Review (always; breadth scaled to the diff)

Run the **`review-pr`** skill (Mode A — your own change). Review never skips, while its
**breadth scales to the diff's risk surface** (*stakes × verification-cost ×
reasoning-depth*, not file count):

- **Always:** `review-pr` runs with its core code-review pass (never run a separate redundant
  code review on top).
- **Security review:** always for any diff touching a security-sensitive surface (auth, input
  handling, secrets, network, deserialization, file/path, permissions) **or** any non-trivial
  code change. Skip only for docs-, prose-, or comment-only changes and cosmetic config.
- **Context-chosen adversarial pass:** for cross-cutting, higher-risk, or non-trivial logic
  changes; skip for docs-only and tiny localized edits.

Synthesize one prioritized report, apply must-fixes, re-run as needed, and flip the tracking
issue to `status:in-review` (via `handle-task-tracking`).

**`review-pr` and its sub-reviewers return *hand-backs*, not stopping points.** A detailed
review report looks like end-of-turn, so the pull is to yield — don't. Synthesize it and
continue straight to Phase 7. The Stop hook backstops this while `state` holds `phase-*`, but
the discipline is yours.

## Phase 7 — Local gate

Infer the repo's local checks from its config (`prek`/pre-commit, test runner, linters, type
checker) and run them — don't wait to be told. Fix what they flag and match the project's
quality bar.

## Phase 8 — Commit + PR (hand off, don't merge)

Commit in **Conventional Commit** style (matching the repo's history and attribution
conventions). Push the branch and open the PR **as a draft** (`gh pr create --draft` or
GitHub MCP) so no human reviews it prematurely. Explain the *why*, the verification done, and
any flagged trade-offs or decisions. Reference the tracking issue with `Closes #N` per
`handle-task-tracking`.

- **Under `land`:** Include and incrementally maintain the mandatory
  `## Decisions made without asking` section (and mirror `Decision:` bullets onto every
  closed tracking issue) per [`reference/batching-and-decisions.md`](reference/batching-and-decisions.md).

### Converge an automated review before handing off

> **This section and *Hand off* run unconditionally in every ship run, `land` or not.**
> `land` only changes what happens *after* hand-off (merge vs. stop). Don't pause to ask
> permission before flipping draft → ready (`gh pr ready`); only pause under `land` if a
> tool/permission gate explicitly blocks an action.

With the draft PR open, request an **automated Copilot review** (`request_copilot_review` via
GitHub MCP or REST — never `gh pr edit --add-reviewer copilot`, which is a silent no-op) and
iterate to convergence. Read [`reference/watch-and-review.md`](reference/watch-and-review.md)
before touching the API for the mechanism traps (`copilot-pull-request-reviewer[bot]` login
asymmetry, two-part reviews, REST vs. GraphQL), the three-state machine (unavailable /
pending / present-on-current-head), the background watch script
[`scripts/wait-for-copilot-review.sh`](scripts/wait-for-copilot-review.sh), and the bounded
convergence loop (resolve handled threads, re-request, cap at ~3 rounds).

### Hand off

Once the review has converged (or Copilot is confirmed unavailable), **mark the PR ready for
review** (`gh pr ready`), set `state` to `done`, and **hand off** — that flip from draft to
ready *is* the hand-off signal. Ship stops here by default; merging is the human's call
unless **`land`** was granted.

**Leave the worktree in place at hand-off.** Review feedback may require more commits in this
worktree; confirm everything is committed and pushed, and defer teardown to post-merge.

## Land the PR (on demand — the one path where ship merges)

`land` is an **explicit, opt-in** verb, never auto-chosen: ship runs it only when the user
asks ("land the PR", "land this", "land #N", "ship and land it") — either up front at ship
invocation, mid/after a ship run, or standalone on an existing PR. The "decide it, log it,
don't ask" logging rule applies in all cases (create `## Decisions made without asking` on
pre-existing PRs if absent).

The loop is idempotent: update branch with base → watch CI on current head (fix red checks,
bounded to ~3 rounds) → run the Phase 8 Copilot convergence loop → **rebase-merge**
(`gh pr merge --rebase`) → fall straight into Post-merge cleanup. Full procedure and wait
states (`waiting:ci` / `waiting:copilot`):
[`reference/pr-landing-driver.md`](reference/pr-landing-driver.md). This is **not** GitHub
auto-merge — ship holds the merge decision and merges only on green + converged.

## Post-merge — clean up (after the merge — `land`'s tail, or when the human reports it)

Once merged (either by `land` or when the human says "merged"):

1. Return to the primary checkout without deleting the worktree yet (in Claude Code,
   `ExitWorktree({ action: "keep" })` — never `action: "remove"` before refreshing the
   default branch, or squash-merged commits look unmerged).
2. From the primary checkout, run the **`cleanup-locally`** skill. It updates the default
   branch first, then removes the now-merged worktree (clearing its `ship-state.sh` state
   directory and pruning any orphaned ship state for this repo) and prunes the merged branch.
   If it keeps a worktree or branch, surface *why* — never force-delete.
3. Reconcile the tracking issue(s) via **`handle-task-tracking`**: verify the issue closed
   and clear any stale `status:in-*` label so `open-work` never misreads finished work as in
   flight.
4. **Release-gated merges only:** If the merged PR was a **release-please Release PR**
   (`chore(main): release …` / `chore(<pkg>): release …`), optionally watch for the async
   `<plugin>-v<version>` tag + GitHub Release per
   [`reference/release-watch.md`](reference/release-watch.md). Skip for normal feature/fix
   merges.

## Guardrails

- Plan sign-off (Phase 1) and merge are both the human's **unless** they explicitly grant
  **`land`** — that single grant covers both. By default merge happens *after* hand-off.
- **A delegated sub-skill's return is a hand-back, not a stop.** Synthesize output from
  simplification, docs, and review passes and continue to the next phase. By default the only
  stops are `gate:plan-signoff` and `done`; under up-front `land`, neither stops the run
  before merge + cleanup.
- Task state is GitHub's job — delegate it to **`handle-task-tracking`** across the entire
  lifecycle (Phase 1 open/link → Phase 3 `in-progress` → Phase 6 `in-review` → Phase 8
  `Closes #N` → post-merge close + clear `status:in-*`).
- If real scope turns out much larger than the ask, stop and check in rather than silently
  ballooning or downgrading the change.
- **The user's edits in the worktree are authoritative.** At each phase boundary, check both
  working tree and branch commits and reconcile to their edits rather than overwriting them.
- If an optional delegated skill or tool isn't installed or is denied, note the gap and
  continue — don't fail the whole ship over a missing optional step.
- Keep the worktree's `progress.md` and `state` current via `ship-state.sh` — `progress.md`
  is the compaction resume point and `state` is what the Stop hook reads.
