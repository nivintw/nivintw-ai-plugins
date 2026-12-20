#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Tests for plugins/dev-kit/skills/ship/scripts/ship-state.sh — per-worktree external ship
# continuity state helper. Verifies 1:1 per-worktree isolation (parallel agent sessions in
# separate worktrees of the same repo never collide), symlink/ownership safety, canonical
# path hashing, auxiliary file path validation, and orphan pruning.
# Run:  bats tests/ship_state.bats

setup() {
  SANDBOX="$(mktemp -d)"
  HELPER="$BATS_TEST_DIRNAME/../plugins/dev-kit/skills/ship/scripts/ship-state.sh"
  export DEV_KIT_SHIP_STATE_ROOT="$SANDBOX/state-root"
  REPO="$SANDBOX/repo"
  export GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@example.com
  export GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@example.com
  export GIT_CONFIG_GLOBAL="$SANDBOX/gitconfig" GIT_CONFIG_SYSTEM=/dev/null
  git config --file "$GIT_CONFIG_GLOBAL" init.defaultBranch main
  git init -q "$REPO"
  git -C "$REPO" commit -q --allow-empty -m "init"
}

teardown() {
  rm -rf "$SANDBOX"
}

@test "set-state and get-state round-trip and normalize whitespace" {
  run bash "$HELPER" get-state --cwd "$REPO"
  [ "$status" -eq 0 ]
  [ -z "$output" ]

  run bash "$HELPER" set-state "phase-3-implement" --cwd "$REPO"
  [ "$status" -eq 0 ]

  run bash "$HELPER" get-state --cwd "$REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "phase-3-implement" ]

  # Files live outside .git/
  [ ! -e "$REPO/.git/ship" ]
}

@test "write-progress and read-progress round-trip via stdin and --file" {
  run bash "$HELPER" write-progress --cwd "$REPO" <<<"# Progress via stdin"
  [ "$status" -eq 0 ]

  run bash "$HELPER" read-progress --cwd "$REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "# Progress via stdin" ]

  printf '# Progress via file\nline 2\n' >"$SANDBOX/in.md"
  run bash "$HELPER" write-progress --cwd "$REPO" --file "$SANDBOX/in.md"
  [ "$status" -eq 0 ]

  run bash "$HELPER" read-progress --cwd "$REPO"
  [ "$status" -eq 0 ]
  [[ "$output" == *"# Progress via file"* ]]
  [[ "$output" == *"line 2"* ]]
}

@test "per-worktree isolation: parallel worktrees in the same repo get distinct state dirs" {
  local wt1="$SANDBOX/wt-1" wt2="$SANDBOX/wt-2"
  git -C "$REPO" worktree add -q "$wt1" -b feat-one
  git -C "$REPO" worktree add -q "$wt2" -b feat-two

  bash "$HELPER" set-state "gate:plan-signoff" --cwd "$REPO"
  bash "$HELPER" set-state "phase-3-implement" --cwd "$wt1"
  bash "$HELPER" set-state "phase-6-review" --cwd "$wt2"

  local d_main d_wt1 d_wt2
  d_main="$(bash "$HELPER" dir --cwd "$REPO")"
  d_wt1="$(bash "$HELPER" dir --cwd "$wt1")"
  d_wt2="$(bash "$HELPER" dir --cwd "$wt2")"

  [ "$d_main" != "$d_wt1" ]
  [ "$d_main" != "$d_wt2" ]
  [ "$d_wt1" != "$d_wt2" ]

  [ "$(bash "$HELPER" get-state --cwd "$REPO")" = "gate:plan-signoff" ]
  [ "$(bash "$HELPER" get-state --cwd "$wt1")" = "phase-3-implement" ]
  [ "$(bash "$HELPER" get-state --cwd "$wt2")" = "phase-6-review" ]
}

@test "canonicalization: subdirectory and symlinked checkout resolve to the same state dir" {
  mkdir -p "$REPO/nested/sub"
  ln -s "$REPO" "$SANDBOX/repo-link"

  bash "$HELPER" set-state "phase-4-simplify" --cwd "$REPO"

  local d_root d_sub d_link
  d_root="$(bash "$HELPER" dir --cwd "$REPO")"
  d_sub="$(bash "$HELPER" dir --cwd "$REPO/nested/sub")"
  d_link="$(bash "$HELPER" dir --cwd "$SANDBOX/repo-link")"

  [ "$d_root" = "$d_sub" ]
  [ "$d_root" = "$d_link" ]
  [ "$(bash "$HELPER" get-state --cwd "$SANDBOX/repo-link")" = "phase-4-simplify" ]
}

@test "path returns auxiliary file path and rejects path traversal names" {
  run bash "$HELPER" path "docs-reconcile.md" --cwd "$REPO" --init
  [ "$status" -eq 0 ]
  [[ "$output" == */docs-reconcile.md ]]
  [ -d "$(dirname "$output")" ]

  for bad in "../escape" "a/b" "." ".." "bad name" ""; do
    run bash "$HELPER" path "$bad" --cwd "$REPO"
    [ "$status" -ne 0 ]
  done
}

@test "clear removes only the targeted worktree's state dir" {
  local wt="$SANDBOX/wt"
  git -C "$REPO" worktree add -q "$wt" -b feat-clear
  bash "$HELPER" set-state "phase-3-implement" --cwd "$REPO"
  bash "$HELPER" set-state "phase-6-review" --cwd "$wt"

  run bash "$HELPER" clear --cwd "$wt"
  [ "$status" -eq 0 ]
  [ -z "$(bash "$HELPER" get-state --cwd "$wt")" ]
  [ "$(bash "$HELPER" get-state --cwd "$REPO")" = "phase-3-implement" ]
}

@test "prune removes orphaned worktree state dirs and keeps live ones, respecting --dry-run and --repo" {
  local wt="$SANDBOX/wt-gone"
  git -C "$REPO" worktree add -q "$wt" -b feat-gone
  bash "$HELPER" set-state "phase-3-implement" --cwd "$REPO"
  bash "$HELPER" set-state "phase-6-review" --cwd "$wt"
  local wt_dir
  wt_dir="$(bash "$HELPER" dir --cwd "$wt")"

  # A second unrelated repo with its own orphaned worktree
  local repo2="$SANDBOX/repo2" wt2="$SANDBOX/wt2-gone"
  git init -q "$repo2"
  git -C "$repo2" commit -q --allow-empty -m "init"
  git -C "$repo2" worktree add -q "$wt2" -b other-gone
  bash "$HELPER" set-state "phase-3-implement" --cwd "$wt2"
  local wt2_dir
  wt2_dir="$(bash "$HELPER" dir --cwd "$wt2")"

  # Remove both worktrees externally so their gitdirs vanish
  git -C "$REPO" worktree remove "$wt"
  git -C "$repo2" worktree remove "$wt2"

  # Dry-run scoped to REPO reports only REPO's orphan and deletes nothing
  run bash "$HELPER" prune --dry-run --repo "$REPO/.git"
  [ "$status" -eq 0 ]
  [[ "$output" == *"[dry-run] would prune orphaned ship state: $wt_dir"* ]]
  [[ "$output" != *"$wt2_dir"* ]]
  [ -d "$wt_dir" ]
  [ -d "$wt2_dir" ]

  # Real prune scoped to REPO removes only REPO's orphan; keeps REPO main and repo2 orphan
  run bash "$HELPER" prune --repo "$REPO/.git"
  [ "$status" -eq 0 ]
  [ ! -d "$wt_dir" ]
  [ -d "$(bash "$HELPER" dir --cwd "$REPO")" ]
  [ -d "$wt2_dir" ]

  # Unscoped prune removes repo2's orphan too
  run bash "$HELPER" prune
  [ "$status" -eq 0 ]
  [ ! -d "$wt2_dir" ]
  [ -d "$(bash "$HELPER" dir --cwd "$REPO")" ]
}

@test "refuses symlinked state root and non-repo cwd" {
  local real_dir="$SANDBOX/real"
  mkdir -p "$real_dir"
  ln -s "$real_dir" "$SANDBOX/link-root"
  run env DEV_KIT_SHIP_STATE_ROOT="$SANDBOX/link-root" bash "$HELPER" set-state "phase-1" --cwd "$REPO"
  [ "$status" -ne 0 ]

  run bash "$HELPER" dir --cwd "$SANDBOX"
  [ "$status" -ne 0 ]
}
