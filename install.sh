#!/usr/bin/env bash
# herdr-config bootstrap for macOS and Linux. Idempotent; safe to re-run.
#   install.sh [--headless] [--dry-run]
# Env: HERD_NAME (machine name; else prompt defaulting to the name saved by an
# earlier run, else the short hostname).
# Bash 3.2 compatible.

INSTALL_REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
HEADLESS=0
DRY=0

say()  { printf '%s\n' "$*"; }
warn() { printf 'install: %s\n' "$*" >&2; }
die()  { printf 'install: %s\n' "$*" >&2; exit 1; }

# Prints "[dry-run] step: <name>" and returns 1 in dry-run mode (caller skips work).
step() {
  if [ "$DRY" -eq 1 ]; then say "[dry-run] step: $1"; return 1; fi
  say "==> $1"
  return 0
}

inst_os() {
  if [ -n "$HERD_OS" ]; then printf '%s\n' "$HERD_OS"; return; fi
  case "$(uname -s)" in Darwin) echo macos ;; *) echo linux ;; esac
}

have() { command -v "$1" >/dev/null 2>&1; }

# Download URL to a temp file (so a curl failure is not masked by a pipe), then run it with $2.
run_remote_installer() {
  local url="$1" shell="$2" tmp rc
  tmp="$(mktemp)" || return 1
  if ! curl -fsSL -o "$tmp" "$url"; then rm -f "$tmp"; warn "download failed: $url"; return 1; fi
  "$shell" "$tmp"; rc=$?
  rm -f "$tmp"
  return $rc
}

step_prerequisites() {
  step prerequisites || return 0
  have git || die "git is missing; install it first (macOS: xcode-select --install; Ubuntu: sudo apt install git)"
  check_git_identity
  have ssh || die "OpenSSH client is missing (Ubuntu: sudo apt install openssh-client)"
  have gh || die "gh is missing; install from https://cli.github.com then run: gh auth login"
  gh auth status >/dev/null 2>&1 || die "gh is not signed in; run: gh auth login"
  if ! have tailscale && [ ! -d /Applications/Tailscale.app ]; then
    warn "Tailscale not found. Install from https://tailscale.com/download and sign in."
    if [ -t 0 ]; then printf 'Press Enter once Tailscale is installed and signed in... '; read -r _; fi
  fi
}

step_herdr_app() {
  [ "$HEADLESS" -eq 1 ] && return 0
  step herdr-app || return 0
  if have herdr-app; then say "herdr-app already installed"; return 0; fi
  # Official installer (https://herdr.dev): installs the app and herdr-core if missing.
  run_remote_installer https://releases.herdr.dev/app/install.sh sh || die "Herdr app install failed; download from https://herdr.dev"
}

step_herdr_core() {
  step herdr-core || return 0
  if have hc || [ -x "$HOME/.local/bin/hc" ]; then say "hc already installed"; return 0; fi
  run_remote_installer https://releases.herdr.dev/core/install.sh sh || die "herdr-core install failed; see https://herdr.dev"
  [ "$HEADLESS" -eq 1 ] && say "(headless alternative: from another machine run: hc machine add <host> --name <name> --install)"
}

step_claude_code() {
  step claude-code || return 0
  if have claude || [ -x "$HOME/.local/bin/claude" ]; then say "claude already installed"; return 0; fi
  run_remote_installer https://claude.ai/install.sh bash || warn "Claude Code install failed; see https://code.claude.com/docs/en/setup"
}

step_ssh_key() {
  step ssh-key || return 0
  mkdir -p "$HOME/.ssh" && chmod 700 "$HOME/.ssh"
  if [ ! -f "$HOME/.ssh/id_ed25519" ]; then
    ssh-keygen -t ed25519 -N "" -f "$HOME/.ssh/id_ed25519" -C "$(id -un)@$(hostname 2>/dev/null | cut -d. -f1)" >/dev/null || die "ssh-keygen failed"
  fi
  say "public key: $(cat "$HOME/.ssh/id_ed25519.pub")"
}

# The name an earlier `herd register` saved on this machine (its herd-self
# file), or nothing. A re-run must not register the device a second time
# under its hostname.
inst_saved_name() {
  HERD_REPO="$INSTALL_REPO" HERD_NAME="" HERD_LIB_ONLY=1 bash -c \
    'source "$HERD_REPO/bin/herd"; [ -f "$(herd_self_file)" ] && herd_self_name' 2>/dev/null
}

# HERD_NAME, else a prompt (non-interactive: no prompt) defaulting to the
# saved name, else the short lowercase hostname.
inst_name() {
  local def
  if [ -n "$HERD_NAME" ]; then printf '%s\n' "$HERD_NAME"; return; fi
  def="$(inst_saved_name)"
  [ -n "$def" ] || def="$(hostname 2>/dev/null | cut -d. -f1 | tr 'A-Z' 'a-z')"
  if [ -t 0 ]; then
    local ans; printf 'Machine name [%s]: ' "$def" >&2; read -r ans
    printf '%s\n' "${ans:-$def}"
  else
    printf '%s\n' "$def"
  fi
}

step_register() {
  step register || return 0
  local name res
  name="$(inst_name)"; export HERD_NAME="$name"
  res="$("$INSTALL_REPO/bin/herd" register "$name" "$(id -un)" "$(inst_os)")" || die "herd register failed"
  say "register: $res"
  inst_commit_registration "$name" "$res"
}

# Commit and push the registration when it changed machines.txt /
# authorized_keys, or when an earlier run left them uncommitted. A failed
# commit (usually no git identity) stops here: nothing is pushed.
inst_commit_registration() {
  local name="$1" res="$2" dirty
  dirty="$(git -C "$INSTALL_REPO" status --porcelain -- machines.txt ssh/authorized_keys 2>/dev/null)"
  [ "$res" = changed ] || [ -n "$dirty" ] || return 0
  if ! git -C "$INSTALL_REPO" add machines.txt ssh/authorized_keys \
     || ! git -C "$INSTALL_REPO" commit -m "chore: register $name" >/dev/null; then
    warn "could not commit the registration (git identity missing?). Run: git config --global user.name \"Your Name\"; git config --global user.email you@example.com   then re-run the installer"
    return 1
  fi
  if ! git -C "$INSTALL_REPO" push; then
    warn "push failed. Push manually: git -C \"$INSTALL_REPO\" push   (then run 'herd sync' on the other devices)"
  fi
  return 0
}

# Warn early: registering this device commits to the repo, which needs a git identity.
check_git_identity() {
  if [ -z "$(git -C "$INSTALL_REPO" config user.name 2>/dev/null)" ] \
     || [ -z "$(git -C "$INSTALL_REPO" config user.email 2>/dev/null)" ]; then
    warn "git user.name / user.email are not set; the registration commit will fail. Run: git config --global user.name \"Your Name\"; git config --global user.email you@example.com"
  fi
  return 0
}

step_sync() {
  step sync || return 0
  [ "$HEADLESS" -eq 1 ] && export HERD_HEADLESS=1
  "$INSTALL_REPO/bin/herd" sync || warn "herd sync reported a problem; re-run later"
}

# The shown layout lives in Herdr's shared state, not settings.json: switch it
# through the running window, or print the command for the person to run.
step_layout() {
  [ "$HEADLESS" -eq 1 ] && return 0
  step layout || return 0
  have herdr-app || { say "herdr-app not found; later run: herdr-app do layout.switch --name bok1c4"; return 0; }
  if herdr-app status >/dev/null 2>&1; then
    herdr-app do layout.switch --name bok1c4 >/dev/null 2>&1 || warn "layout switch failed; run: herdr-app do layout.switch --name bok1c4"
  else
    say "Herdr window is not running. Open it, then run: herdr-app do layout.switch --name bok1c4"
  fi
}

step_path_herd() {
  step path-herd || return 0
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$INSTALL_REPO/bin/herd" "$HOME/.local/bin/herd"
  case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) warn "$HOME/.local/bin is not on PATH; add it to your shell profile" ;; esac
}

# Add `source <repo>/shell/herdr-guard.sh` once, at the TOP of each existing rc
# file, so herdr_inside exists before any tmux autostart further down. macOS
# uses zsh by default and may have no ~/.zshrc yet: create it there.
# The rc file is rewritten in place (cat >), so a symlinked rc stays a symlink.
install_guard_lines() {
  local rc tmp line="source \"$INSTALL_REPO/shell/herdr-guard.sh\""
  if [ "$(inst_os)" = macos ] && [ ! -e "$HOME/.zshrc" ]; then : > "$HOME/.zshrc"; fi
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
    [ -f "$rc" ] || continue
    grep -qF "shell/herdr-guard.sh" "$rc" && continue
    tmp="$(mktemp)" || return 1
    { printf '# herdr-config tmux guard (wrap a tmux autostart as: herdr_inside || tmux ...)\n%s\n\n' "$line"; cat "$rc"; } > "$tmp" \
      && cat "$tmp" > "$rc"
    rm -f "$tmp"
  done
}

step_shell_guard() {
  step shell-guard || return 0
  install_guard_lines
}

step_admin_steps() {
  step admin-steps || return 0
  if [ "$(inst_os)" = macos ]; then
    say "ADMIN STEP (macOS): enable Remote Login: System Settings > General > Sharing > Remote Login, or: sudo systemsetup -setremotelogin on"
  else
    say "ADMIN STEP (Ubuntu): sudo apt install openssh-server && sudo systemctl enable --now ssh   (set PasswordAuthentication no in /etc/ssh/sshd_config.d/)"
  fi
}

step_checklist() {
  step checklist || return 0
  local n u o
  say "Checklist:"
  while read -r n u o; do
    [ -n "$n" ] && say "  ssh $n hc --version"
  done < <(HERD_REPO="$INSTALL_REPO" HERD_LIB_ONLY=1 bash -c 'source "$HERD_REPO/bin/herd"; herd_machines')
  say "  hc machine ls"
  say "  hc templates"
  say "Remember: run 'claude' once to sign in."
}

install_main() {
  local a
  for a in "$@"; do
    case "$a" in
      --headless) HEADLESS=1 ;;
      --dry-run) DRY=1 ;;
      -h|--help) say "usage: install.sh [--headless] [--dry-run]"; return 0 ;;
      *) die "unknown option: $a" ;;
    esac
  done
  step_prerequisites
  step_herdr_app
  step_herdr_core
  step_claude_code
  step_ssh_key
  step_register
  step_sync
  step_layout
  step_path_herd
  step_shell_guard
  step_admin_steps
  step_checklist
}

[ -n "$INSTALL_LIB_ONLY" ] || install_main "$@"
