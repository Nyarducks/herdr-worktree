#!/usr/bin/env bash
# Usage: prune-worktrees.sh [--dry-run] [--min-age <minutes>]
#
# Removes the task worktrees no herdr pane is using (ADR-0024): every
# <lab>/worktree/<repo>/task/<id> whose path is not the cwd (or the
# foreground cwd) of any pane in this herdr, nor a directory above one. A
# worktree without a pane has no worker, so it is removed whatever it holds:
# uncommitted changes and commits on a detached HEAD go with it. Local
# branches are kept, so commits on a branch stay in the base clone.
#
# Guards:
#   - herdr must answer `pane list` with at least one pane (the caller's own);
#     otherwise nothing is removed and the script exits 1 — an unreadable
#     list would make every worktree look unused.
#   - a worktree created less than --min-age minutes ago (default 10) is
#     kept: a concurrent dispatch may not have opened its pane yet. Its age
#     is the mtime of its .git file, which git writes once when it adds the
#     worktree (the directory's mtime when there is none).
#   - only this machine's lab: other machines prune their own on dispatch.
#   - task/<id> worktrees only; worktrees made by create-worktree.sh under
#     a branch name (worktree/<repo>/feat/...) are never touched.
#
# `git worktree remove --force --force` runs first; whatever it leaves (it
# can stop on "Directory not empty") is deleted, and every base clone gets
# `git worktree prune` so no stale entry stays behind.
#
# Prints one line per removed worktree (`Removed worktree: <path>`, or
# `Would remove: <path>` with --dry-run). Exits 1 when the pane list cannot
# be read or a worktree could not be removed.
#
# The lab root is WORKTREE_LAB_DIR, else the nearest directory at or above
# this checkout holding repos/ (scripts/lib/lab.sh).

readonly DEFAULT_MIN_AGE=10

usage() {
  echo "Usage: $0 [--dry-run] [--min-age <minutes>]" >&2
  exit 1
}

# pane_cwds — the cwd and foreground cwd of every pane in this herdr, one
# per line. Returns 1 when herdr does not answer with at least one pane.
pane_cwds() {
  local panes
  panes="$(herdr pane list 2>/dev/null)" || return 1
  jq -er '
    .result.panes
    | if type == "array" and length > 0 then . else error("no panes") end
    | .[] | (.cwd // empty), (.foreground_cwd // empty)' <<< "${panes}" 2>/dev/null
}

# in_use <worktree> <cwds> — true when a pane's cwd is the worktree or lies
# inside it.
in_use() {
  local wt="$1" cwd
  while IFS= read -r cwd; do
    [[ "${cwd}" == "${wt}" || "${cwd}" == "${wt}/"* ]] && return 0
  done <<< "$2"
  return 1
}

# is_new <worktree> <minutes> — true when the worktree was created less
# than <minutes> ago.
# BSD find matches a file of this minute with `-mmin -0`, so 0 is decided
# here (ADR-0011).
is_new() {
  [[ "$2" -gt 0 ]] || return 1
  local marker="$1/.git"
  [[ -e "${marker}" ]] || marker="$1"
  [[ -n "$(find "${marker}" -maxdepth 0 -mmin "-$2" 2>/dev/null)" ]]
}

# remove_worktree <worktree> — unregister it from its base clone and delete
# the directory. Returns 1 when the directory is still there.
remove_worktree() {
  local wt="$1" common
  # only a worktree's own .git file is asked: in a directory without one,
  # git would walk up to whatever repository holds the lab
  if [[ -f "${wt}/.git" ]] &&
    common="$(git -C "${wt}" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)"; then
    git --git-dir="${common}" worktree remove --force --force "${wt}" > /dev/null 2>&1 || true
  fi
  [[ -e "${wt}" ]] && rm -rf "${wt}"
  [[ ! -e "${wt}" ]]
}

main() {
  local dry_run=0 min_age="${DEFAULT_MIN_AGE}"
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --dry-run) dry_run=1; shift ;;
      --min-age) min_age="${2:-}"; shift 2 || usage ;;
      --min-age=*) min_age="${1#*=}"; shift ;;
      *) usage ;;
    esac
  done
  [[ "${min_age}" =~ ^[0-9]+$ ]] || {
    echo "Error: --min-age must be a whole number of minutes (got: ${min_age})." >&2
    exit 1
  }

  command -v herdr > /dev/null 2>&1 || {
    echo "Error: herdr not found on PATH; nothing removed." >&2
    exit 1
  }

  local script_dir lab
  script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
  # shellcheck source=scripts/lib/lab.sh
  source "${script_dir}/lib/lab.sh"
  lab="$(hw_lab_dir "$(dirname "${script_dir}")")"
  # herdr reports physical paths (macOS /var -> /private/var)
  lab="$(cd "${lab}" 2>/dev/null && pwd -P)" || {
    echo "Error: lab directory not found: ${WORKTREE_LAB_DIR:-}" >&2
    exit 1
  }

  local cwds
  cwds="$(pane_cwds)" || {
    echo "Error: could not read herdr's panes; nothing removed." >&2
    exit 1
  }

  local wt failed=0
  shopt -s nullglob
  for wt in "${lab}"/worktree/*/task/*/; do
    wt="${wt%/}"
    in_use "${wt}" "${cwds}" && continue
    is_new "${wt}" "${min_age}" && continue
    if [[ "${dry_run}" -eq 1 ]]; then
      echo "Would remove: ${wt}"
    elif remove_worktree "${wt}"; then
      echo "Removed worktree: ${wt}"
    else
      echo "Error: could not remove ${wt}" >&2
      failed=1
    fi
  done

  if [[ "${dry_run}" -eq 0 ]]; then
    local repo
    for repo in "${lab}"/repos/*/; do
      git -C "${repo}" worktree prune 2> /dev/null || true
    done
  fi
  return "${failed}"
}

# Run only when executed: tests source this file to call its functions.
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  main "$@"
fi
