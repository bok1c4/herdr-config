# Adding a new device

One installer per OS. It is idempotent: re-run it any time. Use `--dry-run` (`-DryRun` on Windows) to list the steps without changing anything.

## Common prerequisites (all OSes)

1. Install Tailscale (https://tailscale.com/download) and sign in to the same tailnet. Do this before the SSH server steps: the firewall rule is limited to the Tailscale interface, and `ssh <machine>` resolves the name through it.
   Rename the device to its machine name (the name you register below, e.g. `desk-win`): in the Tailscale admin console (Machines > ... > Edit machine name) or with `tailscale set --hostname <name>`. The generated SSH config uses `HostName <name>`, so a device left under its OS hostname (this PC is `guest`) is unreachable as `<name>`.
2. Install git and the GitHub CLI (https://cli.github.com), then `gh auth login` (also gives agents push access). Choose **HTTPS** as the git protocol and answer **Yes** to "Authenticate Git with your GitHub credentials". If you pick SSH instead, let `gh` upload this device's SSH key, or the clone below fails with `Permission denied (publickey)`. Set a git identity: `git config --global user.name "Your Name"` and `git config --global user.email you@example.com` (fresh macOS/Ubuntu have none; the installer warns, and without it the registration commit fails and nothing is pushed).
3. Clone (private repo, your gh login must have access):
   - macOS / Linux: `gh repo clone bok1c4/herdr-config ~/code/herdr-config`
   - Windows PowerShell: `gh repo clone bok1c4/herdr-config "$HOME\code\herdr-config"` (Windows PowerShell 5.1 does not expand `~` for programs)
4. Pick the machine name: set `HERD_NAME=<name>` or accept the prompt (default: the name this device registered with on an earlier run, else the short lowercase hostname). Names match `[a-z0-9][a-z0-9-]{0,31}`; `herd register` rejects anything else (exit 2).

## macOS (Apple Silicon, US layout)

```bash
cd ~/code/herdr-config && ./install.sh
```

- Admin step: enable Remote Login (System Settings > General > Sharing > Remote Login, or `sudo systemsetup -setremotelogin on`).
- Make sure `~/.local/bin` is on PATH (the installer warns if not).
- Keyboard: keep the US/ABC layout so `alt-*` bindings work via Option.

## Ubuntu / Linux

```bash
cd ~/code/herdr-config && ./install.sh
```

- Admin step: `sudo apt install openssh-server && sudo systemctl enable --now ssh`; set `PasswordAuthentication no` in `/etc/ssh/sshd_config.d/`.

## tmux guard (macOS and Linux)

The installer puts `source <repo>/shell/herdr-guard.sh` at the TOP of `~/.bashrc` and `~/.zshrc` (and creates `~/.zshrc` on macOS if it is missing). That only defines `herdr_inside`; it does not stop tmux by itself. If your rc file auto-starts tmux, wrap that line as `herdr_inside || tmux new-session -A -s main` (your usual tmux command after `||`), so tmux still starts over plain SSH but never inside Herdr.

## Windows 11

```powershell
cd "$HOME\code\herdr-config"
powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
```

- Needs Git for Windows (Git Bash runs `herd`). No admin for the installer itself; it adds a `herd.cmd` shim and an HKCU Run entry so herdr-core starts at login.
- Admin steps (printed by the installer, run in an elevated PowerShell): install the OpenSSH Server capability, set `sshd` to Automatic and start it, add a firewall rule for TCP 22 limited to the Tailscale interface and disable the capability's own allow-from-anywhere rule (`Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP`), copy `ssh\authorized_keys` to `C:\ProgramData\ssh\administrators_authorized_keys` (permissions Administrators and SYSTEM only; the exact command is printed by `herd sync`), set the default SSH shell to PowerShell, set `PasswordAuthentication no` in `C:\ProgramData\ssh\sshd_config` and `Restart-Service sshd`.

## After the installer

1. Run `claude` once and sign in.
2. The installer registers this device and pushes `machines.txt` + `ssh/authorized_keys`. If the push failed, push manually.
3. On every other device run `herd sync` so they learn the new machine and key.
4. Check: `ssh <other> hc --version`, `hc machine ls`, `hc templates`.

## Headless servers

```bash
./install.sh --headless
```

Installs only herdr-core (`hc`), Claude Code, templates and registration; no desktop app or look files. Alternative: from another machine run `hc machine add <host> --name <name> --install`.

## Layout and keys

After `herd sync` the installers run `herdr-app do layout.switch --name bok1c4` if the Herdr window is running (the shown layout lives in Herdr's shared state, not `settings.json`). If the window is closed they print that command; run it once the window is open.

## Order that works on Windows

1. Tailscale installed and signed in.
2. `install.ps1` (no admin). It warns, but continues, if Tailscale is missing.
3. Printed admin steps in an elevated PowerShell (OpenSSH Server, Tailscale firewall rule, disable `OpenSSH-Server-In-TCP`, `administrators_authorized_keys`, default shell, `PasswordAuthentication no`, restart sshd).
4. Re-run `install.ps1`, then check `ssh <name> hc --version`.

## Devices registered earlier

Mods read this machine's name from `herd-self`. A device registered before that existed must re-run `herd register <name> <user> <os>` (then `herd config apply`) once.

## Branch without an upstream

`herd sync` prints `herd: no upstream for <branch>; skipping pull` and carries on. A real pull failure on a branch with an upstream still stops the sync.
