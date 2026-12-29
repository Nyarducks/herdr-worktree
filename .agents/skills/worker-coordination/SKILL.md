---
name: worker-coordination
description: Coordinate several dispatched workers on one long-running goal — a report inbox that wakes the orchestrator, standing rules for every worker, shared server load, a merge queue, an independent attacker, provisional decisions, and status reports to the user. Use when two or more workers run toward the same goal, when the user leaves workers running for hours ("let them carry on", "I'm away, handle it"), when workers must report back on their own, or when their builds overload the machine. For one instruction to one worker use herdr-control; to start a worker use worktree-development.
---

# Worker coordination (several workers, one goal)

The orchestrator decides, relays and reports; the workers do the work.
Dispatch with `worktree-development`, prompt and read panes as in
`herdr-control` — its rules (English prompts, no bare `--wait`, never
answer a permission dialog) hold here too.

## 1. Set up the inbox

Workers have no reporting protocol of their own, and prompts sent to the
orchestrator's pane collide with the user typing there. Give each worker
this once, with `<inbox>` an absolute directory in your scratchpad:

> Report blockers, decisions, security concerns and finished work as
> files in `<inbox>`: write `<pane>-<HHMMSS>.tmp`, then rename it to
> `.md`. Never send anything to the orchestrator's pane. No routine
> progress, no secrets. Do not wait for a reply; an answer arrives as a
> prompt.

Then run the watch **as a background command** and end your turn:

```bash
scripts/wait-workers.sh --inbox <inbox>              # wakes you on a message
scripts/wait-workers.sh --inbox <inbox> w2:p3 w2:p4  # also when a worker stops or blocks
```

On each wake-up: read the output, start the same watch again in the same
turn, act, and report only what the user needs. One watch per inbox — two
would each take part of the messages. A worker that finished and has
nothing left to do must be taken off the pane list, or it ends every
wait.

Anything else you promise to look at (a time, a deployment, a limit)
needs its own background watch, started in the turn you promise it.

## 2. Give every worker the same standing rules

Send them once, and again when the user changes one. Quote the user's
words verbatim beside your interpretation; the quote settles disputes.

- **Goal and order of work** — what comes first when two things compete.
- **Provisional decisions** — do certain work first; where the spec is
  unclear, decide, go on, and record it as "waiting for approval" with
  the reason and the alternative. Do not stop to ask. The user's answer
  there is an instruction.
- **One shared record** — a single document for all workers: findings,
  dead ends, open defects, decisions. No second list. It holds no secrets.
- **Limits** — what nobody may do (production, real money, other
  people's data). A denied permission is reported, never worked around.

When the user corrects how you work, change the standing rule and tell
every worker in the same turn; save it to memory if it outlives the task.

## 3. Divide the work

- One owner per area and per file set. Say who owns what, so that two
  workers do not fix the same thing.
- Where a mistake is expensive, name one worker as **attacker**: it
  writes no fixes and tries to break the finished ones. Give it the
  commit and the rule that must hold, not the author's reasoning.
- What the attacker finds goes back to the author; the new commit is
  attacked again. A result counts only for the exact commit it was run on.
- Let workers talk directly for handovers (SHA, conflict, test case).
  Decisions go through you.

## 4. Share the machine

Every worker builds and tests on the same host, often beside CI runners.
Watch `uptime` and `df -h`; when the load passes the core count, tell
all of them to:

- run heavy commands (full test suites, compilers, provers, batches)
  through a lock file per lane, at low priority:
  `flock <lane>.lock nice -n 19 <command>`, never nested;
- keep separate lanes for work that would block the rest, and one for
  jobs a merge waits for;
- test only the affected packages while iterating and run the full suite
  once before the push; give every batch a timeout;
- keep one build cache per worker and clean it by size, not after each
  run: a cold cache costs more than the disk it saves.

Workers also share one usage limit. Decide early at which level they
stop at a clean point, and which work goes on.

## 5. Keep merges moving

- Whether agents may merge is the user's decision, per repository. If
  not, hand over the finished PRs. If yes, merge each PR as soon as its
  checks pass and report it afterwards; a pile of open PRs is a problem
  to solve, not a state to report.
- One worker keeps the queue. The first complete PR goes in first; the
  others take it in and re-run only what both sides touched.
- Do not invent freezes, quiet hours or approval steps. If timing
  matters, say what it costs and go on.
- After a merge that deploys, compare the state that matters before and
  after, and look at the logs once more later.

## 6. Report to the user

- Lead with what changed for them. Leave out worker chatter, repeated
  "no change" and internal ids they cannot use.
- Check before you state: a worker's report is a claim, and a PR number
  is not its content. Correct a wrong statement in the next message.
- Say "not achieved" when a goal is not achieved. Never lower a goal the
  user set.
- Ask only for decisions that are the user's. When they are away, use
  the channel they gave you, only for decisions, serious defects and big
  results. Its URL or token stays in a mode-600 file outside every
  repository and is never passed to a worker.

## 7. Finish

Before a worker is closed: its work is pushed or merged, its worktree is
clean, its background jobs are stopped. Closing the tab releases the
worktree to the next dispatch's prune, so ask the user first unless they
have allowed it. Stop your own watches last.
