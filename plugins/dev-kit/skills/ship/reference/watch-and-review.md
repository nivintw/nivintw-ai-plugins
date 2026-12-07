# Watching CI and Copilot reviews — the shared mechanics

The one place ship and the `land` loop both describe **how to wait on an async signal** (CI
finishing, a Copilot review landing) and **how to request and read a Copilot review**. Phase 8
of `SKILL.md` and steps 2/4 of `pr-landing-driver.md` both point here so the mechanics can't
drift out of sync between the two call sites.

## Standing watcher-safety rules

These are generic harness rules — they hold for *any* `waiting:*` park, not just ship's.

1. **Silence ≠ success.** A watcher that greps only for the success marker stays silent through
   a crash, a cancellation, or a timeout — and a silent watcher reads as "still running,"
   stranding you forever. The filter must cover **every terminal state**, not just success:
   emit on failure/cancellation/timeout signatures too, so a dead watch wakes you with a verdict
   instead of never waking you at all.
2. **Wake ≠ verdict.** Being re-invoked is not proof the watched condition *succeeded* — the
   harness can resume the session because the watcher exited on *its own* error. On every wake,
   **re-read the live state** (checks on the current head, the reviews list) before acting; never
   treat "I was woken" as "CI went green."
3. **Never park with nothing watching.** A `waiting:*` token backed by no self-resuming watch is
   a bare stop — nothing resumes the loop. Only set `waiting:ci` / `waiting:copilot` once a watch
   that will re-invoke you is actually running.

## Wait-primitive decision table

Pick the primitive by the *shape* of what you're waiting on. The load-bearing finding: a
completing background **process** generates a harness resume event on its own; a timed wakeup
does not — it only advances when the runtime happens to re-invoke the session, so if the user
steps away it strands. (This is what stranded a merge-ready PR for hours — a `ScheduleWakeup`
was "a watch," but the wrong kind.)

| Waiting on | Correct primitive | Why |
|---|---|---|
| A single job reaching a terminal state (CI on a head SHA; a Copilot review landing) | **Backgrounded shell process** (Claude Code: `run_in_background: true`; Antigravity: `run_command` backgrounding) that blocks then exits | Its exit *is* a completion event — re-invokes the session across compaction and idle gaps, zero agent polling. `gh pr checks --watch` for CI; `scripts/wait-for-copilot-review.sh` for the review. |
| An indefinite/bounded *stream* of occurrences (each new matching log line) | **Streaming monitor** off a shell source | Fires per-occurrence; the filter must still cover every terminal state (rule 1). |
| Wall-clock / recurring / long-horizon low-frequency polling | **Scheduled cron** (Claude Code: `CronCreate`; Antigravity: `schedule`), self-deleting/bounded once it fires | For genuinely periodic checks, not for parking on one job. |

**Ruled out for `waiting:copilot` (and `waiting:ci`): timed wakeup timers (`ScheduleWakeup`),
manual re-polling of reviews, and a bare stop.** A timed wakeup is *not* a reliable resume
for a job — it does not observe the job's completion. Use the backgrounded process only.

## Watching CI on the head SHA

CI reports through **two** GitHub surfaces, and the merge gate reads the *published status*, not
the CI UI. Pin every read to the PR's current head SHA, and read **both** surfaces before
concluding green:

- **`get_check_runs`** (check-runs API) and **`get_status`** (the commit-status API) — a required
  context can be published on *either*. An **empty check-runs list is not "no CI"**: the required
  status may live on the commit-status surface, or a notification may have dropped. Treating
  empty as "no checks, proceed" is wrong.
- **A green run in the CI UI is not the same as the required status being published on the head
  SHA.** A dropped status notification can leave the required check unpublished even though the
  run itself went green — and the merge gate reads the published status. So a green-looking run
  is not sufficient; confirm the required context is *published green on the head SHA* on one of
  the two surfaces.
- On a **suspected dropped notification** (run went green in the UI but no published status
  appears), re-request / re-watch rather than treating the silence as terminal — and remember
  rule 1: a watch that only matched the success context would stay silent here.

## Requesting and reading a Copilot review — mechanism traps

The Phase 8 state machine ((a)/(b)/(c)) is about *what state the review is in*. These are the
**API-mechanism traps** that make requesting/detecting silently fail regardless of the state:

1. **Request with `request_copilot_review` — never `gh pr edit --add-reviewer copilot`.** The
   `--add-reviewer` GraphQL path **silently drops bot logins**: it returns success and adds
   nothing. Use the dedicated `request_copilot_review` (GitHub MCP or the REST request path).
2. **Author-login asymmetry.** Copilot appears in **`requested_reviewers`** under one login, but
   the posted **review** is authored by **`copilot-pull-request-reviewer[bot]`**. Code that
   matches "the same login" across the request surface and the review surface silently finds
   nothing. Match `requested_reviewers` to detect the *request*, and
   `copilot-pull-request-reviewer[bot]` to detect the *review* (this is exactly what
   `scripts/wait-for-copilot-review.sh` pins on).
3. **`reviewRequests` (GraphQL) omits the bot.** A naive "is Copilot a requested reviewer?" check
   via the GraphQL `reviewRequests` field misses it. Read `requested_reviewers` via REST instead.
4. **A review has two parts.** The **summary body** and the **inline comments** are separate —
   parse *both*, or you miss findings that live only in the inline thread.

## The Copilot-review watch

`scripts/wait-for-copilot-review.sh <owner/repo> <pr-number> [timeout-seconds]` is THE mechanism
for state (b) — the review-side parallel to `gh pr checks --watch` for CI. Run it as a
backgrounded shell command (Claude Code: `run_in_background: true`; Antigravity: `run_command`
backgrounding); it blocks until `copilot-pull-request-reviewer[bot]` has a review on
the **current head SHA**, then exits `READY`, or exits `TIMEOUT` when the bounded window elapses
(both terminal, both `exit(0)`, so it can never hang). Its completion re-invokes the session. On
re-invoke, re-read live state (rule 2): `READY` → parse and triage; `TIMEOUT` → treat Copilot as
unavailable and proceed (it's advisory; the bounded-window rule already permits landing).

## Copilot convergence state machine and loop

With the draft PR open, request an automated Copilot review (`request_copilot_review` via
GitHub MCP or REST) and resolve into one of three states using two signals — whether Copilot
is in the PR's **`requested_reviewers`** (PR-level) and whether a **review** exists *for the
current head SHA* — not merely "did a review show up yet":

- **(a) Copilot can't review this PR** — either the request to add Copilot as a reviewer is
  **rejected** (lapsed subscription or feature disabled), *or* it is accepted but **no review
  posts within the bounded window** (org policy, unsupported/oversized diff, bot error). Both
  count as unavailable. Surface it plainly — *"Copilot review isn't available — check your
  Copilot access for this repo"* — and **skip the loop**: don't poll for a review that won't
  arrive, and don't block hand-off (or, under `land`, the merge) on it.
- **(b) Copilot is a requested reviewer but hasn't posted on the current head yet** — the one
  state you wait in, **bounded**: run `scripts/wait-for-copilot-review.sh` as a backgrounded
  process and park as `waiting:copilot` only once it is running. If the window elapses with
  no review, fall through to (a).
- **(c) A review is present *on the current head*** — confirm the review's commit matches the
  current head SHA (a review on an earlier push is **stale**, not convergence), parse both
  summary body and inline comments, and proceed to triage.

**Never declare "unavailable" until you've checked `requested_reviewers` *and* confirmed no
review exists for the current head SHA with the bounded window elapsed.**

### Iteration loop

1. While parked in state (b), set `state` to `waiting:copilot` only once the background watch
   is actually running; re-arm `phase-*` when it wakes you.
2. Triage findings like any reviewer — apply real fixes, commit, and push to the same branch.
3. **Resolve each thread once handled** — reply with how it was addressed (the commit) or why
   it was declined, then mark the thread resolved (`resolveReviewThread`). Leaving handled
   threads open makes the next round and human review ambiguous.
4. **Re-request the review** so Copilot re-runs against the new head.
5. Repeat until it **converges** (approval, or only non-actionable nits/false positives
   remain). Bound the loop — after ~3 rounds with nothing substantive left, stop and
   summarize the residue for the human rather than chasing nits forever.
