# herdr-config

Syncs Herdr (terminal/agent app) configuration across Windows, macOS and Linux machines, with a bash helper, `bin/herd`, to install, sync and inspect each machine.

## New device

1. Install Tailscale and join the tailnet.
2. Run `gh auth login`.
3. Clone this repo to `~/code/herdr-config`.
4. Run the installer for your OS.
5. Sign in to Claude.
6. Run `herd sync` on your other devices so they pick up the new machine.
