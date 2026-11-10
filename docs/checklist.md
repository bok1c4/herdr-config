# Hand-over checklist

## desk-win (this machine): done
- `install.ps1` ran for real: `herdr-core` HKCU Run value, `herd.cmd` and `herd` (sh) shims, marker block in `~/.ssh/config`, app/core/skills files installed, layout `bok1c4` shown.
- `herd register desk-win ...` reports `unchanged`; `hc templates` lists four roles.

## desk-win: Boris still has to
1. Install Tailscale (https://tailscale.com/download) and sign in. Rename the device to `desk-win` (Tailscale admin console, or `tailscale set --hostname desk-win`): its Windows hostname is `guest`, and the other machines reach it as `HostName desk-win`.
2. In an ELEVATED PowerShell run the admin steps printed by `install.ps1` and the `administrators_authorized_keys` command printed by `herd sync` (OpenSSH Server, firewall rule for the Tailscale interface, `Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP` (the capability's own allow-from-anywhere rule, which would otherwise make the Tailscale-only rule pointless), key copy, default shell, `PasswordAuthentication no` in `C:\ProgramData\ssh\sshd_config` (the printed one-liner is safe to re-run), then `Restart-Service sshd`).
3. Re-run `powershell -NoProfile -ExecutionPolicy Bypass -File install.ps1` (set `$env:HERD_NAME='desk-win'`).
4. `ssh desk-win hc --version` must print a version (not verified yet: needs Tailscale and OpenSSH Server).

## mac and desk-linux
Follow `docs/new-device.md` on each: Tailscale (device renamed to `mac` / `desk-linux`), `gh auth login`, git identity, clone, `./install.sh` (mac: enable Remote Login; Linux: openssh-server). Then `git push` the registration if the installer's push failed, and run `herd sync` on the other devices. Nothing on mac or desk-linux has been verified.
- tmux: the installer sources the guard at the top of `~/.bashrc` / `~/.zshrc`; wrap your tmux autostart as `herdr_inside || tmux ...` (e.g. `herdr_inside || tmux new-session -A -s main`), or tmux will still start inside Herdr.

## Manual checks
- In Herdr: Ctrl+Shift+h/j/k/l move between panes; Ctrl+Shift+\ splits right; Ctrl+Shift+- splits down.
- In nvim inside Herdr: Alt+j/k move lines; Ctrl+h/j/k/l move between splits.
- macOS: Mission Control shortcuts may collide with Ctrl+1..9 and Ctrl+Left/Right; check System Settings > Keyboard > Shortcuts.
- Once mac joins: `herd dispatch mac implementer <repo> <branch> "<task>"` (cross-machine dispatch is untested until a second machine joins).

## Undo
- Ctrl+Alt+Shift+Esc in Herdr sets the layout and keys aside (back to the default screen).
- Overwritten config files are kept as `<file>.bak-<timestamp>`.
- Remove autostart: `reg delete HKCU\Software\Microsoft\Windows\CurrentVersion\Run /v herdr-core /f`; remove `%LOCALAPPDATA%\Microsoft\WindowsApps\herd.cmd` and `%LOCALAPPDATA%\Microsoft\WindowsApps\herd` (the sh shim); delete the `# >>> herdr-config >>>` block in `~/.ssh/config`.
