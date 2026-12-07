#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Tests for scripts/validate-plugins.sh — the multi-harness plugin validator (`claude plugin
# validate --strict` in a hermetic temp HOME, plus `agy plugin validate` for Antigravity
# manifests). Kept deterministic: the CLI-present path asserts the real repo validates clean,
# and the CLI-absent path (forced via a minimal PATH) asserts the skip notices + exit 0.
# Run:  bats tests/validate_plugins.bats

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../scripts/validate-plugins.sh"
}

@test "skips cleanly (exit 0 + notice) when claude and agy CLIs are absent" {
  # Build a minimal PATH with symlinks to ONLY the utilities the script needs, and nothing
  # else — so `command -v claude` and `command -v agy` fail deterministically regardless of
  # where they are installed. A bare PATH=/usr/bin:/bin isn't safe: either CLI could be
  # installed system-wide there, which would flip this into the validate branch.
  local bindir
  bindir="$(mktemp -d)"
  for util in bash dirname basename mktemp rm; do
    ln -s "$(command -v "$util")" "$bindir/$util"
  done
  run env PATH="$bindir" "$SCRIPT"
  rm -rf "$bindir"
  [ "$status" -eq 0 ]
  [[ "$output" == *"claude CLI not available — skipping"* ]]
  [[ "$output" == *"agy CLI not available — skipping"* ]]
}

@test "validates the real repo clean when claude or agy is available (else skips)" {
  run "$SCRIPT"
  [ "$status" -eq 0 ] # valid repo → 0 whether validated or skipped
  if command -v claude >/dev/null 2>&1 || command -v agy >/dev/null 2>&1; then
    [[ "$output" == *"validated"* ]]
  else
    [[ "$output" == *"skipping"* ]]
  fi
}
