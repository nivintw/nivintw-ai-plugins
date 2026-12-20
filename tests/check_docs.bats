#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Tests for plugins/dev-kit/skills/generate-docs/scripts/check_docs.py — the static Astro
# Starlight docs validator. Each test constructs an isolated fixture under $SANDBOX and
# checks one invariant: frontmatter line-1/title, case-sensitive links & assets, base-path
# discipline, github-slugger anchors, sidebar completeness (slug/link/autogenerate), fenced
# code exclusion, and error exit codes.
# Run:  bats tests/check_docs.bats

setup() {
  SANDBOX="$(mktemp -d)"
  SCRIPT="$BATS_TEST_DIRNAME/../plugins/dev-kit/skills/generate-docs/scripts/check_docs.py"
  REPO="$SANDBOX/repo"
  mkdir -p "$REPO/docs/src/content/docs" "$REPO/docs/public"
}

teardown() {
  rm -rf "$SANDBOX"
}

write_config() {
  local body="$1"
  cat >"$REPO/docs/astro.config.mjs" <<EOF
import { defineConfig } from "astro/config";
import starlight from "@astrojs/starlight";
export default defineConfig({
  $body
});
EOF
}

write_page() {
  local rel="$1" content="$2"
  local dest="$REPO/docs/src/content/docs/$rel"
  mkdir -p "$(dirname "$dest")"
  printf '%s\n' "$content" >"$dest"
}

run_check() {
  run uv run "$SCRIPT" "$REPO"
}

@test "exits 2 when no astro.config exists" {
  run_check
  [ "$status" -eq 2 ]
}

@test "exits 2 when content directory has no markdown pages" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  run_check
  [ "$status" -eq 2 ]
}

@test "passes on a clean docs/ Starlight site with sidebar slugs, links, and autogenerate" {
  write_config '
  site: "https://example.github.io",
  base: "/demo",
  integrations: [
    starlight({
      title: "Demo",
      // comment with https://example.com/should-not-break
      sidebar: [
        { label: "Overview", link: "/" },
        { label: "Guide", slug: "guide" },
        { label: "Skills", autogenerate: { directory: "skills" } },
        { label: "External", link: "https://example.com" },
      ],
    }),
  ],
  '
  printf '<svg></svg>\n' >"$REPO/docs/public/favicon.svg"
  write_page "index.mdx" '---
title: Home
---

import { LinkCard } from "@astrojs/starlight/components";

See [Guide](./guide/#install-steps) and [Ship](./skills/ship/) and [Logo](/demo/favicon.svg).
<LinkCard title="Guide" href="./guide/" />
'
  write_page "guide.md" '---
title: Guide
---

## Install steps

Back to [Home](../) or [Ship](./skills/ship.md) or [Ship URL](../skills/ship/).
'
  write_page "skills/ship.md" '---
title: Ship
---

Details here.
'
  run_check
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "flags missing line-1 frontmatter and missing title" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  write_page "index.md" '<!-- SPDX comment on line 1 breaks frontmatter -->
---
title: Broken
---
Hello.
'
  write_page "notitle.md" '---
description: No title here
---
Body.
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"missing line-1 YAML frontmatter"* ]]
  [[ "$output" == *"missing non-empty \`title\`"* ]]
}

@test "flags root-relative links that omit configured base path" {
  write_config '
  base: "/my-repo",
  integrations: [starlight({ title: "Demo" })],
  '
  write_page "index.md" '---
title: Home
---
See [Guide](/guide/) and [Good](/my-repo/guide/).
'
  write_page "guide.md" '---
title: Guide
---
Hello.
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"omits configured base '/my-repo'"* ]]
  [[ "$output" != *"/my-repo/guide/"* ]]
}

@test "allows root-relative links when no base path is configured" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  printf '<svg></svg>\n' >"$REPO/docs/public/logo.svg"
  write_page "index.md" '---
title: Home
---
See [Guide](/guide/) and ![Logo](/logo.svg).
'
  write_page "guide.md" '---
title: Guide
---
Hello.
'
  run_check
  [ "$status" -eq 0 ]
}

@test "checks relative page links, relative assets, and case sensitivity" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  mkdir -p "$REPO/docs/src/assets"
  printf '<svg></svg>\n' >"$REPO/docs/src/assets/Diagram.svg"
  write_page "index.md" '---
title: Home
---
- [Broken page](./missing/)
- [Wrong case page](./Guide/)
- [Wrong case asset](../../assets/diagram.svg)
- [Good asset](../../assets/Diagram.svg)
'
  write_page "guide.md" '---
title: Guide
---
Hello.
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"broken relative page link './missing/'"* ]]
  [[ "$output" == *"broken relative page link './Guide/'"* ]]
  [[ "$output" == *"broken relative asset '../../assets/diagram.svg'"* ]]
  [[ "$output" != *"Diagram.svg"* ]]
}

@test "rejects dangerous URL schemes, protocol-relative refs, and escaping links" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  write_page "index.md" '---
title: Home
---
- [JS](javascript:alert(1))
- [Proto](//example.com/a)
- [Escape](../../../../etc/passwd)
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"disallowed URL scheme"* ]]
  [[ "$output" == *"protocol-relative ref"* ]]
  [[ "$output" == *"escapes"* ]]
}

@test "validates same-page and cross-page anchors with github-slugger duplicate suffixes" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  write_page "index.md" '---
title: Home
---
## Setup
## Setup
<div id="custom-id"></div>

- [First](#setup)
- [Second](#setup-1)
- [Custom](#custom-id)
- [Cross](./guide/#usage-1)
- [Broken same](#nope)
- [Broken cross](./guide/#missing)
'
  write_page "guide.md" '---
title: Guide
---
## Usage
## Usage
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"broken same-page anchor '#nope'"* ]]
  [[ "$output" == *"broken anchor '#missing' in './guide/#missing'"* ]]
  [[ "$output" != *"'#setup'"* ]]
  [[ "$output" != *"'#setup-1'"* ]]
  [[ "$output" != *"'#custom-id'"* ]]
  [[ "$output" != *"'#usage-1'"* ]]
}

@test "ignores links and headings inside fenced code blocks and inline code" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  cat >"$REPO/docs/src/content/docs/index.md" <<'EOF'
---
title: Home
---

Inline example: `[not a link](./missing/)`

```markdown
# Not a real heading
[fake](./nope/)
<a href="/broken">nope</a>
```
EOF
  run_check
  [ "$status" -eq 0 ]
}

@test "checks sidebar completeness: missing page, nonexistent slug, nonexistent autogenerate dir" {
  write_config '
  integrations: [
    starlight({
      title: "Demo",
      sidebar: [
        { label: "Ghost", slug: "does-not-exist" },
        { label: "Bad Auto", autogenerate: { directory: "nope" } },
      ],
    }),
  ],
  '
  write_page "index.md" '---
title: Home
---
Home.
'
  write_page "orphan.md" '---
title: Orphan
---
Not in sidebar.
'
  write_page "404.md" '---
title: Not Found
---
Exempt from sidebar.
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"sidebar slug 'does-not-exist' does not match any page"* ]]
  [[ "$output" == *"autogenerate directory 'nope' does not exist"* ]]
  [[ "$output" == *"slug 'orphan') is missing from sidebar"* ]]
  [[ "$output" != *"404"* ]]
}

@test "treats ../ and ../../../ as served-URL links, catching missing parents, escapes, and broken anchors" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  write_page "index.md" '---
title: Home
---
## Overview
'
  write_page "section/child.md" '---
title: Child
---
- [Missing section index](../)
- [Bad home anchor](../../#missing)
- [Escape site root](../../../)
- [Valid home anchor](../../#overview)
'
  run_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"broken relative page link '../'"* ]]
  [[ "$output" == *"broken anchor '#missing' in '../../#missing'"* ]]
  [[ "$output" == *"escapes site root: '../../../'"* ]]
  [[ "$output" != *"../../#overview"* ]]
}

@test "resolves relative .md#anchor links cleanly when invoked with '.'" {
  write_config 'integrations: [starlight({ title: "Demo" })]'
  write_page "index.md" '---
title: Home
---
See [Guide](./guide.md#my_var-setup) and [Top](#_top).
'
  cat >"$REPO/docs/src/content/docs/guide.md" <<'EOF'
---
title: Guide
---
## `my_var` setup
EOF
  cd "$REPO" || return 1
  run uv run "$SCRIPT" .
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}
