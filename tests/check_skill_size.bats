#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Tests for scripts/check_skill_size.py — the 24,000-byte SKILL.md body-cap guard.
# Run:  bats tests/check_skill_size.bats

setup() {
  SCRIPT="$BATS_TEST_DIRNAME/../scripts/check_skill_size.py"
  SANDBOX="$(mktemp -d)"
}

teardown() {
  rm -rf "$SANDBOX"
}

@test "passes against the real repository tree" {
  run python3 "$SCRIPT"
  [ "$status" -eq 0 ]
  [[ "$output" == *"within the 24000-byte body limit"* ]]
}

@test "passes when the body is exactly 24000 bytes (frontmatter excluded)" {
  local f="$SANDBOX/SKILL.md"
  python3 -c '
from pathlib import Path
import sys
fm = "---\nname: exact\ndescription: " + ("x" * 500) + "\n---\n"
body = "a" * 24000
Path(sys.argv[1]).write_text(fm + body, encoding="utf-8")
' "$f"
  run python3 "$SCRIPT" "$f"
  [ "$status" -eq 0 ]
}

@test "fails when the body exceeds 24000 bytes and names the file" {
  local f="$SANDBOX/SKILL.md"
  python3 -c '
from pathlib import Path
import sys
fm = "---\nname: too-big\ndescription: test\n---\n"
body = "a" * 24001
Path(sys.argv[1]).write_text(fm + body, encoding="utf-8")
' "$f"
  run python3 "$SCRIPT" "$f"
  [ "$status" -eq 1 ]
  [[ "$output" == *"SKILL.md: 24001 bytes (limit 24000)"* ]]
}
