# Continuity state machine and worktree lifecycle

Deep-dive rules for Phase 0's `progress.md` / `state` contract and Phase 2's isolated
worktree mechanics across harnesses (Claude Code and Antigravity).

## Per-worktree continuity files via `ship-state.sh`

Manage both continuity files through [`scripts/ship-state.sh`](../scripts/ship-state.sh),
which stores per-worktree state under
**`/tmp/dev-kit-ship-$(id -u)/<sha256-of-canonical-gitdir>/`** (root `chmod 700`, verified
owned by the current user and non-symlink):

- **Uncommittable and sandbox-writable:** Outside the working tree and outside `.git/`, so
  state files never trip `git status` or linters, need no `.gitignore` entry, and never
  trigger `.git/` permission prompts on Claude Code or Antigravity. Literal `/tmp` (not
  `$TMPDIR`, which Antigravity scopes per sandbox, and not `$HOME/.local/state`, which
  Antigravity blocks) ensures the writer and the Stop hook always resolve the exact same
  directory.
- **1:1 per-worktree isolation:** Keying off the canonicalized `git rev-parse
  --absolute-git-dir` gives the primary checkout and every linked worktree
  (`.git/worktrees/<name>`) its own directory, so parallel agent sessions in separate
  worktrees of the same repo never collide.
- **Single CLI prefix:** Resolve `<ship-state>` to
  `"${CLAUDE_PLUGIN_ROOT}/skills/ship/scripts/ship-state.sh"` on Claude Code or the
  `scripts/ship-state.sh` sibling of `SKILL.md` on Antigravity:
  - `ship-state.sh set-state <token> [--cwd <path>]` / `get-state [--cwd <path>]`
  - `ship-state.sh write-progress [--cwd <path>] [--file <src>]` / `read-progress [--cwd <path>]`
  - `ship-state.sh path <name> [--cwd <path>] [--init]` (for auxiliary run artifacts such as
    `generate-docs`'s Stage 5 report)
  - `ship-state.sh clear [--cwd <path>]` / `prune [--dry-run] [--repo <git-common-dir>]`

Files managed inside each `<hash>/` directory:

- **`progress.md`** — durable resume point (plan, decisions made, what's done, and what's
  next), updated at every phase boundary. At long phase boundaries, advise the user when
  it's a good moment to compact context (`/compact`) — after compaction, re-read via
  `ship-state.sh read-progress` to resume losslessly.
- **`state`** — a one-line state token read by the dev-kit **Stop hook**
  (`hooks/ship-continue.sh`, wired for both Claude Code via `hooks/hooks.json` and
  Antigravity via root `hooks.json`) to prevent yielding mid-run after a delegated sub-skill
  hands back:
  - **`phase-*`** (e.g. `phase-3-implement`, `phase-6-review`) — while a phase is actively
    executing. Bump it at each phase boundary alongside `progress.md`. Set active tokens
    **only inside the worktree** (Phase 2 onward) so they are torn down with the worktree and
    never orphaned in the primary checkout.
  - **`gate:plan-signoff`** — while parked awaiting user sign-off in Phase 1 (the only `state`
    the primary checkout ever holds before the worktree exists).
  - **`waiting:*`** (`waiting:ci`, `waiting:copilot`, `waiting:agents`) — while parked on a
    harness-tracked async job that will automatically re-invoke the session when it finishes.
    Re-arm `phase-*` when it wakes you. **Never set `waiting:*` in place of continuing after
    a sub-skill hand-back** (e.g. a simplify or review return is an action to take *now*, not
    an async wait).
  - **`done`** — once the change is handed off (Phase 8) or merged and cleaned up (`land`).
- **`gitdir`** — canonical git dir path written automatically by `ship-state.sh` so
  `cleanup-locally` and `ship-state.sh prune` can detect and remove orphaned state dirs
  without touching live parallel worktrees.

The Stop hook blocks/continues **only** when `state` starts with `phase-`; every other value
(`gate:*`, `waiting:*`, `done`, blank, stale, or typo) falls through to allow. That
default-allow is deliberate so it never traps a human gate, never nags during a real async
wait, and fails safe on a stale file. Continuing past a hand-back is still your discipline;
the hook is only a safety net.

## Isolated worktree mechanics (Phase 2)

Work inside a **dedicated git worktree** on a fresh feature branch — never on `main` or the
user's primary checkout. This keeps the user's primary checkout clean and lets parallel
file-mutating subagents run in isolated worktrees without clobbering each other.

### Creating the worktree

- **Claude Code:** Use the native **`EnterWorktree({ name: "<type>/<short-name>" })`** tool
  (not a bare `git worktree add`). Account for its specifics:
  - **CWD switch:** It moves the session into the new worktree, so `ship-state.sh` switches
    to *that worktree's own hashed state dir*. Re-establish `progress.md` and `state` there
    right after entering, and arm the first `phase-*` token (e.g. `phase-2-worktree`) here.
  - **Branch naming:** It typically sanitizes/prefixes the branch (e.g. `worktree-...`).
    Never assume the branch name — read it with `git branch --show-current` and key the PR
    off that.
  - **Base ref:** Governed by `worktree.baseRef` (`fresh` → `origin/<default-branch>` by
    default, `head` → local `HEAD`). If the work depends on unpushed local commits, push them
    first or confirm the base includes them.
  - **No nesting:** If already inside a worktree, `EnterWorktree` errors — continue in the
    current worktree, or `ExitWorktree` first and re-enter.
- **Antigravity / other harnesses (no `EnterWorktree` tool):** Create a linked worktree
  explicitly on a fresh branch off the updated default branch (e.g.
  `git worktree add -b <type>/<short-name> <worktree-path> <default-branch>`), run all
  commands inside `<worktree-path>`, and pass `--cwd <worktree-path>` to `ship-state.sh`
  (or run from inside `<worktree-path>`) when writing `progress.md` and `state`.
  (If already running inside a harness-managed isolated workspace/branch, verify you are on a
  feature branch rather than `main` and use that checkout directly.)

### Lifecycle and teardown

- **Survives hand-off:** Leave the worktree in place at hand-off (Phase 8). Review feedback
  may require follow-up commits in the same worktree; confirm everything is committed and
  pushed before stopping.
- **Post-merge teardown:** Exit back to the primary checkout first (in Claude Code,
  `ExitWorktree({ action: "keep" })` — never `action: "remove"` before the default branch is
  refreshed, or squash-merged commits look unmerged), then run the **`cleanup-locally`**
  skill from the primary checkout. Removing the worktree clears its external `ship-state.sh`
  directory and prunes any orphaned ship state for the repo.
- **Abort before hand-off:** Only remove an unmerged worktree (e.g. Claude Code
  `ExitWorktree({ action: "remove", discard_changes: true })` or `git worktree remove`) once
  you've confirmed nothing in it is worth keeping, and clear its state (`ship-state.sh clear`
  or `ship-state.sh prune`).
- **Optional companion (Claude Code):** The `worktree-guard` plugin blocks accidental writes
  to the primary checkout while inside `.claude/worktrees/<name>/`, while leaving `/tmp`
  (where `ship-state.sh` writes) and the worktree's own git dir allowed. Ship does not depend
  on it.
