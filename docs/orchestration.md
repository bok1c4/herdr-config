# Orchestration: splitting work across agents and machines

Rules:

- One task = one branch = one git worktree = one agent. Never two agents in one checkout.
- Code moves between machines only through git (push to GitHub, pull on the other side). No shared drives.
- Every machine clones repos under `~/code/<repo>`; worktrees go to `~/code/<repo>-wt/<branch>`.
- Placement: OS-specific work on the matching machine; otherwise spread across machines that are online; the screen you sit at hosts the lead agent.

Roles (`core/templates/`, run with `hc run <role> "<task>"`, add `--on <machine>` for another machine): `planner`, `implementer`, `reviewer`, `tester`. All start `claude --dangerously-skip-permissions`; children report back with `hc send` to the address in the `reach` tag of their task.

Commands: `herd status`, `herd dispatch <machine> <role> <repo> <branch> "<task>"`, `herd fanout <tasks.md> [machines...]`, `herd config apply|capture`.

`tasks.md`: one task per line, `- <branch>: <task text>`, where `<branch>` matches `[a-z0-9][a-z0-9-]{0,31}`.
