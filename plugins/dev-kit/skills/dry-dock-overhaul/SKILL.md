---
name: dry-dock-overhaul
description: >-
  Use when the user asks for a "dry dock overhaul", to "audit the whole repo", "deep audit
  this codebase", or wants an exhaustive, occasional health check of an entire repository
  rather than a diff. Reads and judges every tracked source file, discovers and runs whatever
  "10,000-foot" communication/UX questions matter for this repo (docs-site UX, test
  architecture, naming, and the like), and orchestrates `review-pr` (Mode C), `generate-docs`,
  and `pre-public-hardening` alongside those net-new dimensions. Produces one ephemeral,
  severity-ranked report — nothing it newly finds is auto-applied (`generate-docs`'s native
  writes excepted). Always human-triggered. The most expensive skill in this kit by design —
  reach for it rarely, and on purpose.
---

# dry-dock-overhaul

Haul the whole repo out of the water and inspect every plank. This skill runs an exhaustive,
occasional, always-human-triggered audit of an entire repository: every tracked source file
is genuinely read and judged by some agent, not sampled — `.gitignore`-excluded and untracked
paths (generated, vendored, and binary artifacts) are out of scope — plus a "10,000-foot"
pass that asks whether the repo *communicates* well (docs-site UX, test architecture,
terminology consistency), discovered fresh for whatever this repo actually is. On top of that
net-new coverage, it orchestrates `review-pr` (Mode C), `generate-docs`, and
`pre-public-hardening` so one run produces a single, severity-ranked report spanning
correctness, security, hygiene, code justification, test architecture, and communication.
Never called automatically by another skill.

## What this is not

- **Not a PR review.** Diff review is `review-pr`'s job; this skill judges the whole repo as
  it stands today and delegates to `review-pr` Mode C as one pass.
- **Not a docs refresh.** Reconciling docs against code is `generate-docs`'s native job; this
  skill adds an independent second opinion on docs-site *UX* on top of it.
- **Not a tracker.** Every new dimension is report-only and ephemeral (never committed). A
  human who wants a finding tracked files it via `handle-task-tracking`.

## Core philosophy

- **Repo-agnostic, always.** Classify whatever repo you're pointed at in Phase 0.
- **Exhaustive coverage is non-negotiable.** Every tracked file gets read and judged by some
  agent (`.gitignore`-excluded and untracked paths are the only exclusion). Cost discipline
  means routing mechanical inventory to a fast/local tier — never sampling or skipping files.
- **Report-only for every new dimension.** Code justification, test-suite architecture, and
  holistic communication are findings-only; the human triages every one. `generate-docs`
  writing its own fixes to the worktree is its established native behavior, preserved as-is.
- **Compose, don't reimplement.** Always run `review-pr` Mode C, `generate-docs`, and
  `pre-public-hardening` in full in Phase 4.
- **Discovery over enumeration for the 10,000-foot pass.** Propose holistic lenses at run
  time from what the repo actually contains, not from a fixed checklist.
- **Ephemeral by design.** Print the report; never commit it. Track chosen items via
  `handle-task-tracking`.

## Phase 0 — Classify & scope

Confirm the session is inside a git repository (`git rev-parse --git-dir`); if not, stop
immediately and report that cwd isn't inside a git repo.

Resolve scope: the repo root by default, or a human-supplied subtree/plugin path argument
(e.g. `plugins/castify/`). Classify the repo's kind using `generate-docs`'s Stage 0
sentinel-file classification ([`../generate-docs/SKILL.md`](../generate-docs/SKILL.md)):
plugin marketplace/collection, Copier template, library/CLI, or generic.

Detect up front: which test framework(s) exist (if any) and whether a docs site exists. Both
seed Phase 3 discovery — no docs site simply yields no docs-UX lens, and no tests at all is a
candidate finding rather than an error.

## Phase 1 — Inventory (cheap/local tier)

Build the **unit map** along the repo's natural seam from Phase 0's classification (one unit
per plugin, per top-level package, or a language-appropriate directory heuristic). Only
tracked files are in scope.

For each unit, gather its file list, rough size, and cheap mechanical candidate detection
(zero inbound references, obvious dead exports, TODO/FIXME density) via prompt-driven
grep/reference-analysis routed to a fast or local model. **Batch multiple units per agent
here** (do not spin up one agent per unit — save per-unit granularity for Phase 2).

Output is **candidates, not findings** — dynamic loading or convention-based discovery causes
false positives that Phase 2 confirms or dismisses with full context. **Phase 1 runs to
completion before Phase 2 or Phase 3 starts**, because both need the whole unit map.

## Phase 2 — Deep-dive per unit (pipelined, mid/top tier)

Dispatch **one agent per unit** to read **every file in its unit** and report exceptions
only: unjustified, dead, or redundant code; unclear structure; colocated-test redundancy;
code/comment/docstring clarity (scoped strictly to that unit); and a confirm-or-dismiss
verdict for every Phase 1 candidate in that unit. Silence is the expected outcome for a
healthy unit. Units run pipelined relative to each other once Phase 1 completes.

## Phase 3 — 10,000-foot discovery, then holistic passes (parallel with Phase 2)

Starts immediately after Phase 1 (in parallel with Phase 2). Ask **"what whole-repo-level
questions actually matter for this specific repo?"** from Phase 0's classification and Phase
1's unit map — never a fixed checklist. Examples of holistic lenses: whole-test-suite
structure and cross-unit DRYness, an independent second opinion on docs-site UX, repo-wide
naming/terminology consistency, or CLI flag/config surface consistency. See
[`reference/lens-examples.md`](reference/lens-examples.md) strictly as inspiration, not a
checklist. Each discovered lens becomes its own concurrent agent.

**Discovery must be as ambitious as Phase 5's validation is rigorous.** Reach for
**identity-level and unknown-unknown** findings ("this repo wants a different docs-site
format", "a cross-cutting design tension", "the test suite is over-built") — a rigorous
validator sitting atop timid discovery misses the biggest wins.

**Loop-until-dry, not single-pass.** Keep spawning discovery/lens rounds until **K
consecutive rounds surface nothing new** (K≈2), deduping each round against prior findings
and bounding by the run's agent budget. Log how many rounds ran and what the last productive
round added.

## Phase 4 — Existing sub-passes (parallel, fully independent)

Always run all three whole-repo-capable skills — **`review-pr` (Mode C)**,
**`generate-docs`**, and **`pre-public-hardening`** — with no toggle to skip any. Prefer
dispatching them as **concurrent background subagents** (falling back to sequential execution
only where concurrent dispatch isn't available).

When Phase 0 narrows scope to a subtree, narrow `review-pr` Mode C to that subtree.
**`generate-docs` and `pre-public-hardening` are never narrowed** — both are whole-repo by
definition (whole-against-whole docs reconciliation; whole-history secret/license posture),
and `generate-docs` writes its fixes directly to the worktree.

## Phase 5 — Adversarial validation & adjudication (before Synthesis)

Every finding from Phases 2 and 3 passes an independent adversarial check before reaching
Synthesis (Phase 4 sub-passes validate internally):

- **Independent adversarial validator per finding:** Spawn a *fresh* validator (not the
  author) tasked with **refuting** the finding — reproducing the claim or exposing a false
  positive.
- **Steelman gate before any cut:** Argue the finding's strongest form before cutting it;
  only cut when the steelman still fails.
- **Severity-scaled two-validator escalation:** One validator suffices for `minor`/`nit`; a
  **`blocker` or `major`** finding requires a *second independent* validator and survives
  only if both agree it is real.
- **Re-adjudicate & record:** Confirmed findings proceed to Synthesis (at adjusted severity
  if warranted); refuted ones go into the **"raised but cut" ledger** with who raised them
  and why they were cut — never silently dropped.

Run validators concurrently, and let surviving findings trigger adjacent Phase 3 discovery
until the surviving set stabilizes.

## Phase 6 — Synthesis

Runs at the **main-conversation level** once **both** the Phases 0–3 workflow and all three
Phase 4 sub-skills complete and every Phase 2/3 finding clears Phase 5.

1. Mechanically roll up Phase 2's per-unit results at the end of the workflow script, then
   merge with Phase 3 lens findings and Phase 4's three reports.
2. Deduplicate overlap across dimensions and map every finding onto `review-pr`'s shared
   **blocker → major → minor → nit** scale (`generate-docs`'s applied diffs are called out
   separately as already resolved, not ranked).
3. Run the shared **completeness critic** ([`../../reference/completeness-critic.md`](../../reference/completeness-critic.md))
   as the final check (*what's missing — a lens not run, a file not read, an identity-level
   question not asked, an unvalidated finding?*). Feed closeable gaps back into Phase 3;
   record open gaps in a **"known blind spots" footer** alongside the **"raised but cut"
   ledger**.

## Execution model, resilience, and dry runs

Run from a **top-level session** (not inside a subagent) inside an **isolated git worktree**
(because `generate-docs` mutates the working tree), keeping an uncommitted progress file
under the git dir to survive compaction. Reconcile returned units/lenses against Phase 1/3 to
surface any failed agent as an explicit **coverage gap**. For first runs on a repo, start
with a subtree-scoped dry run — and be upfront that `generate-docs` and `pre-public-hardening`
still run at full whole-repo cost. Full orchestration, report-skeleton, data-flow, and
error-handling details: [`reference/execution-and-resilience.md`](reference/execution-and-resilience.md).
