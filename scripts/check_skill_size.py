# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

"""Guard against SKILL.md bodies exceeding Antigravity's 24,000-byte load limit.

Antigravity silently truncates any SKILL.md body larger than 24,000 bytes (after YAML
frontmatter). Keeping every SKILL.md body within that cap — pushing deep-dive procedures into
sibling `reference/*.md` files — prevents silent truncation on Antigravity and keeps context
lean across all harnesses via progressive disclosure.

Stdlib only, so it runs as a prek local hook and in bats without extra dependencies.

Usage:
    python3 scripts/check_skill_size.py                  # scan plugins/*/skills/*/SKILL.md
    python3 scripts/check_skill_size.py <file> [...]     # check explicit SKILL.md paths
"""

from __future__ import annotations

import sys
from pathlib import Path

MAX_BODY_BYTES = 24_000
REPO_ROOT = Path(__file__).resolve().parent.parent


def body_byte_size(text: str) -> int:
    """Return UTF-8 byte length of the markdown body after YAML frontmatter."""
    lines = text.splitlines(keepends=True)
    if lines and lines[0].rstrip("\r\n") == "---":
        for idx in range(1, len(lines)):
            if lines[idx].rstrip("\r\n") == "---":
                body = "".join(lines[idx + 1 :])
                return len(body.encode("utf-8"))
    return len(text.encode("utf-8"))


def main(argv: list[str]) -> int:
    if argv:
        paths = [Path(arg) for arg in argv]
    else:
        paths = sorted((REPO_ROOT / "plugins").glob("*/skills/*/SKILL.md"))

    offenders: list[tuple[Path, int]] = []
    for path in paths:
        if not path.is_file():
            continue
        size = body_byte_size(path.read_text(encoding="utf-8"))
        if size > MAX_BODY_BYTES:
            offenders.append((path, size))

    if offenders:
        print(
            f"SKILL.md body exceeds Antigravity's {MAX_BODY_BYTES}-byte limit "
            "(move deep-dive material into reference/*.md):",
            file=sys.stderr,
        )
        for path, size in offenders:
            print(f"  - {path}: {size} bytes (limit {MAX_BODY_BYTES})", file=sys.stderr)
        return 1

    print(f"OK: {len(paths)} skill(s) within the {MAX_BODY_BYTES}-byte body limit.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main(sys.argv[1:]))
