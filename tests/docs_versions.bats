#!/usr/bin/env bats
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# The Starlight docs version badges are rendered at build time by <PluginVersion name="..." />
# from per-plugin docs/src/data/versions/<name>.ts modules that release-please bumps on
# release (a `generic` extra-files updater, one version per file so the unscoped updater
# can't clobber another plugin). This test guards the initial values and any stray hand-edit
# by asserting every module matches .config/.release-please-manifest.json and every
# <PluginVersion name="..." /> reference in docs/src/content/docs/ has a matching module.

setup() {
  ROOT="$BATS_TEST_DIRNAME/.."
  MANIFEST="$ROOT/.config/.release-please-manifest.json"
  VERSIONS_DIR="$ROOT/docs/src/data/versions"
}

@test "manifest exists and is valid JSON" {
  [ -f "$MANIFEST" ]
  jq -e . "$MANIFEST" >/dev/null
}

@test "each docs/src/data/versions/<name>.ts version matches the release-please manifest" {
  shopt -s nullglob
  local modules=("$VERSIONS_DIR"/*.ts)
  [ "${#modules[@]}" -gt 0 ]

  for f in "${modules[@]}"; do
    local name mod_v manifest_v
    name="$(basename "$f" .ts)"
    mod_v="$(grep 'x-release-please-version' "$f" | sed -nE 's/.*=[[:space:]]*"([^"]+)".*/\1/p' | head -1)"
    manifest_v="$(jq -r --arg p "plugins/$name" '.[$p] // empty' "$MANIFEST")"

    [ -n "$mod_v" ] || { echo "no annotated version in $f"; return 1; }
    [ -n "$manifest_v" ] || { echo "no manifest entry for plugins/$name (module has $mod_v)"; return 1; }
    [ "$mod_v" = "$manifest_v" ] || { echo "version drift for $name: module=$mod_v manifest=$manifest_v"; return 1; }
  done
}

@test "every <PluginVersion name=...> usage has a matching versions/<name>.ts module" {
  local pages=()
  while IFS= read -r p; do
    [ -n "$p" ] && pages+=("$p")
  done < <(find "$ROOT/docs/src/content/docs" -type f \( -name '*.md' -o -name '*.mdx' \) | sort)
  [ "${#pages[@]}" -gt 0 ]

  local all_names=""
  for page in "${pages[@]}"; do
    local names
    names="$(grep -oE '<PluginVersion[[:space:]]+name="[^"]+"' "$page" | sed -E 's/.*name="([^"]+)"/\1/' || true)"
    all_names="$all_names
$names"
  done

  local count=0 name
  while IFS= read -r name; do
    [ -n "$name" ] || continue
    count=$((count + 1))
    [ -f "$VERSIONS_DIR/$name.ts" ] || { echo "<PluginVersion name=\"$name\" /> but docs/src/data/versions/$name.ts is missing"; return 1; }
  done <<<"$(printf '%s\n' "$all_names" | sort -u)"

  [ "$count" -gt 0 ]
}
