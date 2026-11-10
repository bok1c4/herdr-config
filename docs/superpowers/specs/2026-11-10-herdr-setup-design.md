# Herdr multi-machine setup: design

Date: 2026-11-10
Owner: bok1c4

## Intent

Boris runs coding agents and does daily work across several machines:

| Name | Hardware / OS | Role |
|---|---|---|
| `desk-win` | Desktop, Windows 11 (dual boot) | main workstation |
| `desk-linux` | Same desktop, Ubuntu (dual boot) | main workstation |
| `mac` | Laptop, macOS | portable client and agent host |
| (future) | VMs, cloud boxes, homelab servers | added later with one script |

He wants one Herdr setup that:

1. Looks and feels like his own terminal world: the Gruvbox-dark, JetBrains Mono, tmux/lualine look of his portfolio (bok1c4.com, repo `bok1c4/prtf`) and his Neovim (LazyVim, gruvbox-material, transparent).
2. Has keybinds that fit LazyVim, Vim and tmux habits and never fight Neovim.
3. Connects every machine, so any screen sees and steers agents on any other machine.
4. Lets work be split across machines and run as orchestrated agents (lead agent hands tasks to role agents, each in its own git worktree).
5. Moves to a new device with one setup command: same look, keys, roles and machine list.
6. Shows agent state at a glance with clear icons (working, blocked, done, idle, error).

### Anti-goals

- Anything that breaks LazyVim keys inside terminals (Alt+h/j/k/l line moves, Ctrl+h/j/k/l split jumps).
- A look that resembles a stock desktop app (rounded cards, sans-serif UI font, soft colors).
- Secrets (private keys, tokens) in the config repo.
- Editing Herdr's shipped layouts or mods in place (Herdr overwrites them on update).

## Product facts the design rests on

Verified on desk-win on 2026-11-10:

- **Herdr app** (`herdr-app` 0.1.13): the desktop GUI. Home folder `~/.config/herdr-app` (on Windows too: `C:\Users\<user>\.config\herdr-app`; `HERDR_APP_HOME` overrides). Everything is files, hot-reloaded: `keys.json`, `settings.json`, `layouts/<name>.json`, `themes/<name>.json`, `mods/<name>/` (gpui-kit JavaScript panels), `programs.json`. Its own `AGENTS.md` in that folder is the authoritative reference and is rewritten each start; `herdr-app --skill` and `herdr-app commands` give the rest.
- **herdr-core** (`hc` 0.1.18): runs every terminal and agent; keeps them alive when the window closes. Config `~/.config/herdr-core/config.toml`; role templates `~/.config/herdr-core/templates/<name>.md` (frontmatter `name`, `description`, `command`; body = instructions). `hc --skill` is its manual.
- **Machines**: `hc machine add <ssh-target> [--name N] [--install]` over plain OpenSSH (or `--via <cmd>`). No Herdr port or token. Each machine runs its own core; the app shows every added machine's spaces grouped by machine, and the agents list covers all machines. `hc run --on <machine>`, `hc exec --on`, `hc file read|write|edit --on` work across machines. The machine list lives in the core's data dir (Windows: `%LOCALAPPDATA%\herdr-core\default`), **not** in a config file, so it must be re-created on each device by script.
- **Agents** live on the machine that runs them. Any device that has added that machine sees them live. Nothing about agents needs copying between devices.
- **Keys**: `keys.json` sections `global`, `terminal`, `layout:<name>`, `mod:<name>`; single chords only (no tmux-style prefix); several keys may map to the same action. No keyboard pane-resize command exists (mouse drag only). Escape hatch `ctrl-alt-shift-escape` resets layout and keys.
- **Windows over SSH**: if an SSH login is elevated (admin user), hc may refuse to start a core that would block the desktop session; opening Herdr on desk-win (or `hc server start` in a normal terminal) first fixes it. Windows OpenSSH has no control-socket reuse.
- desk-win: Boris's Windows account is in Administrators (UAC-filtered), so SSH logins are elevated and use `C:\ProgramData\ssh\administrators_authorized_keys`. Keyboard: en-GB locale with the US layout (00000409), so punctuation bindings exist as written on Windows.
- Herdr docs warn: agents running behind tmux inside a Herdr pane are not detected.
- The older terminal product `herdr` (TOML config, `herdr --remote`) is a different program and is out of scope.

## Decisions (made by Boris)

1. **Dual boot**: two separate machine entries, `desk-win` and `desk-linux`. Only the booted one is online. Work moves between them through git (GitHub).
2. **Network**: Tailscale on every machine; MagicDNS names = machine names above. Boris creates the account and signs in on each device.
3. **Platforms**: setup must work on Windows, macOS and Linux (Ubuntu); this Windows box is just where it starts.
4. **Laptop**: macOS (`mac`).
5. **Cloud**: none today. The Linux bootstrap must make adding one later a single command; nothing in the design depends on an always-on machine.
6. **Config home**: new private GitHub repo `bok1c4/herdr-config`.
7. **Agents**: Claude Code fills every role.
8. **Keybinds**: pane focus on Ctrl+Shift+h/j/k/l (scheme below).
9. **Look**: as in the approved mockup, `docs/mockup.html` (Gruvbox, JetBrains Mono, tmux tabs, `┤ title ├` panes, lualine status bar, status icons below). Pane contents in the mockup are illustrative. Herdr's pane header is its own strip, so `┤ title ├` is drawn as the header text on a strip that visually continues the border, not as an overlap.
10. **tmux**: stays for plain SSH sessions; never auto-starts inside Herdr.
11. **Agent permissions**: role agents skip all permission prompts (`claude --dangerously-skip-permissions`). Boris accepted the risk that a confused agent can run any command on its machine. Mitigations the builder keeps: each agent works only in its own worktree, templates state the scope, and nothing secret sits in the config repo.
12. **Windows autostart**: herdr-core starts when Boris logs in to Windows (a per-user startup entry running `hc server start`, no admin needed), so desk-win accepts SSH from the Mac without opening Herdr first.
13. **Mac**: Apple Silicon (official release builds, auto-update works).
14. **Mac keyboard**: US/ABC layout, so `alt-*` bindings work through Option as on Windows; keep Herdr's `option_as_alt` default (`auto`) unless testing shows otherwise. Builder checks whether macOS Mission Control shortcuts take `ctrl-1..9` / `ctrl-left/right` and says so in the hand-over instead of changing system settings.

## Design

### 1. Repo layout (`bok1c4/herdr-config`)

```
herdr-config/
  app/                      -> ~/.config/herdr-app/
    keys.base.json          shared bindings
    keys.windows.json       per-OS overlay (copy/paste etc.)
    keys.macos.json
    keys.linux.json
    settings.json
    themes/gruvbox-bok1c4.json
    layouts/bok1c4.json, bok1c4.svg
    mods/bok1c4-*/          cloned + restyled shipped mods
  core/                     -> ~/.config/herdr-core/
    config.toml
    templates/planner.md implementer.md reviewer.md tester.md
  machines.txt              name  user  os   (one per line; the SSH
                            config block is generated from it, Host = name)
  ssh/authorized_keys       each device's PUBLIC key
  skills/                   Claude Code skills (from hc --skill, herdr-app --skill)
  shell/herdr-guard.sh      tmux guard for bash/zsh
  bin/herd                  bash helper (see 6)
  install.sh                macOS + Linux bootstrap
  install.ps1               Windows bootstrap
  docs/
```

**Sync model (my call):** copy, not symlink (Windows symlinks need admin/dev mode, and Herdr's file watching through links is unverified). `herd config apply` copies repo -> live folders and builds `keys.json` = base + OS overlay. `herd config capture` copies live -> repo for files changed in the app (settings, keys), so edits made through the UI can be committed. Never synced: `view.json`, `shared.json`, `data/`, `seen.json`, `installed.json`, `window*.json`, `layouts/.state/`, `*.error`.

Paths per OS: the app home is `~/.config/herdr-app` everywhere (verified on Windows). The core config dir is `~/.config/herdr-core` on macOS/Linux but `%APPDATA%\herdr-core` on Windows (per `hc --skill`); templates live beside `config.toml`. `apply` resolves both per OS.

**Keeping devices in step (my call):** `herd sync` = `git pull` + `herd config apply` + install `ssh/authorized_keys` + `hc machine add` for every reachable machine in `machines.txt` that is not yet added. Run it on existing devices after a new device joins, or any time. Existing devices do not discover new ones by themselves. Every device has GitHub write access through `gh auth login` (Boris already uses gh), so a new device's bootstrap appends its own line to `machines.txt` and its public key to `ssh/authorized_keys`, then commits and pushes.

### 2. Bootstrap (`install.sh` / `install.ps1`)

Idempotent; safe to re-run. Run on the device itself, after `gh auth login` and cloning the repo. `install.sh --headless` is the core-only mode for servers, VMs and cloud boxes (no desktop app, no look files; core, templates, keys, Claude Code, machine registration only). Steps:

1. Check/install prerequisites: git, gh (and `gh auth login`, which also gives agents push access), Tailscale (print the download link and wait if missing; do not automate sign-in), OpenSSH client.
2. Install Herdr app + herdr-core for the OS if missing (builder: find the official app installer per OS on herdr.dev; the TUI `install.sh` is a different product).
3. Install Claude Code if missing; remind Boris to sign in.
4. Ensure this device has an ed25519 SSH key; print its public key and add it to `ssh/authorized_keys` in the repo.
5. Install `authorized_keys` and enable the SSH server:
   - Linux: `openssh-server`, key-only auth.
   - macOS: Remote Login (needs Boris: System Settings or `sudo systemsetup -setremotelogin on`).
   - Windows: OpenSSH Server capability + service + firewall rule limited to the Tailscale interface; admin users' keys go in `C:\ProgramData\ssh\administrators_authorized_keys`. These need an elevated shell, so the script prints the exact commands and Boris runs them.
6. Write the SSH config block generated from `machines.txt` into `~/.ssh/config` (marker-delimited block, replaced on re-run).
7. `herd config apply`.
8. For every line in `machines.txt` except this device: `hc machine add <target> --name <name> --install`; skip with a warning when offline (`herd sync` retries later). desk-win and desk-linux are never online together, so they never add each other; that is accepted (decision 1). Machines that are added but offline show dimmed; machines never added simply don't appear.
9. Install the tmux guard into `.bashrc`/`.zshrc` (mac/linux).
10. Install the Claude Code skills.
11. Print a check list: `ssh <each> hc --version`, `hc machine ls`.

### 3. Look

Palette (from `prtf/app/globals.css`): bg0_h `#1d2021`, bg0 `#282828`, bg1 `#3c3836`, bg2 `#504945`, bg3 `#665c54`, fg1 `#ebdbb2`, fg4 `#a89984`, gray `#928374`, yellow `#fabd2f` (accent), aqua `#8ec07c` (highlight), green `#b8bb26`, orange `#fe8019`, red `#fb4934`, blue `#83a598`, purple `#d3869b`. Selection: yellow bg, bg0_h text.

- `themes/gruvbox-bok1c4.json`: terminal colors = gruvbox dark ANSI 16, background `#1d2021`; panel `colors` mapped from the palette.
- `settings.json`: theme `gruvbox-bok1c4`, `font` and `ui_font` JetBrains Mono, terminal font size 14, small terminal padding, `pane_scrollbars: true`, sounds on.
- Layout `bok1c4` = clone of shipped `main` (`herdr-app do layout.clone '{"name":"main","as":"bok1c4"}'`), then:
  - radius 0 everywhere, 1px `#504945` borders, no shadows; focused pane border yellow;
  - pane header mod draws `┤ <status icon> <program> · <title> ├` on the top border;
  - top bar: green `herdr` block, tmux-style tabs `1:name` with the tab's status icon; active tab on bg1; right side `machine · HH:MM`;
  - left sidebar: `┤ machines ├` section (machines with OS icon and fixed color: desk-win yellow, desk-linux orange, mac purple, future machines aqua/blue; offline dimmed; spaces under each with status icon) and `┤ agents ├` section (all agents, sorted blocked > error > done > working > idle, with machine name);
  - bottom status bar (lualine style): machine-name block on yellow, git branch on bg1, folder, agent counts with icons, `utf-8`, time on aqua;
  - preview SVG for the settings screen.
- Mods to clone with `mod.clone` and repoint from the layout: at least `spaces`, `agents`, `tabs`, `pane`, `workspace-status`, `workspace-chrome` (builder confirms which ones `main` uses).

**Status icons** (one source of truth, a shared helper used by all cloned mods):

| State | Glyph | Color | Motion |
|---|---|---|---|
| working | braille spinner `⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏` | aqua | ~90 ms/frame |
| blocked | `▲` | red | pulse |
| done (unseen) | `✓` | green | none |
| idle | `○` | gray | none |
| error | `✗` | red | none |

If JetBrains Mono (as shipped with Herdr) lacks a glyph, draw it as a small SVG in the same spirit. Animation through gpui-kit's native `frames`/`loop`, never timers.

Pixel penguin from `prtf/components/PixelIcon.tsx` (14x16 grid, gruvbox colors) at the top of the sidebar: nice-to-have, builder's call on space.

### 4. Keybinds

One shared base, applied on all OSes (same muscle memory everywhere), with per-OS overlays only for copy/paste and OS conventions.

| Action | Keys |
|---|---|
| Focus pane left/down/up/right | `ctrl-shift-h/j/k/l` |
| Swap pane | `alt-shift-h/j/k/l` |
| Split right | `ctrl-shift-\`, `ctrl-shift-o` |
| Split down | `ctrl-shift-minus`, `ctrl-shift-e` |
| Zoom pane | `ctrl-shift-z` |
| Close pane | `ctrl-shift-x` |
| New tab / close tab | `ctrl-shift-t` / `ctrl-shift-w` |
| Next / prev tab | `alt-]` / `alt-[`, `ctrl-tab` / `ctrl-shift-tab` |
| Tab 1-9 | `ctrl-1..9` |
| Space 1-9 | `alt-1..9` |
| Next / prev space | `ctrl-shift-pagedown` / `ctrl-shift-pageup` |
| New space | `ctrl-shift-n` |
| Next / prev agent | `alt-down` / `alt-up` |
| Toggle sidebar | `ctrl-shift-b` |
| Command palette | `ctrl-shift-p` |
| Mod picker | `ctrl-shift-m` (was ctrl-shift-k) |
| Switch layout | `ctrl-shift-y` (was ctrl-shift-l) |
| Settings | `ctrl-,` |
| Help | `ctrl-shift-/` |
| Rename tab / space | `f2` / `shift-f2` |
| Zoom app | `ctrl-=`, `ctrl--`, `ctrl-0` |

Removed from Herdr: `alt-h/j/k/l` and `alt-left/right` (go back to Neovim/shell). `ctrl-h/j/k/l` are never bound by Herdr.
Terminal section (Windows/Linux): `ctrl-shift-c/v` copy/paste, `ctrl-shift-f` search, `ctrl-v` image paste, `ctrl-backspace`, `ctrl-left/right` word jumps as today. macOS overlay: `cmd-c/v/f` for the same.

### 5. Agent roles (`core/templates/`)

Four templates, all `command: claude --dangerously-skip-permissions` (decision 11; no model pinned, Claude Code's own default):

- `planner`: reads the repo and the request, writes a task list (`tasks.md`: one independent task per line/section, each with a branch name and files in scope), does not edit code.
- `implementer`: does exactly one task in its own worktree/branch, runs the tests, commits, reports with `hc send <parent>`.
- `reviewer`: read-only review of a branch diff; findings to a file, path reported to parent.
- `tester`: runs and extends tests for a branch; reports pass/fail and failures.

Every template body includes: stay inside the given scope, no sub-agents unless told, report with `hc send $parent` when done or stuck, write long output to a file and send its path.

### 6. Orchestration and splitting work

Rules (written into the planner template and a short `docs/orchestration.md`):

- One task = one branch = one git worktree = one agent. Never two agents in one checkout.
- Code moves between machines only through git (push to GitHub, pull on the other side). No shared drives.
- Repo convention: every machine clones repos under `~/code/<repo>`; worktrees go to `~/code/<repo>-wt/<branch>`. (my call)
- Placement: OS-specific work on the matching machine; otherwise spread across machines that are online; the screen you sit at hosts the lead agent.

`bin/herd` (one bash script; runs in Git Bash on Windows, bash/zsh on macOS/Linux), a thin wrapper over `hc`:

- `herd status`: every machine in `hc machine ls` plus local, with its live agents and status icons.
- `herd dispatch <machine> <role> <repo> <branch> "<task>"`: on that machine `git fetch`, create the worktree (`hc exec --on`), then `hc run --bg --on <machine> --cwd <worktree> --name <branch> <role> "<task>"`.
- `herd fanout <tasks.md> [machines...]`: dispatches each task, round-robin over online machines.
- `herd config apply|capture`: see 1.

Claude Code skills installed on every machine: the `hc --skill` manual, the `herdr-app --skill` manual, and a short `herd` skill describing the commands and rules above, so a lead Claude Code session can delegate on its own.

### 7. tmux guard

In `.bashrc`/`.zshrc` on macOS/Linux: never auto-start or attach tmux when `HC_TERMINAL_ID` (or `HERDR_ENV`) is set. Boris's tmux config itself is unchanged.

## Verification (done means)

1. On desk-win: Herdr shows layout `bok1c4` with the Gruvbox look; no `*.error` files in `~/.config/herdr-app`; `herdr-app check` passes for every cloned mod; `herdr-app shot` screenshot matches the mockup in spirit.
2. Keys: Ctrl+Shift+h/j/k/l move panes; inside Neovim Alt+j/k move lines and Ctrl+h/j/k/l move splits.
3. Status icons appear for a running Claude Code (working spinner, blocked pulse on a permission prompt, done check).
4. `hc machine ls` lists the other reachable machines; the sidebar groups spaces by machine; added-but-offline ones show dimmed.
5. From desk-win: `herd dispatch mac implementer <repo> <branch> "<task>"` starts an agent on the Mac that appears in desk-win's agents list, and vice versa.
6. On a fresh device: `install.sh` / `install.ps1` + Tailscale sign-in + Claude sign-in gives the same look, keys, roles and machines.

What can only be verified with Boris: anything on mac and desk-linux (he runs the bootstrap there), admin/system steps on Windows (OpenSSH Server, firewall), Tailscale sign-in.

## Out of scope

- The older `herdr` TUI.
- A cloud machine (bootstrap is ready for one).
- Changes to the Neovim or tmux configs themselves.
- Seamless Ctrl+h/j/k/l navigation between Neovim splits and Herdr panes.

## Left to the builder

- Exact install commands for Herdr app/core per OS.
- Which shipped mods the `main` layout uses and therefore need cloning.
- Exact gpui-kit code for the restyled mods and the status-icon helper.
- Theme color mapping for panel color names.
- Whether the pixel penguin fits.
