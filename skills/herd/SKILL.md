---
name: herd
description: Use when syncing Herdr config between machines or splitting work across branches and machines with the herd command (dispatch, fanout, status, config apply/capture). Use it to delegate planner/implementer/reviewer/tester agents on this or another machine.
---

# herd: Herdr config sync and multi-machine delegation

`herd` is a thin bash wrapper over `hc` (see the `herdr-core` skill). Roles are `hc` templates: `planner`, `implementer`, `reviewer`, `tester` (`hc templates`). Run one directly with `hc run --bg --name <branch> --cwd <dir> <role> "<task>"`, add `--on <machine>` for another machine.

## Commands

| Command | What it does |
| --- | --- |
| `herd config apply [--headless]` | Install the repo's app config, core config, role templates and Claude skills on this machine. `--headless` skips the app config. |
| `herd config capture` | Copy this machine's live app settings and keys back into the repo. |
| `herd sync` | Pull the repo and apply the config. |
| `herd status` | Every machine from `hc machine ls` plus local, with live agents and status icons. |
| `herd dispatch <machine> <role> <repo> <branch> "<task>"` | On that machine: `git fetch`, create the worktree (a branch that exists only as `origin/<branch>` is checked out tracking it), then start the agent in it. |
| `herd fanout <tasks.md> [machines...]` | Dispatch every task in a tasks.md, round-robin over online machines. A task moves to the next machine only when one is offline or lacks the repo; a task whose worktree already exists is reported as `<branch> already dispatched on <machine>`, so re-running a tasks.md does not duplicate agents. |
| `herd register <name> <user> <os>` | Add a machine to `machines.txt` (name `[a-z0-9-]{1,32}`, os `windows`/`macos`/`linux`). |

`sync`, `status`, `dispatch`, `fanout`, `register` are part of the interface; use `herd` with no arguments to see which exist on this machine.

## Machine names

`<machine>` is a name from `machines.txt` (as shown by `hc machine ls`), or `local` for the machine you are on. This machine's own name (`herd-self`) also means `local`, so `herd dispatch desk-win ...` works on desk-win itself. Without machine arguments `herd fanout` uses `local` plus every machine in `hc machine ls`.

## tasks.md

One task per line: `- <branch>: <task text>`. `<branch>` matches `[a-z0-9][a-z0-9-]{0,31}` and is also the agent name.

## Rules

- One task = one branch = one git worktree = one agent. Never two agents in one checkout.
- Code moves between machines only through git (push to GitHub, pull on the other side). No shared drives.
- Repos live at `~/code/<repo>`; worktrees at `~/code/<repo>-wt/<branch>`.
- Placement: OS-specific work goes to the matching machine; otherwise spread over machines that are online; the screen you sit at hosts the lead agent.
- Always start agents with `--bg`, give them a name and an exact scope, and do not let them start sub-agents unless you assign it.
- Typical flow: run `planner` to produce tasks.md, `herd fanout tasks.md`, `hc wait --children all`, read each report, then `reviewer`/`tester` per branch, merge through git.
