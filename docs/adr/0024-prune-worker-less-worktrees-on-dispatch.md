---
type: ADR
title: Remove the task worktrees no pane uses on every dispatch
description: After each dispatch, spawn-repo-agent.sh runs prune-worktrees.sh, which removes every task worktree that no herdr pane has as its cwd, whether or not its work was merged; worktrees created in the last 10 minutes and all local branches are kept, and nothing is removed when herdr's pane list cannot be read.
status: accepted
last_modified: 2026-12-15
tags: [worktree, orchestrator, herdr, cleanup]
---

# ADR-0024: Remove the task worktrees no pane uses on every dispatch

## Status

Accepted. Replaces the "No automatic cleanup" non-goal of
`docs/design/worktrees.md` and the approval step of "Ownership and
cleanup" in `docs/design/orchestration.md`.

## Context

- Cleanup was left to the orchestrator after the human approved it, task
  by task. In practice it did not happen: on 2026-12-15 the lab held 38
  task worktrees without a worker, 24 of them for one Rust repository,
  and their `target/` directories took 288 GB of a 926 GiB disk.
- Workers are also started without a task, as standbys, so "the task is
  done" is not an event the orchestrator can wait for.
- A task worktree belongs to its worker (ADR-0002). Once no worker is
  there, nobody continues the work in it; the human's view is that it is
  no longer needed, merged into main or not.
- `herdr pane list` reports the `cwd` and `foreground_cwd` of every pane,
  agents and plain shells alike. A worktree that no pane has as its cwd,
  or as a directory above its cwd, has nobody working in it.
- `git worktree remove` can stop with "Directory not empty" after it has
  unregistered the worktree, leaving the files behind (seen twice on
  2026-12-15 with multi-GB worktrees).

## Decision

- `scripts/prune-worktrees.sh` removes every
  `<lab>/worktree/<repo>/task/<id>` that no pane in this herdr uses, with
  `git worktree remove --force --force`, then deletes whatever is left and
  runs `git worktree prune` in every base clone. Uncommitted changes and
  commits on a detached HEAD are removed with it.
- `spawn-repo-agent.sh` runs it after every local dispatch, once the new
  worker is in its pane. A prune that fails does not fail the dispatch: it
  prints `Prune incomplete: …`, a line that does not start with
  `Warning:`, `Error:` or `Note:`, so the orchestrator does not inspect the
  pane for it.
- Guards:
  - When `herdr pane list` fails or reports no pane, nothing is removed
    and the script exits 1: an unreadable list would make every worktree
    look unused.
  - A worktree created less than 10 minutes ago (`--min-age`; the mtime of
    its `.git` file, which git writes once) is kept, so a concurrent
    dispatch whose pane is not open yet keeps its worktree.
  - Local branches are kept: commits on a branch stay in the base clone,
    and the space they take is small.
  - Only this machine's lab is pruned; a dispatch on another machine runs
    that machine's own `spawn-repo-agent.sh`, which prunes there.
  - Only `task/<id>` worktrees are touched; worktrees `create-worktree.sh`
    made under a branch name are left alone.

## Consequences

- Disk use by task worktrees is bounded by the workers that are running,
  plus the worktrees created in the last 10 minutes.
- Closing a worker's tab, or letting its CLI exit and closing the pane,
  hands its worktree to the next dispatch for removal. Work that should
  survive has to be committed on a branch or pushed before that.
- A worker whose pane has moved its shell outside the worktree (both `cwd`
  and `foreground_cwd`) loses its worktree on the next dispatch.
- `scripts/prune-worktrees.sh --dry-run` lists what would go, for a check
  by hand.
