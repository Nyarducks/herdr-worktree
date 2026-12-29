---
type: Design Doc
title: herdr-worktree
description: Why herdr-worktree exists, what it does, and how the parts fit together — the entry point to docs/design/.
status: current
last_modified: 2026-12-15
tags: [overview, architecture, design]
sources: [docs/design]
---

# Overview

## Goal

Enable safe, concurrent development across multiple repositories from a
single terminal, orchestrated through herdr.

- One task = one isolated `git worktree`, started from the remote's `main`
  (`master` when a repository has no `main`); the base clone is never edited.
- A human talks to one **Orchestrator**; real work runs in separate
  **Worker** agent processes.
- Each worker operates inside the target repository, so that repo's own
  `AGENTS.md` and skills load — workers need no knowledge of herdr-worktree.

## Non-Goal

- The orchestrator does **not** perform delegated work on other
  repositories in-process — it manages workspaces, workers, and status
  reporting. The single exception is development of the herdr-worktree
  repo itself, which the orchestrator does directly in this checkout on
  a feature branch (see the `development` skill, ADR-0006).
- The orchestrator does **not** autonomously decompose the human's
  requirements and drive workers in a development loop — dispatch happens
  per explicit request.
- Workers are **not** injected with this project's rules or
  project-level skills — herdr-worktree must not leak side effects into the
  worker's repo; only the target repo's own conventions apply. That is
  why herdr-worktree has no root `AGENTS.md`/`CLAUDE.md`: agents such as pi
  load context files from every parent directory of a worktree
  (ADR-0005).
- No OS-level confinement of workers — they run unconfined (ADR-0007).
- No worker→orchestrator reporting protocol — monitoring is pull-based
  via herdr.
- No support for SSH git remotes — herdr-worktree clones and pushes over
  HTTPS via `gh`.

## Requirements

- Multiple tasks, possibly in different repositories, run concurrently
  without branch/index collisions.
- Repository-specific conventions (`AGENTS.md`, `.agents/skills`) apply
  inside the worker's own repo.
- The human can observe and steer each worker through herdr (tabs, panes,
  prompts) from one terminal.

## Background

Coding agents are typically run in one repo checkout at a time. Parallel
tasks on a shared checkout collide on branch state and uncommitted files;
separate clones waste setup and lose a shared base. Worktrees solve the
git side cheaply. Herdr already provides the UX for running many agent
processes (workspaces, tabs, panes); what's missing is the glue that binds
each agent to an isolated worktree. herdr-worktree is that glue.

## High-level architecture

```mermaid
flowchart TB
    Human[Human] -->|task request| Orch[Orchestrator<br/>agent at lab root]

    subgraph Lab["Lab root"]
        Repos["repos/&lt;repo&gt;/<br/>base clones (read-only)"]
        subgraph WT["worktree/"]
            WTA["&lt;repo&gt;/task/&lt;uuid-a&gt;"]
            WTB["&lt;repo&gt;/task/&lt;uuid-b&gt;"]
        end
    end

    Orch -->|create-worktree.sh| WT
    Orch -->|spawn + monitor| Herdr

    subgraph Herdr["herdr (one terminal session)"]
        WS["workspace per repo"]
        T1["tab: task A<br/>worker"]
        T2["tab: task B<br/>worker"]
        WS --- T1
        WS --- T2
    end

    T1 -.->|cwd| WTA
    T2 -.->|cwd| WTB
    WTA -->|shared .git| Repos
    WTB -->|shared .git| Repos
```

## Directory layout

```
<lab root>/
├── repos/<repo>/                    # Base clones — read-only, never edited
├── worktree/<repo>/<branch>/        # Active worktrees — all edits happen here
├── scripts/                         # Scripts + git hooks
├── .agents/                         # canonical skills + Antigravity config
├── .claude/                         # Claude Code config (skills → symlink)
├── docs/design/                     # design docs (OKF v0.2)
├── docs/adr/                        # architecture decision records
└── tests/                           # shell test suites
```

Two topologies are supported: **split** (`<lab>/repos` and
`<lab>/worktree` next to the checkout under a shared lab root) and
**nested** (the checkout is itself the lab root). See
[worktrees.md](worktrees.md).

## Components

| Component | Responsibility | Doc |
|---|---|---|
| Orchestrator | Receives the human's request, dispatches workers, reports worker status on request. Implements only herdr-worktree itself, in this checkout on a feature branch (`development` skill) | [orchestration.md](orchestration.md) |
| Worker | Executes the task inside its assigned worktree; may use repo-local and global skills; runs unconfined | [orchestration.md](orchestration.md) |
| Lab and worktrees | Base clones under `repos/`, one worktree per task under `worktree/`, the base branch, git hooks | [worktrees.md](worktrees.md) |
| Agent CLIs | Launching each supported CLI with its model and effort, pre-answering first-run dialogs, startup and prompt recovery | [agent-clis.md](agent-clis.md) |
| Skills | How the orchestrator is instructed: skills instead of root context files, each skill's role, plugin skills | [skills.md](skills.md) |
| Scripts | `setup-repo`, `create-worktree`, `spawn-repo-agent`, `list-workers`, `wait-workers` and the `scripts/lib` modules | [../reference/scripts.md](../reference/scripts.md) |
| Plugins | Optional extensions behind a four-call contract (describe, machines, ensure, exec); core works alone | [plugins/](plugins/README.md) |
| Instances (plugin) | Dev containers (one environment per container with its own herdr server) and remote hosts in a git-ignored manifest | [plugins/instances/](plugins/instances/README.md) |
| Quality | bats tests, coverage and docs-freshness gates, lint, CI | [quality.md](quality.md) |

## Security posture

- Nothing is confined: neither the orchestrator nor the workers run
  under a sandbox or guard hooks (ADR-0007). Each agent runs
  with its own permission mode; the rules in the `development` skill are
  conventions, not enforced.

## Testing

```bash
bats --recursive tests/                               # shell tests
```

How the suites, gates and CI fit together: [quality.md](quality.md).

## References

- herdr — terminal workspace manager for agent processes
- git worktree — https://git-scm.com/docs/git-worktree
- Google Open Knowledge Format v0.2 — frontmatter convention used in `docs/`

## In this directory

| Doc | Contents |
|---|---|
| [orchestration.md](orchestration.md) | How to ask the orchestrator to run workers — single-call dispatch via `spawn-repo-agent.sh` (task optional) with prompt-stall recovery; lifecycle, monitoring, language contract, natural-language steering of running workers (prompts to a busy worker are queued, never waited on), ownership, cleanup by pruning worker-less worktrees on every dispatch |
| [worktrees.md](worktrees.md) | The lab (nested and split), importing repositories, the base branch, task worktrees and their pruning, git hooks |
| [agent-clis.md](agent-clis.md) | Per-CLI launch flags, model and effort pass-through and the catalog cache, first-run trust, startup failure detection, prompt recovery, the worker's naming and language contract |
| [skills.md](skills.md) | Skills instead of root context files, each core skill's role and hand-offs, plugin skills, the language contract |
| [plugins/](plugins/README.md) | Why plugins, who does what, enabling, the contract (version 1), plugin skills, testing, adding a plugin |
| [plugins/instances/](plugins/instances/README.md) | The instances plugin's architecture: manifest and labels, containers (image, ssh, state volume, Sysbox, `/nix`), remote hosts, security, the TypeScript structure |
| [quality.md](quality.md) | bats tests and stubs, sourceable scripts and modules, the plugin's tests, coverage/docs/lint gates, hooks, CI, Dependabot |

Fact inventories (config tables, script/skill lists) live in
[../reference/](../reference). Decision records live in
[../adr/](../adr).

## Notes

Design docs describe *what* and *why*; implementation detail lives in the
code, which agents can read directly. Keep docs at the level of invariants
and intent — detailed specs rot faster than they help. All docs here use
OKF v0.2 frontmatter; each doc's `sources:` list declares the files it is
derived from and CI fails a PR that changes a source without the doc
(`scripts/check-docs-stale.sh`; see `CONTRIBUTING.md`).
