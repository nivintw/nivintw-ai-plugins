# Execution model, components, data flow, and resilience

Detailed operational guidance for `dry-dock-overhaul`: orchestration across harnesses,
progress/report contracts, inter-phase data flow, failure handling, and staged dry runs.

## Execution model

**Two-level orchestration:** the top-level driver dispatches the three existing skills
(`review-pr` Mode C, `generate-docs`, `pre-public-hardening`) at the main-conversation level
— preferably as concurrent background subagents — while a dedicated workflow orchestration
script (Claude Code `Workflow` / Antigravity `run_workflow`) implements this skill's own
net-new phases (Phases 0–3) and returns its rolled-up structure when complete. The workflow
script and the three Phase 4 sub-skill dispatches are independent and run concurrently.
**Synthesis (Phase 6) always runs at the main-conversation level**, never inside the workflow
script, because it needs Phase 4's output.

**Top-level session requirement:** Workflow orchestration (`Workflow` with `resumeFromRunId`
in Claude Code, or `run_workflow` in Antigravity) is available to the main session — never
delegate this skill wholesale to a subagent that lacks nested workflow access.

**Worktree isolation:** Branch into a dedicated git worktree first (using your harness's
native worktree tool such as Claude Code `EnterWorktree`, or `git worktree add`), exactly
like `ship`, because `generate-docs` writes directly to the working tree. Afterward the human
reviews that diff and decides whether to keep it, discard it, or ship it as its own PR —
independently of how they triage the rest of the report.

## Components

- **No dedicated mechanical-detection script.** Unlike `generate-docs`'s validator, "find
  files with zero inbound references" varies by language and framework. Phase 1 is
  prompt-driven grep/reference-analysis on a fast or local tier, not a bespoke script.
- **Durable progress file** (uncommitted, under `"$(git rev-parse --git-dir)/"`): protects
  *this session* across context compaction (not brand-new session rediscovery). Record any
  workflow run handle (e.g. `resumeFromRunId`) and which Phase 4 sub-skills completed. If
  `generate-docs` is interrupted mid-write, simply re-invoke it — its whole-against-whole
  reconciliation is idempotent.
- **Report skeleton** (ephemeral — printed, never committed):
  1. Scope and tally header
  2. Severity-ranked findings across all phases with dimension labels (all cleared Phase 5
     validation)
  3. Explicit "already fixed by `generate-docs`" callout (unranked)
  4. Phase 5 **"raised but cut" ledger** (what was considered, dismissed, and why)
  5. **"Known blind spots" footer** from the completeness critic
  6. Closing verdict paragraph
- **Single shared severity scale:** reuse `review-pr`'s **blocker → major → minor → nit**
  scale across all sources:
  - `review-pr` and Phases 2/3 findings already use it natively.
  - `pre-public-hardening` checklist items map by whether they block going public (`blocker`)
    or are lower-stakes hygiene (`minor`/`nit`).
  - `generate-docs` applied changes carry no severity — list them as already-resolved.

## Data flow

- **Phase 0** outputs (repo kind, scope root, detected test frameworks, docs-site presence)
  seed every downstream phase.
- **Phase 1** produces the **unit map** + unconfirmed per-unit candidates.
- **Phase 2** consumes both, reading every file in each unit and rendering confirm/dismiss
  verdicts for that unit's candidates (must wait for Phase 1; units pipeline independently).
- **Phase 3** reads only Phase 0 + Phase 1 context to discover holistic lenses — never waits
  on Phase 2, so it runs fully in parallel with Phase 2.
- **Phase 4**'s three sub-passes are independent of Phases 0–3 and run concurrently.
- **Phase 5** validates every Phase 2/3 finding independently before Synthesis.
- **Phase 6** (Synthesis) is the sole consumer of the complete picture.

## Error handling & degradation

- **Not a git repository:** hard stop, matching `ship`.
- **Repo too large for exhaustive coverage within agent budget:** Workflow orchestration caps
  total agents per run (e.g. 1,000 in Claude Code `Workflow`, applying to Phases 0–3; Phase 4
  sub-skills manage their own budgets). Phase 1 batches multiple units per agent; Phase 2's
  one-agent-per-unit cost scales with repo size. If unit count risks the cap, surface it
  plainly and recommend scoping to a subtree via Phase 0's path argument rather than silently
  sampling. If a cap or error interrupts mid-run, mark interrupted phases as incomplete in the
  final report rather than presenting partial results as exhaustive.
- **A Phase 1, 2, or 3 agent fails, times out, or is denied:** Before Synthesis, reconcile
  returned units against Phase 1's unit map and returned lenses against Phase 3's dispatched
  lenses. Name every missing unit or lens in the final report as an explicit **coverage gap**
  — never silently drop it.
- **A sub-skill is unavailable, denied, or returns a tool failure instead of a report:**
  Verify each Phase 4 output has real content before Synthesis treats it as complete; note
  any gap in the report and continue with the rest.
- **No test framework or no docs site:** Valid inputs to Phase 3, not Phase 0 errors (no docs
  site → no docs-UX lens; no tests → potential finding).
- **`generate-docs` fails partway through writes:** Surface plainly in the final report so
  the human knows the working-tree diff may be incomplete.

## Verification / testing guidance

Treat a first run against any repo as a **staged dry run**: pass a single subtree (one
plugin, one package) via Phase 0's optional path argument to verify every phase and the
report skeleton before running a full whole-repo pass.

Be explicit with the human about cost: narrowing scopes **Phases 0–3 and `review-pr`
(Phase 4)**, but **`generate-docs` and `pre-public-hardening` always run at full whole-repo
scope**, so even a subtree dry run pays their full whole-repo cost.
