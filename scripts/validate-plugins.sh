#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# Validate this repository's plugin + marketplace manifests across each supported harness:
#   - Claude Code: `claude plugin validate --strict` in a HERMETIC temp HOME against
#     .claude-plugin/marketplace.json and every plugins/<name> with .claude-plugin/plugin.json.
#   - Antigravity: `agy plugin validate` against every plugins/<name> with
#     .antigravity-plugin/plugin.json (or root plugin.json). Uses non-strict mode when a
#     dual-harness plugin also carries Claude-only files (`commands/`, `hooks/hooks.json`)
#     that Antigravity intentionally warns on as never-loaded; errors still fail the gate.
#
# Placement decision: this guard is MARKETPLACE-SPECIFIC (it knows about
# .claude-plugin/marketplace.json and plugins/<name>) — it stays repo-local and is NOT
# promoted to the copier-everything template baseline.
#
# CI-safe: each harness pass skips cleanly (exit 0 + notice) if its CLI is not on PATH, so a
# runner without it does not hard-fail. If a CLI IS present and validation fails, exit non-zero.
#
# Usage: scripts/validate-plugins.sh

set -uo pipefail

# Resolve the repo root from this script's location so it works from any CWD.
SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"

had_failure=0
ran_any=0

if ! command -v claude >/dev/null 2>&1; then
  echo "claude CLI not available — skipping Claude Code plugin validation."
else
  ran_any=1
  # Hermetic HOME: claude resolves installed marketplaces/plugins relative to HOME; point it at
  # an empty temp dir so validation is against the repo manifests only, not the real config.
  # Hard-error on a failed mktemp (set -e isn't enabled): an empty TMP_HOME would set HOME="" and
  # validate against a non-hermetic HOME — the exact thing this indirection exists to prevent.
  TMP_HOME="$(mktemp -d)" || {
    echo "error: failed to create a temp HOME for hermetic validation." >&2
    exit 1
  }
  [ -n "$TMP_HOME" ] || {
    echo "error: mktemp returned an empty path." >&2
    exit 1
  }
  cleanup() { rm -rf "$TMP_HOME"; }
  trap cleanup EXIT

  validate_claude() { # validate_claude <path> <label>
    echo "--- Validating [claude] $2 ---"
    if ! HOME="$TMP_HOME" claude plugin validate --strict "$1"; then
      had_failure=1
    fi
  }

  # The marketplace registry first, then each Claude plugin manifest.
  validate_claude "$REPO_ROOT/.claude-plugin/marketplace.json" "marketplace"

  for plugin_dir in "$REPO_ROOT"/plugins/*/; do
    [ -f "${plugin_dir}.claude-plugin/plugin.json" ] || continue
    validate_claude "$plugin_dir" "$(basename "$plugin_dir")"
  done
fi

if ! command -v agy >/dev/null 2>&1; then
  echo "agy CLI not available — skipping Antigravity plugin validation."
else
  ran_any=1
  for plugin_dir in "$REPO_ROOT"/plugins/*/; do
    if [ ! -f "${plugin_dir}.antigravity-plugin/plugin.json" ] && [ ! -f "${plugin_dir}plugin.json" ]; then
      continue
    fi
    plugin_name="$(basename "$plugin_dir")"
    echo "--- Validating [agy] $plugin_name ---"
    # Pure Antigravity-compatible plugins (no Claude-only hooks/commands) must pass --strict;
    # dual-harness plugins that carry Claude sibling files (`hooks/hooks.json`, `commands/`)
    # emit expected "never loaded" warnings under --strict, so check them for zero errors.
    if [ -d "${plugin_dir}commands" ] || [ -f "${plugin_dir}hooks/hooks.json" ]; then
      if ! agy plugin validate "$plugin_dir"; then
        had_failure=1
      fi
    else
      if ! agy plugin validate --strict "$plugin_dir"; then
        had_failure=1
      fi
    fi
  done
fi

if [ "$had_failure" -ne 0 ]; then
  echo "Plugin validation FAILED." >&2
  exit 1
fi

if [ "$ran_any" -ne 0 ]; then
  echo "All plugin + marketplace manifests validated."
fi
