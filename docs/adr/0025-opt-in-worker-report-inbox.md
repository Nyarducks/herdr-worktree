---
type: ADR
title: Let workers report through a file inbox when several run toward one goal
description: Monitoring stays pull-based for a single dispatch; for long work with several workers the orchestrator hands them a directory to drop report files in and waits on it with wait-workers.sh in the background, because prompts into the orchestrator's pane collide with the human's typing and a finished turn is not a finished task.
status: accepted
last_modified: 2026-12-29
tags: [orchestrator, worker, herdr, monitoring]
---

# ADR-0025: Let workers report through a file inbox when several run toward one goal

## Status

Accepted. Adds to the pull-based monitoring of ADR-0003; a single
dispatch works as before.

## Context

- Workers carry no reporting protocol; the orchestrator waits for `idle`,
  `done` or `blocked` with `herdr agent wait`. With several workers over
  hours this wakes it at the end of every turn, although the worker often
  only waits for its own background jobs, and it says nothing about what
  was found.
- Workers told to report by `herdr agent prompt` write into the pane the
  human types in, so both texts interleave.
- An orchestrator CLI is woken by the exit of a background command.

## Decision

- A report is a markdown file in a directory the orchestrator names. The
  writer creates `<name>.tmp` and renames it to `<name>.md`, so a
  half-written report is never read.
- `scripts/wait-workers.sh` blocks until a report arrives, or until a
  listed pane is gone, blocked, or stopped without background shells. It
  prints the event, moves read reports to `read/`, and exits; the
  orchestrator starts it again after each event.
- The protocol is opt-in and lives in the `worker-coordination` skill, not
  in the dispatch preamble: a worker for a single task needs none.

## Consequences

- Reports survive a restart of the orchestrator: unread files wait in the
  inbox.
- Writer and reader must share a filesystem; workers on other machines are
  still monitored by pulling.
- Whether a worker has background shells is read from its screen, as
  Claude Code prints it. For another CLI an idle worker counts as stopped
  after the quiet period, which wakes the orchestrator too early, not too
  late.
- Only one wait may run per inbox: two would each take part of the
  reports.
