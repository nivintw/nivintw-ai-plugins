#!/usr/bin/env bash
# SPDX-FileCopyrightText: © 2026 Tyler Nivin
# SPDX-License-Identifier: MIT

# ship-state — manage per-worktree continuity files (`state`, `progress.md`, and auxiliary
# run artifacts) for /dev-kit:ship outside `.git/`.
#
# Why external `/tmp` instead of `.git/ship/` or `$TMPDIR` / `$HOME/.local/state`:
# - `.git/` is protected by both Claude Code and Antigravity, prompting on every phase write.
# - `$TMPDIR` on Antigravity can point to a per-sandbox ephemeral dir that differs from the
#   Stop hook's environment, causing silent split-brain.
# - `$HOME/.local/state` is outside Antigravity's default sandbox.
# - Literal `/tmp/dev-kit-ship-<uid>/<sha256-of-canonical-gitdir>/` is sandbox-writable on
#   both harnesses, shared with the Stop hook, uncommittable by construction, and preserves
#   strict 1:1 per-worktree isolation (parallel agent sessions in separate worktrees of the
#   same repo hash distinct `.git/worktrees/<name>` paths and never collide).
#
# Override root with DEV_KIT_SHIP_STATE_ROOT (absolute path) for hermetic tests.

set -euo pipefail

usage() {
  cat <<'EOF'
Usage: ship-state.sh <command> [options]

Commands:
  dir [--cwd <path>] [--init]             Print the per-worktree state directory path.
  get-state [--cwd <path>]                Print the normalized state token (empty if absent).
  set-state <token> [--cwd <path>]        Write the state token atomically.
  read-progress [--cwd <path>]            Print progress.md (empty if absent).
  write-progress [--cwd <path>] [--file <src>]
                                          Write progress.md from --file or stdin.
  path <name> [--cwd <path>] [--init]     Print path to an auxiliary file in the state dir.
  clear [--cwd <path>]                    Remove the current worktree's state directory.
  prune [--dry-run] [--repo <git-common-dir>]
                                          Remove state dirs whose recorded gitdir no longer
                                          exists on disk.

Options:
  -h, --help                              Show this help and exit.
EOF
}

die() {
  printf 'ship-state: %s\n' "$*" >&2
  exit 1
}

state_root() {
  local root="${DEV_KIT_SHIP_STATE_ROOT:-/tmp/dev-kit-ship-$(id -u)}"
  case "$root" in
  /*) printf '%s\n' "$root" ;;
  *) die "state root must be an absolute path: $root" ;;
  esac
}

validate_existing_root() {
  local root="$1"
  if [ -L "$root" ]; then
    die "refusing to use symlinked state root: $root"
  fi
  if [ -e "$root" ]; then
    [ -d "$root" ] || die "state root is not a directory: $root"
    [ -O "$root" ] || die "state root is not owned by current user: $root"
  fi
}

ensure_root() {
  local root="$1"
  validate_existing_root "$root"
  if [ ! -d "$root" ]; then
    (umask 077 && mkdir -p "$root")
  fi
  validate_existing_root "$root"
  chmod 700 "$root"
}

canonical_gitdir() {
  local cwd="$1" raw
  raw="$(git -C "$cwd" rev-parse --absolute-git-dir 2>/dev/null)" || return 1
  [ -n "$raw" ] || return 1
  (cd -- "$raw" 2>/dev/null && pwd -P)
}

hash_string() {
  local input="$1"
  if command -v sha256sum >/dev/null 2>&1; then
    printf '%s' "$input" | sha256sum | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then
    printf '%s' "$input" | shasum -a 256 | awk '{print $1}'
  else
    die "neither sha256sum nor shasum is available"
  fi
}

resolve_pair() {
  local cwd="$1"
  local gitdir root key dir
  gitdir="$(canonical_gitdir "$cwd")" || die "not a git repository: $cwd"
  root="$(state_root)"
  validate_existing_root "$root"
  key="$(hash_string "$gitdir")"
  [ -n "$key" ] || die "failed to hash gitdir"
  dir="$root/$key"
  [ ! -L "$dir" ] || die "refusing to use symlinked state dir: $dir"
  RESOLVED_GITDIR="$gitdir"
  RESOLVED_ROOT="$root"
  RESOLVED_DIR="$dir"
}

atomic_write_from_stdin() {
  local target="$1" dir
  [ ! -L "$target" ] || die "refusing to overwrite symlink: $target"
  dir="$(dirname -- "$target")"
  (
    tmp="$(mktemp "${dir}/.tmp.XXXXXX")"
    trap 'rm -f -- "${tmp:-}"' EXIT
    chmod 600 "$tmp"
    cat >"$tmp"
    mv -f -- "$tmp" "$target"
    tmp=""
  )
}

init_state_dir() {
  ensure_root "$RESOLVED_ROOT"
  [ ! -L "$RESOLVED_DIR" ] || die "refusing to use symlinked state dir: $RESOLVED_DIR"
  mkdir -m 700 "$RESOLVED_DIR" 2>/dev/null || [ -d "$RESOLVED_DIR" ]
  [ ! -L "$RESOLVED_DIR" ] && [ -d "$RESOLVED_DIR" ] && [ -O "$RESOLVED_DIR" ] ||
    die "unsafe state dir: $RESOLVED_DIR"
  chmod 700 "$RESOLVED_DIR"
  printf '%s\n' "$RESOLVED_GITDIR" | atomic_write_from_stdin "$RESOLVED_DIR/gitdir"
}

validate_aux_name() {
  local name="$1"
  case "$name" in
  "" | "." | ".." | */*)
    die "invalid auxiliary filename: $name"
    ;;
  esac
  if [[ ! "$name" =~ ^[A-Za-z0-9._-]+$ ]]; then
    die "invalid auxiliary filename: $name"
  fi
}

cmd_dir() {
  local cwd="." init=0
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    --init)
      init=1
      shift
      ;;
    *) die "unknown option for dir: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  [ "$init" = 1 ] && init_state_dir
  printf '%s\n' "$RESOLVED_DIR"
}

cmd_get_state() {
  local cwd="." state_file token
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    *) die "unknown option for get-state: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  state_file="$RESOLVED_DIR/state"
  [ -f "$state_file" ] && [ ! -L "$state_file" ] || exit 0
  token="$(grep -m1 -v '^[[:space:]]*$' "$state_file" 2>/dev/null | tr -d '[:space:]' || true)"
  [ -n "$token" ] && printf '%s\n' "$token"
  exit 0
}

cmd_set_state() {
  local token="" cwd="."
  [ "$#" -ge 1 ] || die "set-state requires a token argument"
  token="$1"
  shift
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    *) die "unknown option for set-state: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  init_state_dir
  printf '%s\n' "$token" | atomic_write_from_stdin "$RESOLVED_DIR/state"
}

cmd_read_progress() {
  local cwd="." progress_file
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    *) die "unknown option for read-progress: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  progress_file="$RESOLVED_DIR/progress.md"
  [ -f "$progress_file" ] && [ ! -L "$progress_file" ] || exit 0
  cat "$progress_file"
}

cmd_write_progress() {
  local cwd="." src_file=""
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    --file)
      [ "$#" -ge 2 ] || die "--file requires an argument"
      src_file="$2"
      shift 2
      ;;
    *) die "unknown option for write-progress: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  init_state_dir
  if [ -n "$src_file" ]; then
    [ -r "$src_file" ] || die "cannot read progress source file: $src_file"
    atomic_write_from_stdin "$RESOLVED_DIR/progress.md" <"$src_file"
  else
    atomic_write_from_stdin "$RESOLVED_DIR/progress.md"
  fi
}

cmd_path() {
  local name="" cwd="." init=0
  [ "$#" -ge 1 ] || die "path requires a filename argument"
  name="$1"
  shift
  validate_aux_name "$name"
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    --init)
      init=1
      shift
      ;;
    *) die "unknown option for path: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  [ "$init" = 1 ] && init_state_dir
  printf '%s/%s\n' "$RESOLVED_DIR" "$name"
}

cmd_clear() {
  local cwd="."
  while [ "$#" -gt 0 ]; do
    case "$1" in
    --cwd)
      [ "$#" -ge 2 ] || die "--cwd requires an argument"
      cwd="$2"
      shift 2
      ;;
    *) die "unknown option for clear: $1" ;;
    esac
  done
  resolve_pair "$cwd"
  if [ -d "$RESOLVED_DIR" ] && [ ! -L "$RESOLVED_DIR" ] && [ -O "$RESOLVED_DIR" ]; then
    rm -rf -- "$RESOLVED_DIR"
  fi
}

cmd_prune() {
  local dry_run=0 has_repo_filter=0 repo_filter="" root entry name recorded
  while [ "$#" -gt 0 ]; do
    case "$1" in
    -n | --dry-run)
      dry_run=1
      shift
      ;;
    --repo)
      [ "$#" -ge 2 ] || die "--repo requires a git-common-dir path"
      has_repo_filter=1
      repo_filter="$2"
      shift 2
      ;;
    *) die "unknown option for prune: $1" ;;
    esac
  done

  root="$(state_root)"
  [ -e "$root" ] || [ -L "$root" ] || exit 0
  validate_existing_root "$root"

  if [ "$has_repo_filter" = 1 ]; then
    if [ -d "$repo_filter" ]; then
      repo_filter="$(cd -- "$repo_filter" && pwd -P)"
    fi
    repo_filter="${repo_filter%/}"
    [ -n "$repo_filter" ] || die "--repo cannot be filesystem root or empty"
  fi

  shopt -s nullglob
  for entry in "$root"/*; do
    [ ! -L "$entry" ] && [ -d "$entry" ] && [ -O "$entry" ] || continue
    name="$(basename -- "$entry")"
    [[ "$name" =~ ^[0-9a-f]{64}$ ]] || continue
    [ -f "$entry/gitdir" ] && [ ! -L "$entry/gitdir" ] || continue
    IFS= read -r recorded <"$entry/gitdir" || true
    case "$recorded" in
    /*) ;;
    *) continue ;;
    esac

    if [ "$has_repo_filter" = 1 ]; then
      case "$recorded" in
      "$repo_filter" | "$repo_filter"/*) ;;
      *) continue ;;
      esac
    fi

    if [ ! -d "$recorded" ]; then
      if [ "$dry_run" = 1 ]; then
        printf '[dry-run] would prune orphaned ship state: %s (gitdir gone: %s)\n' "$entry" "$recorded"
      else
        rm -rf -- "$entry"
        printf 'Pruned orphaned ship state: %s (gitdir gone: %s)\n' "$entry" "$recorded"
      fi
    fi
  done
}

[ "$#" -ge 1 ] || {
  usage >&2
  exit 1
}

cmd="$1"
shift

case "$cmd" in
-h | --help)
  usage
  exit 0
  ;;
dir) cmd_dir "$@" ;;
get-state) cmd_get_state "$@" ;;
set-state) cmd_set_state "$@" ;;
read-progress) cmd_read_progress "$@" ;;
write-progress) cmd_write_progress "$@" ;;
path) cmd_path "$@" ;;
clear) cmd_clear "$@" ;;
prune) cmd_prune "$@" ;;
*) die "unknown command: $cmd" ;;
esac
