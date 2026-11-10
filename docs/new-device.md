# Adding a new device

One installer per OS. It is idempotent: re-run it any time. Use `--dry-run` (`-DryRun` on Windows) to list the steps without changing anything.

## Common prerequisites (all OSes)

1. Install Tailscale (https://tailscale.com/download) and sign in to the same tailnet.
2. Install git and the GitHub CLI (https://cli.github.com), then `gh auth login` (also gives agents push access).
3. Clone: `gh repo clone <owner>/herdr-config ~/code/herdr-config`.
4. Pick the machine name: set `HERD_NAME=<name>` or accept the prompt (default: short lowercase hostname).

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

## Windows 11

```powershell
cd ~\code\herdr-config
powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1
```

- Needs Git for Windows (Git Bash runs `herd`). No admin for the installer itself; it adds a `herd.cmd` shim and an HKCU Run entry so herdr-core starts at login.
- Admin steps (printed by the installer, run in an elevated PowerShell): install the OpenSSH Server capability, set `sshd` to Automatic and start it, add a firewall rule for TCP 22 limited to the Tailscale interface, copy `ssh\authorized_keys` to `C:\ProgramData\ssh\administrators_authorized_keys` (permissions Administrators and SYSTEM only; the exact command is printed by `herd sync`), and set the default SSH shell to PowerShell.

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
