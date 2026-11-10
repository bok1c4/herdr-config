# herdr-config

Syncs Herdr (terminal/agent app) configuration across Windows, macOS and Linux machines, with a bash helper, `bin/herd`, to install, sync and inspect each machine.

## New device

1. Install Tailscale and join the tailnet (do this first: the SSH rules and `ssh <machine>` need it).
2. Run `gh auth login` and choose HTTPS (or let it upload your SSH key).
3. Clone this repo: `gh repo clone bok1c4/herdr-config ~/code/herdr-config` (Windows PowerShell: `"$HOME\code\herdr-config"`).
4. Run the installer for your OS (`install.sh` or `install.ps1`). It also switches Herdr to the `bok1c4` layout when the Herdr window is open; if not, it prints `herdr-app do layout.switch --name bok1c4`.
5. Run the printed admin steps (SSH server), then re-run the installer.
6. Sign in to Claude.
7. Run `herd sync` on your other devices so they pick up the new machine.

Details: `docs/new-device.md`. Boris's open items and manual checks: `docs/checklist.md`.

## Notes

- `herd sync` skips `git pull` (and says so) on a branch with no upstream.
- `herd dispatch` / `herd fanout` take a machine name or `local`; this machine's own name also means `local`.
- A device registered before the `herd-self` change must re-run `herd register <name> <user> <os>` so the mods know its name.
- On Windows, `herd` works from PowerShell, cmd and Git Bash (installer writes `herd.cmd` and an sh shim `herd` into WindowsApps).
- Undo: Ctrl+Alt+Shift+Esc in Herdr resets layout and keys; replaced files are kept as `*.bak-<timestamp>`.
