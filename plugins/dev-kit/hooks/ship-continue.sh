#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# ship-continue — a Stop hook for /dev-kit:ship. It keeps a ship run from yielding
# mid-flight after a delegated sub-skill (e.g. /security-review) hands back: when ship's
# per-run `state` file holds an explicit active-phase token (`phase-*`), it blocks the stop
# and tells the agent to synthesize and continue. It is INERT and DEFAULT-ALLOW everywhere
# else — no git repo, no state file, a `gate:*`/`waiting:*`/`done`/blank/typo/stale `state`,
# an already re-invoked stop, a missing jq, or any error all let the stop through. Blocking
# only on a `phase-*` token means it can never trap the session at a human gate (plan
# sign-off / hand-off), park it while it waits on CI or Copilot (`waiting:*`), or nag on a
# forgotten or stale token — those all fail safe.
#
# Reads a Stop-hook JSON payload on stdin and emits the harness-specific continuation
# decision only when an active `phase-*` token is armed; otherwise allows the stop.
#
# Usage: ship-continue.sh [--format claude|agy]
#   claude (default) : reads `stop_hook_active` + `cwd`; emits `{"decision":"block",...}`
#                      when blocking, or empty stdout when allowing.
#   agy              : reads `continuationActive` + `cwd` + `terminationReason`; emits
#                      `{"decision":"continue",...}` when continuing, or `{}` when allowing.
set -euo pipefail

format="claude"
while [ "$#" -gt 0 ]; do
  case "$1" in
  --format)
    [ "$#" -ge 2 ] || exit 0
    format="$2"
    shift 2
    ;;
  --format=*)
    format="${1#--format=}"
    shift
    ;;
  *)
    # Unrecognized flag → fail open rather than risk trapping a stop.
    exit 0
    ;;
  esac
done

case "$format" in
claude | agy) : ;;
*) exit 0 ;;
esac

# allow() — let the stop proceed: the safe default.
allow() {
  if [ "$format" = "agy" ]; then
    printf '{}\n'
  fi
  exit 0
}

# If jq is absent we can't parse the payload or encode a reason safely — fail open.
command -v jq >/dev/null 2>&1 || allow

# Parse the fields we need from the Stop payload in one jq pass, reading stdin directly
# (this runs on every Stop event in every repo). A parse failure — malformed or empty
# payload — is treated exactly like a missing jq above: we can't read it, so fail open.
termination_reason="NO_TOOL_CALL"
if [ "$format" = "agy" ]; then
  parsed="$(jq -r '[.continuationActive // false, .cwd // empty, .terminationReason // "NO_TOOL_CALL"] | @tsv' 2>/dev/null)" || allow
  IFS=$'\t' read -r stop_active cwd termination_reason <<<"$parsed" || true
  # Only continue normal turn completions; never override user cancellation, errors, or
  # invocation/token limits.
  [ "$termination_reason" = "NO_TOOL_CALL" ] || allow
else
  parsed="$(jq -r '[.stop_hook_active // false, .cwd // empty] | @tsv' 2>/dev/null)" || allow
  IFS=$'\t' read -r stop_active cwd <<<"$parsed" || true
fi

# If this Stop was already re-triggered by a previous Stop-hook continuation, let it through
# to rule out any chance of a loop.
[ "$stop_active" = "true" ] && allow

# A Stop hook that can't confirm which repo the session is in must FAIL SAFE (allow),
# never guess. If `.cwd` is empty/missing we do NOT fall back to the hook process's own
# `$PWD`: that could resolve a foreign/unrelated repo and read the wrong ship state,
# blocking a stop that has nothing to do with a ship run. Only ever resolve the git dir
# from an explicit payload `.cwd`.
[ -n "$cwd" ] || allow

# Resolve the per-worktree continuity state via the shared `ship-state.sh` helper (keyed by
# a hash of the canonical absolute git dir under `/tmp/dev-kit-ship-<uid>/`). Not a git
# repo, missing helper, missing hash tool, or missing state file → fail open (allow).
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" 2>/dev/null && pwd -P)" || allow
state_helper="$script_dir/../skills/ship/scripts/ship-state.sh"
[ -r "$state_helper" ] || allow

# The token is the first non-empty line, whitespace-stripped. Block ONLY on an explicit
# active-phase token (`phase-*`); every other value — blank, `done`, any `gate:*`, any
# `waiting:*`, a stale token, or a typo — falls through to allow. Default-allow keeps the
# hook from ever trapping the session at a human gate, parking it on an async wait, or
# nagging on a forgotten/stale `state`.
# This vocabulary (`phase-*` active; `gate:*` parked at a human gate; `waiting:*` parked on an
# async external event like CI or Copilot; `done` done) is the contract documented in
# plugins/dev-kit/skills/ship/SKILL.md (Phase 0); keep the two in sync.
state="$(bash "$state_helper" get-state --cwd "$cwd" 2>/dev/null || true)"
case "$state" in
phase-*) : ;; # active phase → fall through to block/continue
*) allow ;;   # gate:*, waiting:*, done, blank, stale, typo → fail safe
esac

state_dir="$(bash "$state_helper" dir --cwd "$cwd" 2>/dev/null || true)"
state_hint="via ship-state.sh set-state done"
[ -n "$state_dir" ] && state_hint="${state_hint}; state file: ${state_dir}/state"

# An active phase is named: steer the agent back into the workflow.
reason="A ship run is mid-flight (state: ${state}). A delegated sub-skill's return is a hand-back, NOT a stopping point — synthesize its output and continue to the next phase. If you are genuinely at a stopping point — plan sign-off, hand-off, or surfacing an unrecoverable blocker to the human — set the run's state to 'gate:plan-signoff' or 'done' (${state_hint}) and stop again. If no ship run is active, clear the stale state (ship-state.sh clear) and stop again."

decision="block"
[ "$format" = "agy" ] && decision="continue"

printf '{"decision":"%s","reason":%s}\n' "$decision" "$(printf '%s' "$reason" | jq -Rs .)"
exit 0
