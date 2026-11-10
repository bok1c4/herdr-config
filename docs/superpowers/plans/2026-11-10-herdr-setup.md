# Herdr multi-machine setup Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A private `bok1c4/herdr-config` repo that gives every machine (Windows, macOS, Linux) the same Gruvbox Herdr look, LazyVim-safe keys, Claude Code role agents and machine list, plus a `herd` helper for syncing config and dispatching work across machines.

**Architecture:** Config lives as plain files in the repo and is copied into Herdr's live folders by `herd config apply`. One bash script, `bin/herd`, wraps `hc` (herdr-core) for sync, status and dispatch; it runs in Git Bash on Windows and bash/zsh on macOS/Linux. Per-OS bootstrap scripts (`install.ps1`, `install.sh`) install prerequisites and call `herd`. The look comes from a cloned `main` layout plus cloned, restyled shipped mods that share one status-icon helper.

**Tech Stack:** bash (no jq, no python: neither is guaranteed on every machine), PowerShell 5.1 for the Windows bootstrap, Herdr app 0.1.13 (`herdr-app`), herdr-core 0.1.18 (`hc`), gpui-kit JavaScript for mods, Tailscale, OpenSSH, gh.

**Spec:** `docs/superpowers/specs/2026-11-10-herdr-setup-design.md` (read it first). Approved look: `docs/mockup.html`.

## Global Constraints

- Machine names: `desk-win`, `desk-linux`, `mac`; later machines get lowercase names with `-`.
- Palette (exact): bg0_h `#1d2021`, bg0 `#282828`, bg1 `#3c3836`, bg2 `#504945`, bg3 `#665c54`, fg1 `#ebdbb2`, fg4 `#a89984`, gray `#928374`, yellow `#fabd2f`, aqua `#8ec07c`, green `#b8bb26`, orange `#fe8019`, red `#fb4934`, blue `#83a598`, purple `#d3869b`.
- Font: JetBrains Mono for terminals and UI.
- Status icons: working `⠋⠙⠹⠸⠼⠴⠦⠧⠇⠏` aqua ~90 ms/frame; blocked `▲` red pulsing; done `✓` green; idle `○` gray; error `✗` red. Animation only via gpui-kit `frames`/`loop`, never timers.
- Herdr never binds `ctrl-h/j/k/l` or `alt-h/j/k/l` or `alt-left/right`.
- Role templates run `claude --dangerously-skip-permissions`, no model pinned.
- Never edit shipped layouts or mods in place; only `bok1c4*` clones.
- Never write secrets (private keys, tokens) to the repo. Public keys only.
- Never synced: `view.json`, `shared.json`, `data/`, `seen.json`, `installed.json`, `window*.json`, `layouts/.state/`, `*.error`.
- Scripts are idempotent: a second run changes nothing.
- All shell scripts and `bin/herd` use LF line endings.
- Repo convention: repos at `~/code/<repo>`, worktrees at `~/code/<repo>-wt/<branch>`.
- Admin/system steps (OpenSSH Server, firewall, macOS Remote Login, Tailscale sign-in, Claude sign-in) are printed for Boris to run, never run by the scripts.

## Review Focus

1. Windows paths with spaces (`$APPDATA`, user profile, `Program Files`) passed through bash: every path quoted; test `apply` with a HOME containing a space (Task 2).
2. CRLF checkout on Windows breaks bash: `.gitattributes` forces LF; test fails if any tracked script has a CR (Task 1).
3. Running install or sync twice duplicates SSH config blocks, `authorized_keys` lines or `machines.txt` entries: idempotency tests (Tasks 5, 6).
4. `apply` silently overwrites a live file Boris changed in the app but never captured: `apply` backs up a differing live file to `<file>.bak-<timestamp>` first; test (Task 2).
5. `dispatch` to an offline machine, or with a branch/worktree that already exists: clear message, non-zero exit, no agent started; tests (Task 7).

## File map

```
herdr-config/
  .gitattributes                 LF for *.sh, bin/herd, *.md, *.json
  README.md                      what this is, new-device steps
  machines.txt                   "<name> <user> <os>" per line, # comments
  bin/herd                       the helper (functions + CLI dispatch)
  app/keys.base.json             "global" section only
  app/keys.{windows,macos,linux}.json   "terminal" section only
  app/settings.json
  app/themes/gruvbox-bok1c4.json
  app/layouts/bok1c4.json, bok1c4.svg
  app/mods/bok1c4-{spaces,agents,tabs,pane,status,chrome}/   each carries status.js
  core/config.toml
  core/templates/{planner,implementer,reviewer,tester}.md
  skills/{herdr-core,herdr-app,herd}/SKILL.md
  shell/herdr-guard.sh
  ssh/authorized_keys            public keys, one per device
  install.sh                     macOS + Linux (+ --headless)
  install.ps1                    Windows
  tests/run.sh                   runs every tests/test_*.sh
  tests/lib.sh                   assert_eq, assert_contains, assert_not_contains, assert_file, mk_sandbox
  tests/stubs/{hc,git,herdr-app,ssh}   log "$0 $*" to $STUB_LOG; canned output from $STUB_DIR/<name>.out
  tests/test_*.sh
  docs/ (spec, plan, mockup, orchestration.md, new-device.md)
```

## `bin/herd` interface (used by every task)

`bin/herd` defines functions and ends with `[ -n "$HERD_LIB_ONLY" ] || herd_main "$@"`, so tests source it with `HERD_LIB_ONLY=1`.

| Function | Contract |
|---|---|
| `herd_repo` | prints the repo root (dir of `bin/..`, resolved via `BASH_SOURCE`) |
| `herd_os` | prints `windows` (uname `MINGW*`/`MSYS*`/`CYGWIN*`), `macos` (`Darwin`), `linux`; honors `HERD_OS` override |
| `herd_app_home` | `${HERDR_APP_HOME:-$HOME/.config/herdr-app}` |
| `herd_core_home` | `${HERD_CORE_HOME:-...}`: windows `$APPDATA/herdr-core`, else `$HOME/.config/herdr-core` (Task 4 confirms Windows against real `hc`) |
| `herd_build_keys <os>` | prints keys.json = `keys.base.json` + `keys.<os>.json` (disjoint top-level sections, merged textually) |
| `herd_install_file <src> <dest>` | copies; if dest exists and differs, first moves it to `<dest>.bak-<YYYYmmdd-HHMMSS>`; creates parent dirs; no-op if identical |
| `herd_config_apply [--headless]` | installs app files (skipped with `--headless`) and core files |
| `herd_config_capture` | copies live `settings.json`, `keys.json` back: settings to `app/settings.json`; keys `global` section to `keys.base.json`, `terminal` section to `keys.<os>.json` |
| `herd_machines` | prints `name user os` lines from `machines.txt`, skipping blanks/comments |
| `herd_self_name` | `${HERD_NAME:-}`; else the `machines.txt` name whose name equals short `hostname` lowercased; else empty |
| `herd_ssh_block` | prints the SSH config block: `# >>> herdr-config >>>`, per machine `Host <name>` / `HostName <name>` / `User <user>` / `IdentityFile ~/.ssh/id_ed25519`, then `# <<< herdr-config <<<` |
| `herd_install_ssh_block <file>` | replaces an existing marker block or appends one; idempotent |
| `herd_merge_keys <src> <dest>` | appends lines of src missing from dest; idempotent |
| `herd_self_register <name> <user> <os> <pubkey_file>` | adds the machines line and the pubkey if missing; returns 0 and prints `changed` or `unchanged` |
| `herd_sync` | `git -C repo pull --ff-only`, apply, merge keys into the right authorized_keys file, install SSH block, then `hc machine add <name> --name <name> --install` for every machine that is not self, not in `hc machine ls --json`, and reachable (`ssh -o BatchMode=yes -o ConnectTimeout=5 <name> true`); prints one line per machine: `added`, `present`, `offline` |
| `herd_status` | for local and each machine in `hc machine ls --json`: header `┤ <name> ├`, then `hc ls` output (`--on`-equivalent via `hc exec --on <m> hc ls` for remotes); offline machines print `offline` |
| `herd_dispatch <machine> <role> <repo> <branch> <task>` | see Task 7 |
| `herd_fanout <tasks.md> [machines...]` | see Task 7 |

Authorized keys file: windows `C:/ProgramData/ssh/administrators_authorized_keys` (admin account; printed as an admin step, not written by bash), else `~/.ssh/authorized_keys`.

---

### Task 1: Repo, test harness, line endings

**Files:**
- Create: `.gitattributes`, `README.md`, `machines.txt`, `tests/run.sh`, `tests/lib.sh`, `tests/stubs/{hc,git,herdr-app,ssh}`, `tests/test_repo.sh`
- Move in: `docs/` from the session folder

**Interfaces:**
- Produces: `tests/lib.sh` helpers `assert_eq <expected> <actual> <msg>`, `assert_contains <haystack> <needle> <msg>`, `assert_not_contains`, `assert_file <path>`, `mk_sandbox` (sets `HOME` to a fresh temp dir whose path contains a space, sets `APPDATA="$HOME/AppData/Roaming"`, `STUB_LOG`, `STUB_DIR`, prepends `tests/stubs` to `PATH`). Stubs log `name args` to `$STUB_LOG`, print `$STUB_DIR/<name>.out` if present, exit with `$STUB_DIR/<name>.rc` if present.

- [ ] **Step 1:** `gh repo create bok1c4/herdr-config --private --clone` inside `~/code` (create `~/code` if missing). Copy the session's `herdr-config/docs` into it.
- [ ] **Step 2:** Write `.gitattributes`: `* text=auto`, `*.sh text eol=lf`, `bin/herd text eol=lf`, `tests/stubs/* text eol=lf`.
- [ ] **Step 3:** Write `tests/test_repo.sh`: `test_no_crlf_in_scripts` asserts `git ls-files --eol` reports no `w/crlf` for `*.sh`, `bin/herd`, `tests/stubs/*`; `test_stub_logs_calls` runs `hc machine ls` in a sandbox and asserts `$STUB_LOG` contains `hc machine ls`.
- [ ] **Step 4:** Run `bash tests/run.sh`. Expected: FAIL (lib/stubs missing).
- [ ] **Step 5:** Write `tests/lib.sh`, `tests/run.sh` (runs each `test_*` function in each file in a subshell, prints `ok`/`FAIL <name>`, exits non-zero on any failure), the stubs, and `machines.txt` with comment header and `desk-win guestinthisbitch windows`.
- [ ] **Step 6:** Run `bash tests/run.sh`. Expected: all `ok`.
- [ ] **Step 7:** README: one paragraph on what this is; "New device" steps (Tailscale, `gh auth login`, clone to `~/code/herdr-config`, run installer, sign in to Claude, run `herd sync` on other devices). Commit `chore: scaffold herdr-config repo and test harness`; push.

### Task 2: `herd` core, paths, apply and capture

**Files:**
- Create: `bin/herd`, `tests/test_config.sh`

**Interfaces:**
- Produces: `herd_repo`, `herd_os`, `herd_app_home`, `herd_core_home`, `herd_install_file`, `herd_build_keys`, `herd_config_apply`, `herd_config_capture`, `herd_main` (subcommands `config apply [--headless]`, `config capture`; unknown → usage on stderr, exit 2).

- [ ] **Step 1: Write failing tests** in `tests/test_config.sh` (each starts with `mk_sandbox` and uses fixture app/core files written by the test into a temp copy of the repo layout via `HERD_REPO` override):
  - `test_os_override`: `HERD_OS=macos herd_os` → `macos`.
  - `test_core_home_windows`: `HERD_OS=windows` → `$APPDATA/herdr-core`; `HERD_OS=linux` → `$HOME/.config/herdr-core`.
  - `test_apply_copies_into_home_with_space`: after apply, `$HOME/.config/herdr-app/settings.json` and `.../themes/gruvbox-bok1c4.json` exist and equal the repo copies.
  - `test_apply_never_touches_unsynced`: pre-create live `view.json` and `shared.json`; after apply both unchanged.
  - `test_apply_backs_up_changed_live_file`: live `settings.json` differs → after apply a `settings.json.bak-*` holds the old content.
  - `test_apply_idempotent`: second apply creates no new `.bak-*`.
  - `test_build_keys_merges_sections`: output contains `"global"` and `"terminal"` exactly once each and the macOS overlay's `cmd-c` only when os=macos.
  - `test_headless_skips_app`: `config apply --headless` writes core files but no `herdr-app` dir.
  - `test_capture_splits_keys`: live keys.json with both sections → `app/keys.base.json` gets `global`, `app/keys.<os>.json` gets `terminal`.
- [ ] **Step 2:** `bash tests/run.sh` → those tests FAIL.
- [ ] **Step 3:** Implement the functions in `bin/herd` per the interface table. `herd_build_keys` contract: each part file is a JSON object whose top-level keys are disjoint; strip each file's outer `{`/`}` and join with `,`. Keys files are kept pretty-printed by us, so this is safe; capture writes them back in the same shape (top-level object, one section). `HERD_REPO` overrides `herd_repo` for tests.
- [ ] **Step 4:** `bash tests/run.sh` → all `ok`.
- [ ] **Step 5:** Commit `feat(herd): config apply and capture`.

### Task 3: Keys, theme, settings

**Files:**
- Create: `app/keys.base.json`, `app/keys.windows.json`, `app/keys.macos.json`, `app/keys.linux.json`, `app/themes/gruvbox-bok1c4.json`, `app/settings.json`, `tests/test_look_files.sh`

**Interfaces:**
- Consumes: `herd_build_keys`, `herd_config_apply` (Task 2).
- Produces: theme name `gruvbox-bok1c4`.

- [ ] **Step 1: Failing tests** in `tests/test_look_files.sh`:
  - `test_keys_table`: for os in windows macos linux, `herd_build_keys $os` contains every binding from spec §4 as `"<key>": "<action>"`, e.g. `"ctrl-shift-h": "pane.go:left"`, `"ctrl-shift-\\": "pane.split:right"`, `"ctrl-shift-o": "pane.split:right"`, `"ctrl-shift-minus": "pane.split:down"`, `"ctrl-shift-m": "mod.open:picker"`, `"ctrl-shift-y": "layout.switch"`.
  - `test_keys_leave_vim_alone`: output contains none of `"alt-h"`, `"alt-j"`, `"alt-k"`, `"alt-l"`, `"alt-left"`, `"alt-right"`, `"ctrl-h"`, `"ctrl-j"`, `"ctrl-k"`, `"ctrl-l"`.
  - `test_terminal_overlays`: windows/linux overlay has `"ctrl-shift-c": "terminal.copy"` and `"ctrl-shift-v": "terminal.paste"`; macos has `"cmd-c": "terminal.copy"`, `"cmd-v": "terminal.paste"`, `"cmd-f": "terminal.search"`.
  - `test_theme_shape`: theme has `"background": "#1d2021"`, `"foreground": "#ebdbb2"`, `"selection": "#fabd2f"`, an `ansi` array of 16 colors (gruvbox dark: `#282828 #cc241d #98971a #d79921 #458588 #b16286 #689d6a #a89984 #928374 #fb4934 #b8bb26 #fabd2f #83a598 #d3869b #8ec07c #ebdbb2`).
  - `test_settings`: settings contains `"theme": "gruvbox-bok1c4"`, `"font": "JetBrains Mono"`, `"ui_font": "JetBrains Mono"`, `"pane_scrollbars": true`, and keeps Boris's `"zoom": 1.2` and sounds on.
- [ ] **Step 2:** Run tests → FAIL.
- [ ] **Step 3:** Write the files. Start keys from the live `~/.config/herdr-app/keys.json` and apply spec §4 changes; the macOS overlay starts from the `terminal` section the macOS app ships (builder: if not reachable from Windows, use the Windows section with `ctrl-shift-` → `cmd-` for copy/paste/search). Theme `colors` map panel color names (from `theme()` in `herdr.d.ts`) onto the palette: accent yellow, borders bg2, chrome/canvas bg0_h/bg0, dim fg4. Settings key names come from `herdr.d.ts`/AGENTS.md; if a name differs from the test, fix the test to the real name and say so in the commit message.
- [ ] **Step 4:** Run tests → `ok`.
- [ ] **Step 5: Live check on desk-win:** `bin/herd config apply`. Expected: no `keys.error` or `settings.error` in `~/.config/herdr-app`; `herdr-app status` reports no errors; terminals turn Gruvbox. In a Herdr terminal running `nvim`, Alt+j moves a line and Ctrl+h/l jump splits; Ctrl+Shift+h/l move between Herdr panes.
- [ ] **Step 6:** Commit `feat(look): gruvbox theme, settings, LazyVim-safe keys`.

### Task 4: Core config, role templates, skills

**Files:**
- Create: `core/config.toml`, `core/templates/{planner,implementer,reviewer,tester}.md`, `skills/herd/SKILL.md`, `skills/herdr-core/SKILL.md`, `skills/herdr-app/SKILL.md`, `docs/orchestration.md`, `tests/test_core.sh`
- Modify: `bin/herd` (`herd_config_apply` also copies `skills/*` to `~/.claude/skills/`)

**Interfaces:**
- Consumes: `herd_core_home`, `herd_install_file`.
- Produces: template names `planner`, `implementer`, `reviewer`, `tester`; `tasks.md` format used by Task 7: one task per line `- <branch>: <task text>`; `<branch>` matches `[a-z0-9][a-z0-9-]{0,31}` (also the agent name).

- [ ] **Step 1: Failing tests** `tests/test_core.sh`:
  - `test_templates_frontmatter`: each template starts with `---`, has `name: <file stem>`, a `description:`, and `command: claude --dangerously-skip-permissions`.
  - `test_templates_rules`: each body contains `hc send`, the phrase `only` scope rule, and `no sub-agents` (implementer/tester/reviewer); planner body contains the `- <branch>: <task>` format.
  - `test_reviewer_read_only`: reviewer body says it must not edit files or commit.
  - `test_apply_installs_templates_and_skills`: after apply, `$(herd_core_home)/templates/tester.md` and `$HOME/.claude/skills/herd/SKILL.md` exist.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Write templates per spec §5 (bodies short: role, scope rule, worktree rule, test command discovery, report with `hc send "$HC_PARENT"`-style instruction as documented by `hc --skill`, long output to a file). `config.toml`: only `wait_timeout` if useful; leave `notes` default on. Skills: `herdr-core` and `herdr-app` SKILL.md = frontmatter (`name`, `description`) + output of `hc --skill` / `herdr-app --skill`; `herd` SKILL.md = the commands from the interface table and spec §6 rules. `docs/orchestration.md` = spec §6 rules for humans.
- [ ] **Step 4:** Run → `ok`.
- [ ] **Step 5: Live check:** `bin/herd config apply`, then `hc templates`. Expected: lists the four roles. If empty, the Windows core home is wrong: find the real one (`hc --skill`, `hc templates --help`), fix `herd_core_home` and `test_core_home_windows`, re-run.
- [ ] **Step 6:** Commit `feat(core): role templates and agent skills`.

### Task 5: Machines, SSH, sync

**Files:**
- Create: `tests/test_sync.sh`, `ssh/authorized_keys` (desk-win's public key)
- Modify: `bin/herd` (add `herd_machines`, `herd_self_name`, `herd_ssh_block`, `herd_install_ssh_block`, `herd_merge_keys`, `herd_self_register`, `herd_sync`, `herd_status`; CLI `sync`, `status`, `register <name> <user> <os>`)

**Interfaces:**
- Consumes: `herd_config_apply`.
- Produces: the functions above with the contracts in the interface table.

- [ ] **Step 1: Failing tests** (`mk_sandbox`, stubs):
  - `test_machines_skips_comments`.
  - `test_ssh_block_idempotent`: install twice into a config with unrelated `Host x` → one marker block, `Host x` kept.
  - `test_ssh_block_replaces_old`: changing `machines.txt` and re-installing replaces the block, not appends.
  - `test_merge_keys_idempotent`: twice → no duplicate lines.
  - `test_self_register_idempotent`: first call `changed`, second `unchanged`, `machines.txt` has the line once.
  - `test_sync_adds_reachable_missing`: machines `desk-win`, `mac`, `desk-linux`; self `desk-win`; `hc machine ls --json` stub lists `mac`; `ssh` stub succeeds for `desk-linux` → log has `hc machine add desk-linux --name desk-linux --install` and no add for `mac` or `desk-win`; output lines `mac present`, `desk-linux added`.
  - `test_sync_offline`: ssh stub rc 255 → `desk-linux offline`, no add, exit 0.
  - `test_sync_pull_failure_stops`: git stub rc 1 → non-zero exit, no `hc machine add`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement. Parse `hc machine ls --json` with `grep -o '"name":"[^"]*"'` (no jq). `herd_status` prints `offline` when `hc exec --on` fails.
- [ ] **Step 4:** Run → `ok`.
- [ ] **Step 5:** Add desk-win's `~/.ssh/id_ed25519.pub` to `ssh/authorized_keys`. Commit `feat(herd): machines, ssh config and sync`.

### Task 6: Bootstrap scripts and tmux guard

**Files:**
- Create: `install.sh`, `install.ps1`, `shell/herdr-guard.sh`, `docs/new-device.md`, `tests/test_install.sh`

**Interfaces:**
- Consumes: `herd config apply [--headless]`, `herd register`, `herd sync`.
- Produces: `install.sh [--headless] [--dry-run]`, `install.ps1 [-DryRun]`; guard function `herdr_inside` (returns 0 when `HC_TERMINAL_ID` or `HERDR_ENV` is set).

Order of both scripts (spec §2): prerequisites (git, gh + `gh auth status`, Tailscale present, ssh client) → Herdr app + core if missing (find the official app installer per OS on herdr.dev; headless: core only) → Claude Code if missing → ed25519 key (generate if missing, never print private key) → `herd register <name> <user> <os>` with name from `HERD_NAME` or a prompt defaulting to the short hostname, then commit+push `machines.txt`/`ssh/authorized_keys` if `changed` → `herd sync` → shell guard (mac/linux: add `source ~/code/herdr-config/shell/herdr-guard.sh` once to `.bashrc` and `.zshrc` if present) → print the admin steps for this OS and a checklist (`ssh <each> hc --version`, `hc machine ls`, `hc templates`). Put `bin/herd` on PATH (`~/.local/bin/herd` symlink on mac/linux; on Windows a `herd.cmd` shim in `%LOCALAPPDATA%\Microsoft\WindowsApps` that runs Git Bash's `bash.exe` with the repo's `bin/herd`).

Windows specifics in `install.ps1`:
- Admin steps printed (not run): `Add-WindowsCapability -Online -Name OpenSSH.Server~~~~0.0.1.0`, `Set-Service sshd -StartupType Automatic; Start-Service sshd`, firewall rule for TCP 22 limited to `-InterfaceAlias Tailscale`, copy `ssh\authorized_keys` to `C:\ProgramData\ssh\administrators_authorized_keys` with `icacls` `Administrators:F` and `SYSTEM:F` only, set the default SSH shell to PowerShell (`HKLM:\SOFTWARE\OpenSSH` `DefaultShell`).
- Autostart (decision 12, no admin): `HKCU:\Software\Microsoft\Windows\CurrentVersion\Run` value `herdr-core` = full path of `hc.exe` + ` server start`. Idempotent.

- [ ] **Step 1: Failing tests** `tests/test_install.sh`:
  - `test_install_sh_dry_run_lists_steps`: `install.sh --dry-run` exits 0 and prints each step name in order; `--headless --dry-run` omits the app install and look apply.
  - `test_guard`: sourcing the guard with `HC_TERMINAL_ID=t1` makes `herdr_inside` return 0; without it, 1.
  - `test_guard_line_added_once`: running the rc-file step twice adds the `source` line once.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement `install.sh`, `install.ps1`, `shell/herdr-guard.sh`, `docs/new-device.md` (per-OS walkthrough including the admin steps and Tailscale/Claude sign-in).
- [ ] **Step 4:** Run → `ok`. Run `powershell -NoProfile -File install.ps1 -DryRun`. Expected: steps listed, nothing changed (registry `Run` key unchanged).
- [ ] **Step 5:** Commit `feat: bootstrap scripts and tmux guard`.

### Task 7: Dispatch and fanout

**Files:**
- Create: `tests/test_dispatch.sh`
- Modify: `bin/herd` (add `herd_dispatch`, `herd_fanout`; CLI `dispatch`, `fanout`)

**Interfaces:**
- Consumes: `herd_machines`, template names and `tasks.md` format (Task 4).

`herd_dispatch <machine> <role> <repo> <branch> <task>`; `machine` may be `local`. Steps, all via `hc exec --on <machine>` (or plain local commands for `local`):
1. Reachability: `hc exec --on <m> true`; failure → `herd: <m> is offline`, exit 3.
2. `git -C ~/code/<repo> fetch --quiet`; missing repo → `herd: ~/code/<repo> not found on <m>`, exit 4.
3. Worktree path `~/code/<repo>-wt/<branch>` exists → exit 5 with message. Branch exists → `git worktree add <path> <branch>`; else `git worktree add -b <branch> <path> origin/HEAD`.
4. `hc run --bg --on <m> --cwd <path> --name <branch> <role> "<task>"` (omit `--on` for local). Print the returned address.

`herd_fanout <tasks.md> [machines...]`: repo = basename of `git -C "$(dirname tasks.md)" rev-parse --show-toplevel`; machines default to local + every online machine from `hc machine ls --json`; parses `- <branch>: <task>` lines (invalid lines → warning, skipped); dispatches as `implementer` round-robin; a failed dispatch moves on to the next machine for that task, and after every machine fails reports the task as `not dispatched`; ends with a summary line per task `<branch> -> <machine>` or `<branch> not dispatched`.

- [ ] **Step 1: Failing tests** (stubs):
  - `test_dispatch_new_branch`: log shows fetch, `worktree add -b fix-x`, and `hc run --bg --on mac --cwd ~/code/prtf-wt/fix-x --name fix-x implementer Fix the bug`.
  - `test_dispatch_existing_branch`: branch check succeeds → `worktree add` without `-b`.
  - `test_dispatch_offline`: `hc exec` rc 255 → exit 3, no `hc run` in log.
  - `test_dispatch_worktree_exists`: exit 5, no `hc run`.
  - `test_dispatch_local`: machine `local` → no `--on` anywhere.
  - `test_fanout_round_robin`: 3 tasks, machines `local mac` → tasks go local, mac, local.
  - `test_fanout_skips_bad_lines` and `test_fanout_failover`: first machine offline for a task → dispatched on the next; all offline → `not dispatched`.
- [ ] **Step 2:** Run → FAIL.
- [ ] **Step 3:** Implement.
- [ ] **Step 4:** Run → `ok`.
- [ ] **Step 5:** Commit `feat(herd): dispatch and fanout`.

### Task 8: Status icon helper and sidebar mods

**Files:**
- Create (by cloning, then editing): `app/mods/bok1c4-spaces/`, `app/mods/bok1c4-agents/`, each with `status.js`
- Create: `app/mods/_shared/status.js` (source of truth), `tests/test_mods.sh`
- Modify: `bin/herd` (`herd_config_apply` copies `_shared/status.js` into every `bok1c4-*` mod before installing; `_shared` itself is not installed)

**Interfaces:**
- Produces: `status.js` exports `statusGlyph(status, frame) -> string`, `statusColor(status) -> string` (palette hex), `statusPulse(status) -> boolean`, `SPINNER` (the 10 braille frames), `RANK` (`blocked 5, error 4, done 3, working 2, idle 1`). Mods import it as `./status.js` (builder: confirm gpui-kit mods can import a sibling file; if not, inline it at apply time from `_shared` and keep the same exports).

- [ ] **Step 1:** Clone in the live app: `herdr-app do mod.clone '{"name":"spaces","as":"bok1c4-spaces"}'` and the same for `agents`. Copy the clone folders into `app/mods/`.
- [ ] **Step 2: Failing tests** `tests/test_mods.sh`:
  - `test_status_copies_identical`: every `app/mods/bok1c4-*/status.js` equals `_shared/status.js` after apply.
  - `test_no_timers`: no `setTimeout`/`setInterval` in any `bok1c4-*` mod.
  - `test_mods_check`: for each installed `bok1c4-*`, `herdr-app check <dir>` exits 0 (skipped with a notice when `herdr-app` is not on PATH).
- [ ] **Step 3:** Run → FAIL.
- [ ] **Step 4:** Write `_shared/status.js`. Restyle `bok1c4-spaces` into the `┤ machines ├` list: machine row = OS icon (Tabler-style SVG in the mod folder: windows, apple, ubuntu/linux, server for others) + name in its color (desk-win yellow, desk-linux orange, mac purple, others aqua then blue), offline dimmed; space rows indented with the status glyph. Restyle `bok1c4-agents` into `┤ agents ├`: glyph + agent name + muted `machine/space`, blocked agents get a muted second line with the agent's report when present; sort by `RANK`, keep calling `setAgentOrder`. Square corners, JetBrains Mono, no rounded pills.
- [ ] **Step 5:** Run tests → `ok`.
- [ ] **Step 6:** Commit `feat(look): status icons and machine/agent sidebar`.

### Task 9: Tabs, pane header, status bar, brand, layout

**Files:**
- Create (clone then edit): `app/mods/bok1c4-tabs/`, `app/mods/bok1c4-pane/`, `app/mods/bok1c4-status/` (from `workspace-status`), `app/mods/bok1c4-chrome/` (from `workspace-chrome`), `app/layouts/bok1c4.json`, `app/layouts/bok1c4.svg`
- Modify: `app/settings.json` only if the layout must be selected there; `tests/test_mods.sh`

**Interfaces:**
- Consumes: `status.js` (Task 8).
- Produces: layout name `bok1c4`.

- [ ] **Step 1:** Clone the four mods and the layout: `herdr-app do layout.clone '{"name":"main","as":"bok1c4"}'`. Copy into the repo.
- [ ] **Step 2: Failing tests** (append to `tests/test_mods.sh`):
  - `test_layout_uses_clones`: `bok1c4.json` references `bok1c4-spaces`, `bok1c4-agents`, `bok1c4-tabs`, `bok1c4-pane`, `bok1c4-status`, `bok1c4-chrome`, and none of the shipped names `"spaces"`, `"agents"`, `"tabs"`, `"pane"`, `"workspace-status"`, `"workspace-chrome"` (shipped `files`/`changes` stay allowed).
  - `test_layout_square`: every `"radius"` in `bok1c4.json` is `0`; root has `"preview": "layouts/bok1c4.svg"`.
  - `test_layout_has_status_bar`: a block with `bok1c4-status` sits at the bottom of the `work` column.
- [ ] **Step 3:** Run → FAIL.
- [ ] **Step 4:** Implement per spec §3 and `docs/mockup.html`: tabs as `1:name <glyph>` with green `herdr` block and right-side `machine · HH:MM`; pane header `┤ <glyph> <program> · <title> ├` (yellow when focused, header strip continues the border visually); status bar lualine segments (machine block on yellow with dark text, branch on bg1, folder, glyph counts, `utf-8`, time on aqua); brand block shows the pixel penguin from `prtf/components/PixelIcon.tsx` if it fits in 46 px, else the text `herdr` in yellow; layout: radius 0, 1px bg2 dividers, pane gap 6, focus border yellow, bottom status-bar block 24 px. Draw `bok1c4.svg` as a simplified mockup.
- [ ] **Step 5:** Run tests → `ok`. `bin/herd config apply`, then `herdr-app do layout.switch --name bok1c4`.
- [ ] **Step 6: Visual check:** `herdr-app shot docs/screenshots/bok1c4.png`. Compare with `docs/mockup.html`: sidebar machines/agents, tabs, pane titles, status bar, icons. Start `claude` in a pane, trigger a permission prompt, and confirm the spinner then pulsing `▲` show in tab, pane header, sidebar and status bar. Fix and re-shoot until it matches in spirit. Confirm `herdr-app status` has no errors and no `*.error` files exist.
- [ ] **Step 7:** Commit `feat(look): bok1c4 layout, tabs, pane titles, status bar` (include the screenshot).

### Task 10: Bring up desk-win and hand over

**Files:**
- Modify: `README.md`, `docs/new-device.md` (anything learned)

- [ ] **Step 1:** Run `install.ps1` on desk-win for real. Boris runs the printed admin steps and signs in to Tailscale.
- [ ] **Step 2: Verify:** registry `Run` entry `herdr-core` exists; `herd` works from PowerShell and Git Bash; `hc templates` lists four roles; `ssh desk-win hc --version` from desk-win itself (loopback over Tailscale name) succeeds.
- [ ] **Step 3:** Run `bash tests/run.sh` one last time. Expected: all `ok`.
- [ ] **Step 4:** Commit and push. Hand Boris the per-device steps for `mac` and `desk-linux` (`docs/new-device.md`) and list what was not verified (anything on mac and desk-linux; cross-machine dispatch until a second machine joins; macOS Mission Control shortcut conflicts on `ctrl-1..9`/`ctrl-left/right`).
