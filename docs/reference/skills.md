---
type: Reference
title: Agent Skills
description: The slash-command skills shipped in .agents/skills and what each one orchestrates.
status: current
last_modified: 2026-12-29
tags: [skills, workflow]
sources: [.agents/skills]
---

# Agent Skills

Skills live canonically in `.agents/skills/<name>/SKILL.md`. Codex, Devin,
and Antigravity read `.agents/skills` natively; Claude Code sees the same
set via the `.claude/skills` symlink.

| Skill | Purpose |
|---|---|
| `development` | Must-follow rules and workflow for changing herdr-worktree itself (replaces a root `AGENTS.md`, ADR-0005): work directly in this checkout on a feature branch — implement, test, commit, push, open a PR. Also routes other-repo work to `worktree-development`. |
| `worktree-development` | Orchestrator mode for every other repository: confirm agent kind + repo with the user, then dispatch via `spawn-repo-agent.sh --reply-lang <human's language>` — a single call that goes all the way to a spawned worker in a fresh detached task worktree (one workspace per repo, one tab per task; task text optional — an idle spawn gets a standby prompt and is tasked later). `--machine <label>` dispatches on another herdr machine (dev container, SSH host). Every dispatch also removes the task worktrees no pane uses (ADR-0024). Never stops at bare worktree creation; reports to the user in natural language, never raw commands to run. See `orchestration.md`. |
| `herdr-control` | Orchestrator mode for running workers: resolve the human's description of a worker (task, repo, name) to a pane with `list-workers.sh`, then focus it, relay an instruction (in English, after checking its state: a busy worker gets it queued and read at its next step, never waited on; a blocked worker's question goes to the human; ADR-0023), report status, or interrupt. Closing a finished worker (only with the human's approval) releases its worktree to the next dispatch's prune. Asks when several workers match. Workers on other machines are listed as `<machine>/<pane>` and driven with `herdr --machine <machine>`. Workers on machines a plugin provides are driven with `herdr --machine <label>`; managing those machines is the plugin's skill. Waits for a worker to finish match `idle`, `done` (finished, not yet seen) and `blocked`. Language rule: think in English, reply in the human's language. |
| `worker-coordination` | Orchestrator mode for several workers on one long-running goal: a file inbox and `wait-workers.sh` so reports wake the orchestrator (ADR-0025), standing rules and one shared record for all workers, an independent attacker for expensive mistakes, lock-file lanes for heavy commands, a merge queue, and what to report to the human. One instruction to one worker stays with `herdr-control`. |
| `instance-from-repo`, `instances` | Shipped by the `instances` plugin (`plugins/instances/skills/`) and linked as `.agents/skills/plugin-instances-<name>` while it is enabled (ADR-0019): building the best-fitting instance for a repository, and managing the plugin's machines. |
| `git-operations` | Git discipline for herdr-worktree development only: clone via `gh`, branch from latest `main`, commit/PR conventions, PATCH-based PR edits. Used from `development`. |
| `workflow-shell-test` | Extract testable shell logic from GitHub Actions workflows and cover it with BATS. |

## Design intent

Skills encode *procedures* the orchestrator follows; they assume the
calling agent already sits at the lab root. A dispatched worker does **not**
receive these skills — it only sees the target repo's own `AGENTS.md`,
`.agents/skills`, and conventions.

## Frontmatter

Skills carry only `name` + `description`. `allowed-tools` is
deliberately unset: the spec field is experimental and tool
vocabularies/semantics differ per agent — Claude treats it as per-turn
pre-approval (not a restriction), Devin accepts a small lowercase tool
set, Antigravity uses its own `tools:` field, and Codex ignores
everything past `name`/`description`. Skill metadata enforces no
restrictions; herdr-worktree has no guard hooks (ADR-0007).
