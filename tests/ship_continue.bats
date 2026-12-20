#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Tests for plugins/dev-kit/hooks/ship-continue.sh — the /dev-kit:ship Stop hook. Its one
# job is to block a stop ONLY when ship's per-run `state` file names an active phase, and to
# fail OPEN (allow the stop, empty output, exit 0) on every other path. Each test feeds a
# Stop-hook JSON payload on stdin and asserts allow-vs-block, so the safety contract —
# "never trap the session except on an explicitly-active phase" — is pinned down.
# Run:  bats tests/ship_continue.bats

setup() {
  SANDBOX="$(mktemp -d)"
  HOOK="$BATS_TEST_DIRNAME/../plugins/dev-kit/hooks/ship-continue.sh"
  HELPER="$BATS_TEST_DIRNAME/../plugins/dev-kit/skills/ship/scripts/ship-state.sh"
  export DEV_KIT_SHIP_STATE_ROOT="$SANDBOX/ship-state"
  REPO="$SANDBOX/repo"
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
  export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
  git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
  git init -q "$REPO"
}

teardown() {
  rm -rf "$SANDBOX"
}

# Write a state token into the repo's ship state dir via ship-state.sh.
set_state() {
  bash "$HELPER" set-state "$1" --cwd "$REPO"
}

# Run the hook with a payload for the given cwd (and optional stop_hook_active flag).
run_hook() {
  local cwd="$1" active="${2:-false}"
  run bash "$HOOK" <<<"{\"cwd\":\"$cwd\",\"stop_hook_active\":$active}"
}

@test "allows the stop when cwd is not a git repository" {
  run_hook "$SANDBOX" # SANDBOX itself is not a repo
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop when there is no ship state file" {
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop when the state file is empty" {
  set_state ""
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop when state is 'done'" {
  set_state "done"
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop at a human gate (any gate:* token)" {
  set_state "gate:plan-signoff"
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop while parked on an async wait (any waiting:* token)" {
  set_state "waiting:ci"
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "blocks the stop when state names an active phase" {
  set_state "phase-6-review"
  run_hook "$REPO"
  [ "$status" -eq 0 ]
  [ -n "$output" ]
  # Output must be valid JSON with decision:block and a hand-back reason.
  echo "$output" | jq -e '.decision == "block"'
  echo "$output" | jq -e '.reason | test("hand-back"; "i")'
  echo "$output" | jq -e '.reason | test("phase-6-review")'
}

@test "default-allow: a non-phase token (typo / stale gate) never blocks" {
  # Only `phase-*` blocks; a malformed gate, a bare word, or garbage all fall through to allow.
  for tok in "gate" "plan-signoff" "donezo" "garbage" "Phase-3"; do
    set_state "$tok"
    run_hook "$REPO"
    [ "$status" -eq 0 ]
    [ -z "$output" ] || {
      echo "expected allow for token '$tok' but got: $output"
      return 1
    }
  done
}

@test "blocks on a valid payload that omits stop_hook_active (defaults to not-active)" {
  set_state "phase-3-implement"
  run bash "$HOOK" <<<"{\"cwd\":\"$REPO\"}"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.decision == "block"'
}

@test "fails open on a malformed (non-JSON) payload even at an active phase" {
  set_state "phase-3-implement"
  cd "$REPO"
  run bash "$HOOK" <<<"{not valid json"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "fails open (allows) when jq is unavailable, even at an active phase" {
  set_state "phase-3-implement"
  # Shadow PATH with a dir that has bash/git but no jq.
  local shim="$SANDBOX/bin"
  mkdir -p "$shim"
  for cmd in bash git env head grep tr cat printf; do
    p="$(command -v "$cmd" || true)"
    [ -n "$p" ] && ln -sf "$p" "$shim/$cmd"
  done
  run env PATH="$shim" bash "$HOOK" <<<"{\"cwd\":\"$REPO\",\"stop_hook_active\":false}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "allows the stop even on an active phase when stop_hook_active is true (loop guard)" {
  set_state "phase-3-implement"
  run_hook "$REPO" true
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "blocks from a subdirectory of the repo (git-dir resolves upward)" {
  set_state "phase-4-simplify"
  mkdir -p "$REPO/nested/deep"
  run_hook "$REPO/nested/deep"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.decision == "block"'
}

@test "per-worktree isolation: blocks inside a linked worktree, main checkout stays independent" {
  # State is keyed off each worktree's own canonical git dir so parallel sessions never collide.
  git -C "$REPO" commit -q --allow-empty -m init # worktree add needs a commit
  local wt="$SANDBOX/wt"
  git -C "$REPO" worktree add -q "$wt" -b feature
  # Arm an active phase in the WORKTREE's own state dir.
  bash "$HELPER" set-state "phase-6-review" --cwd "$wt"
  # Inside the linked worktree → blocks (reads the worktree's own state).
  run_hook "$wt"
  echo "$output" | jq -e '.decision == "block"'
  # The main checkout has no active state of its own → still allows (no cross-worktree bleed).
  run_hook "$REPO"
  [ -z "$output" ]
}

@test "emits nothing and succeeds on an empty stdin payload" {
  # An empty payload has no `.cwd`, so the hook fails safe and allows (see below) — it must
  # NOT guess the repo from $PWD. Run from inside the repo to prove it still allows even
  # when $PWD *would* have resolved an armed ship state.
  set_state "phase-3-implement"
  cd "$REPO"
  run bash "$HOOK" <<<""
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "fail-safe: empty/missing .cwd allows and never reads a \$PWD-derived state" {
  # A Stop hook that can't confirm its repo must allow, never guess from $PWD. Arm an active
  # phase in $PWD's repo; a payload with an empty (and a missing) .cwd must still allow.
  set_state "phase-6-review"
  cd "$REPO"
  run bash "$HOOK" <<<"{\"cwd\":\"\",\"stop_hook_active\":false}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  run bash "$HOOK" <<<"{\"stop_hook_active\":false}"
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

# --- Antigravity (--format agy) contract -------------------------------------------------

run_agy_hook() {
  local cwd="$1" active="${2:-false}" reason="${3:-NO_TOOL_CALL}"
  run bash "$HOOK" --format agy <<<"{\"cwd\":\"$cwd\",\"continuationActive\":$active,\"terminationReason\":\"$reason\"}"
}

@test "agy: emits decision:continue when state names an active phase" {
  set_state "phase-6-review"
  run_agy_hook "$REPO"
  [ "$status" -eq 0 ]
  echo "$output" | jq -e '.decision == "continue"'
  echo "$output" | jq -e '.reason | test("hand-back"; "i")'
  echo "$output" | jq -e '.reason | test("phase-6-review")'
}

@test "agy: emits empty JSON object {} when allowing stop (gate, waiting, done, no state)" {
  run_agy_hook "$REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]

  for tok in "gate:plan-signoff" "waiting:ci" "done"; do
    set_state "$tok"
    run_agy_hook "$REPO"
    [ "$status" -eq 0 ]
    [ "$output" = "{}" ]
  done
}

@test "agy: allows stop when continuationActive is true (loop guard)" {
  set_state "phase-3-implement"
  run_agy_hook "$REPO" true
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}

@test "agy: allows stop on non-normal terminationReason (USER_CANCELED, ERROR, MAX_INVOCATIONS)" {
  set_state "phase-3-implement"
  for reason in "USER_CANCELED" "ERROR" "MAX_INVOCATIONS" "MAX_TOKEN_BUDGET_EXCEEDED"; do
    run_agy_hook "$REPO" false "$reason"
    [ "$status" -eq 0 ]
    [ "$output" = "{}" ] || {
      echo "expected {} for terminationReason=$reason, got: $output"
      return 1
    }
  done
}

@test "agy: fails open with {} on malformed payload, missing cwd, or missing jq" {
  set_state "phase-3-implement"
  cd "$REPO"

  run bash "$HOOK" --format agy <<<"{not valid json"
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]

  run bash "$HOOK" --format agy <<<"{\"continuationActive\":false}"
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]

  local shim="$SANDBOX/bin"
  mkdir -p "$shim"
  for cmd in bash git env head grep tr cat printf; do
    p="$(command -v "$cmd" || true)"
    [ -n "$p" ] && ln -sf "$p" "$shim/$cmd"
  done
  run env PATH="$shim" bash "$HOOK" --format agy <<<"{\"cwd\":\"$REPO\",\"continuationActive\":false}"
  [ "$status" -eq 0 ]
  [ "$output" = "{}" ]
}
