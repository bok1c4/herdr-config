#!/usr/bin/env bash
# Tests for install.sh (dry-run), install.ps1 (-DryRun), and the shell guard.

STEPS_ALL="prerequisites herdr-app herdr-core claude-code ssh-key register sync layout path-herd shell-guard admin-steps checklist"

dry_steps() { # args to install.sh -> step names, one per line
  bash "$ROOT/install.sh" "$@" | sed -n 's/^\[dry-run\] step: //p'
}

test_install_sh_dry_run_lists_steps() {
  mk_sandbox
  local out rc got
  out="$(bash "$ROOT/install.sh" --dry-run)"; rc=$?
  assert_eq 0 "$rc" "exit code"
  got="$(printf '%s\n' "$out" | sed -n 's/^\[dry-run\] step: //p' | tr '\n' ' ' | sed 's/ $//')"
  assert_eq "$STEPS_ALL" "$got" "step order"
  [ ! -e "$HOME/.local/bin/herd" ] || { echo "dry-run created symlink"; return 1; }
  [ ! -e "$HOME/.ssh" ] || { echo "dry-run created .ssh"; return 1; }
  [ ! -s "$STUB_LOG" ] || { echo "dry-run called stubs:"; cat "$STUB_LOG"; return 1; }
}

test_install_sh_headless_omits_app() {
  mk_sandbox
  local got
  got="$(dry_steps --headless --dry-run | tr '\n' ' ' | sed 's/ $//')"
  assert_not_contains "$got" "herdr-app" "no app step"
  assert_contains "$got" "herdr-core" "core step"
  assert_contains "$got" "register" "register step"
}

test_guard() {
  local f="$ROOT/shell/herdr-guard.sh"
  ( unset HC_TERMINAL_ID HERDR_ENV; source "$f"; herdr_inside ) && { echo "inside without env"; return 1; }
  ( unset HERDR_ENV; export HC_TERMINAL_ID=t1; source "$f"; herdr_inside ) || { echo "HC_TERMINAL_ID not detected"; return 1; }
  ( unset HC_TERMINAL_ID; export HERDR_ENV=1; source "$f"; herdr_inside ) || { echo "HERDR_ENV not detected"; return 1; }
}

test_guard_line_added_once() {
  mk_sandbox
  : > "$HOME/.bashrc"; : > "$HOME/.zshrc"
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  install_guard_lines; install_guard_lines
  assert_eq 1 "$(grep -c 'herdr-guard.sh' "$HOME/.bashrc")" "bashrc count"
  assert_eq 1 "$(grep -c 'herdr-guard.sh' "$HOME/.zshrc")" "zshrc count"
  assert_contains "$(cat "$HOME/.bashrc")" "source \"$ROOT/shell/herdr-guard.sh\"" "source line"
}

test_guard_skips_missing_rc() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  HERD_OS=linux install_guard_lines
  [ ! -e "$HOME/.zshrc" ] && [ ! -e "$HOME/.bashrc" ] || { echo "created rc file"; return 1; }
}

test_install_ps1_dry_run() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  mk_sandbox
  local ps1 out rc got
  ps1="$(cygpath -w "$ROOT/install.ps1")"
  out="$(powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$ps1" -DryRun 2>&1 | tr -d '\r')"; rc=$?
  assert_eq 0 "$rc" "exit code: $out"
  got="$(printf '%s\n' "$out" | sed -n 's/^\[dry-run\] step: //p' | tr '\n' ' ' | sed 's/ $//')"
  assert_eq "prerequisites herdr-app herdr-core claude-code ssh-key register sync layout path-herd autostart admin-steps checklist" "$got" "ps1 steps"
}

test_remote_installer_curl_failure_is_fatal() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  echo 22 > "$STUB_DIR/curl.rc"
  local out rc
  # no hc/herdr-app on PATH needed: stub the presence checks away
  have() { return 1; }
  rc=0; out="$( (step_herdr_core) 2>&1 )" || rc=$?
  [ "$rc" -ne 0 ] || { echo "core step succeeded despite curl failure"; return 1; }
  assert_contains "$out" "herdr-core install failed" "die message"
  rc=0; out="$( (step_herdr_app) 2>&1 )" || rc=$?
  [ "$rc" -ne 0 ] || { echo "app step succeeded despite curl failure"; return 1; }
  assert_contains "$out" "Herdr app install failed" "die message"
}

test_remote_installer_runs_downloaded_script() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  echo 'echo ran-ok' > "$STUB_DIR/curl.out"
  assert_eq ran-ok "$(run_remote_installer https://x.test/i.sh sh)" "runs script"
}

test_layout_step_switches_when_window_runs() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  local out; out="$(step_layout)"
  assert_contains "$(cat "$STUB_LOG")" "herdr-app status" "probes window"
  assert_contains "$(cat "$STUB_LOG")" "herdr-app do layout.switch --name bok1c4" "switches"
}

test_layout_step_prints_command_when_window_closed() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  echo 1 > "$STUB_DIR/herdr-app.rc"
  local out; out="$(step_layout)"
  assert_contains "$out" "herdr-app do layout.switch --name bok1c4" "prints command"
  assert_not_contains "$(cat "$STUB_LOG")" "herdr-app do" "no switch"
}

test_layout_step_skipped_headless() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  HEADLESS=1; step_layout
  assert_not_contains "$(cat "$STUB_LOG")" "herdr-app" "no app call"
}

test_install_ps1_writes_sh_shim_and_parses() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  local ps1 body out
  body="$(cat "$ROOT/install.ps1")"
  assert_contains "$body" "'#!/bin/sh'" "shebang"
  assert_contains "$body" 'exec `"$shHerd`" `"`$@`"' "exec line"
  assert_contains "$body" 'UTF8Encoding($false)' "no BOM"
  assert_contains "$body" "-join \"\`n\"" "LF joins"
  assert_contains "$body" "Join-Path \$dir 'herd'" "extensionless name"
  out="$(ps1_parse_check "$ROOT/install.ps1")"
  assert_contains "$out" "PARSE_OK" "install.ps1 parses: $out"
  local bad; bad="$(mktemp -d)/bad.ps1"; printf 'if ($x { Write-Host "oops"
' > "$bad"
  out="$(ps1_parse_check "$bad")"
  assert_not_contains "$out" "PARSE_OK" "broken script must not parse"
}

# Prints PARSE_OK only when PowerShell parses the file without errors.
ps1_parse_check() { # file
  local w; w="$(cygpath -w "$1")"
  powershell.exe -NoProfile -Command "\$e=\$null;[void][Management.Automation.Language.Parser]::ParseFile('$w',[ref]\$null,[ref]\$e); if(\$e){\$e|%{\$_.Message}}else{'PARSE_OK'}" 2>&1 | tr -d '\r'
}

test_install_sh_name_defaults_to_saved_name() {
  mk_sandbox
  export HERD_CORE_HOME="$HOME/core-home"; unset HERD_NAME
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  hostname() { echo Guest.local; }
  assert_eq "guest" "$(inst_name < /dev/null)" "no herd-self: hostname"
  mkdir -p "$HERD_CORE_HOME"; printf 'desk-linux\r\n' > "$HERD_CORE_HOME/herd-self"
  assert_eq "desk-linux" "$(inst_name < /dev/null)" "re-run: saved name, not hostname"
  HERD_NAME=other; assert_eq "other" "$(inst_name < /dev/null)" "HERD_NAME wins"
}

test_install_ps1_name_defaults_to_saved_name() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  mk_sandbox
  local ad out; ad="$(cygpath -w "$HOME/AppData/Roaming")"
  out="$(ps1_run_funcs "Machine-Name Saved-Name" "
\$env:APPDATA = '$ad'; \$env:COMPUTERNAME = 'GUEST'
Remove-Item Env:HERD_NAME, Env:HERD_CORE_HOME -ErrorAction SilentlyContinue
'a=' + (Machine-Name)
New-Item -ItemType Directory -Force (Join-Path \$env:APPDATA 'herdr-core') | Out-Null
[IO.File]::WriteAllText((Join-Path \$env:APPDATA 'herdr-core\herd-self'), \"desk-win\`r\`n\")
'b=' + (Machine-Name)
\$env:HERD_NAME = 'other'
'c=' + (Machine-Name)
")"
  assert_contains "$out" "a=guest" "no herd-self: hostname: $out"
  assert_contains "$out" "b=desk-win" "re-run: saved name: $out"
  assert_contains "$out" "c=other" "HERD_NAME wins: $out"
}

# Runs PowerShell code ($2) after defining the install.ps1 functions named in
# $1 (space-separated), taken from its AST so none of its top-level steps run.
# stdin is /dev/null (no Read-Host prompt). Prints the output, CR stripped.
ps1_run_funcs() { # "names" code
  local d f w names; d="$(mktemp -d)"; f="$d/run.ps1"; w="$(cygpath -w "$ROOT/install.ps1")"
  names="$(printf "'%s'," $1)"; names="${names%,}"
  {
    printf '%s\n' "\$ErrorActionPreference = 'Stop'"
    printf '%s\n' "\$ast = [Management.Automation.Language.Parser]::ParseFile('$w', [ref]\$null, [ref]\$null)"
    printf '%s\n' "\$want = @($names)"
    printf '%s\n' "foreach (\$fd in \$ast.FindAll({ param(\$a) \$a -is [Management.Automation.Language.FunctionDefinitionAst] }, \$true)) { if (\$want -contains \$fd.Name) { . ([scriptblock]::Create(\$fd.Extent.Text)) } }"
    printf '%s\n' "$2"
  } > "$f"
  powershell.exe -NoProfile -ExecutionPolicy Bypass -File "$(cygpath -w "$f")" < /dev/null 2>&1 | tr -d '\r'
}

test_install_sh_commit_failure_stops_before_push() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  printf 'commit|1|\n' > "$STUB_DIR/git.rules"
  local out rc=0; out="$(inst_commit_registration newbox changed 2>&1)" || rc=$?
  [ "$rc" -ne 0 ] || { echo "returned 0 despite failed commit"; return 1; }
  assert_contains "$out" "git config --global user.name" "tells how to fix"
  assert_contains "$out" "re-run" "says re-run"
  assert_contains "$(cat "$STUB_LOG")" "commit -m chore: register newbox" "commit tried"
  assert_not_contains "$(cat "$STUB_LOG")" "push" "no push after failed commit"
}

test_install_sh_commit_then_push() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  inst_commit_registration newbox changed >/dev/null 2>&1
  assert_eq "$(printf 'add machines.txt ssh/authorized_keys\ncommit -m chore: register newbox\npush')" \
    "$(grep -oE '(add|commit|push).*' "$STUB_LOG")" "add, commit, push"
}

test_install_sh_rerun_commits_leftover_registration() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  printf 'status --porcelain|0| M machines.txt\n' > "$STUB_DIR/git.rules"
  inst_commit_registration newbox unchanged >/dev/null 2>&1
  assert_contains "$(cat "$STUB_LOG")" "commit -m chore: register newbox" "uncommitted registration committed"
  assert_contains "$(cat "$STUB_LOG")" "push" "and pushed"
  : > "$STUB_LOG"; rm -f "$STUB_DIR/git.rules"
  inst_commit_registration newbox unchanged >/dev/null 2>&1
  assert_not_contains "$(cat "$STUB_LOG")" "commit" "clean and unchanged: nothing to commit"
}

test_install_sh_warns_missing_git_identity() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  printf 'config user.name|0|Boris\nconfig user.email|1|\n' > "$STUB_DIR/git.rules"
  local out; out="$(check_git_identity 2>&1)"
  assert_contains "$out" "user.email" "warns"
  printf 'config user.name|0|Boris\nconfig user.email|0|b@x.test\n' > "$STUB_DIR/git.rules"
  assert_eq "" "$(check_git_identity 2>&1)" "silent when set"
  assert_contains "$(declare -f step_prerequisites)" "check_git_identity" "prerequisites check it"
}

# PowerShell mocks for the register step: git and Invoke-Herd are functions,
# which PowerShell prefers over git.exe.
PS1_REGISTER_MOCKS="
\$Repo = 'C:\nowhere\herdr-config'
\$global:log = @(); \$global:commitRc = 0; \$global:dirty = \$null; \$global:emailSet = \$true
function git { \$a = \$args -join ' '; \$global:log += \$a; \$global:LASTEXITCODE = 0
  if (\$a -match ' commit ') { \$global:LASTEXITCODE = \$global:commitRc }
  if (\$a -match 'status --porcelain') { \$global:dirty }
  if (\$a -match 'config user.name') { 'Boris' }
  if (\$a -match 'config user.email') { if (\$global:emailSet) { 'b@x.test' } else { \$global:LASTEXITCODE = 1 } } }
function Invoke-Herd { param([string[]]\$HerdArgs) \$global:LASTEXITCODE = 0; 'changed' }
\$env:HERD_NAME = 'newbox'
"

test_install_ps1_commit_failure_stops_before_push() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  local out
  out="$(ps1_run_funcs "Register-Machine Machine-Name Saved-Name Invoke-Native Say Warn Die" "$PS1_REGISTER_MOCKS
\$global:commitRc = 1
Register-Machine
'LOG:' + (\$global:log -join ';')
")"
  assert_contains "$out" "commit -m chore: register newbox" "commit tried: $out"
  assert_contains "$out" "git config --global user.name" "tells how to fix: $out"
  assert_not_contains "$out" "push" "no push after failed commit: $out"
}

test_install_ps1_commit_then_push() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  local out
  out="$(ps1_run_funcs "Register-Machine Machine-Name Saved-Name Invoke-Native Say Warn Die" "$PS1_REGISTER_MOCKS
Register-Machine
'LOG:' + (\$global:log -join ';')
")"
  assert_contains "$out" "add machines.txt ssh/authorized_keys;-C C:\nowhere\herdr-config commit -m chore: register newbox;-C C:\nowhere\herdr-config push" "add, commit, push: $out"
}

test_install_ps1_warns_missing_git_identity() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  local out
  out="$(ps1_run_funcs "Test-GitIdentity" "$PS1_REGISTER_MOCKS
'set=' + (Test-GitIdentity)
\$global:emailSet = \$false
'unset=' + (Test-GitIdentity)
")"
  assert_contains "$out" "set=True" "identity present: $out"
  assert_contains "$out" "unset=False" "email missing: $out"
  assert_contains "$(cat "$ROOT/install.ps1")" "if (-not (Test-GitIdentity)) { Warn" "prerequisites warn"
}

test_install_sh_step_register_no_push_after_failed_commit() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  INSTALL_REPO="$HOME/fake-repo"; mkdir -p "$INSTALL_REPO/bin"
  printf '#!/usr/bin/env bash\necho changed\n' > "$INSTALL_REPO/bin/herd"; chmod +x "$INSTALL_REPO/bin/herd"
  printf 'commit|1|\n' > "$STUB_DIR/git.rules"
  local out rc=0; out="$( (HERD_NAME=newbox step_register) 2>&1 )" || rc=$?
  assert_eq 1 "$rc" "register step reports the failure"
  assert_contains "$(cat "$STUB_LOG")" "commit -m chore: register newbox" "commit tried"
  assert_not_contains "$(cat "$STUB_LOG")" "push" "no push after failed commit"
  assert_contains "$out" "user.email" "message names the fix"
}

test_install_ps1_admin_steps_lock_down_sshd() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  local out
  out="$(ps1_run_funcs "Admin-Steps Say" "Admin-Steps")"
  assert_contains "$out" "  Disable-NetFirewallRule -Name OpenSSH-Server-In-TCP" "capability's allow-all rule disabled: $out"
  assert_contains "$out" "PasswordAuthentication no" "password auth off"
  assert_contains "$out" "C:\ProgramData\ssh\sshd_config" "edits the sshd_config"
  assert_contains "$out" "  Restart-Service sshd" "restart"
  # order: capability before disabling its rule; config edit before the restart (last)
  case "$(printf '%s\n' "$out" | grep -E 'Add-WindowsCapability|Disable-NetFirewallRule|PasswordAuthentication no|Restart-Service sshd' | sed 's/^ *//; s/ .*//' | tr '\n' ' ')" in
    "Add-WindowsCapability Disable-NetFirewallRule "*"Restart-Service ") ;;
    *) echo "admin step order wrong: $out"; return 1 ;;
  esac
}

test_install_ps1_printed_sshd_edit_is_idempotent() {
  command -v powershell.exe >/dev/null 2>&1 || { echo "skip: no powershell.exe"; return 0; }
  mk_sandbox
  local out line cfg w bare wb
  out="$(ps1_run_funcs "Admin-Steps Say" "Admin-Steps")"
  line="$(printf '%s\n' "$out" | grep 'PasswordAuthentication no' | grep 'sshd_config' | head -n 1)"
  [ -n "$line" ] || { echo "no sshd_config edit printed: $out"; return 1; }
  cfg="$HOME/sshd_config"; w="$(cygpath -w "$cfg")"
  printf '# sshd\n#PasswordAuthentication yes\nPubkeyAuthentication yes\nMatch Group administrators\n       AuthorizedKeysFile __PROGRAMDATA__/ssh/administrators_authorized_keys\n' > "$cfg"
  local real='C:\ProgramData\ssh\sshd_config'
  line="${line//"$real"/"$w"}"
  assert_not_contains "$line" "ProgramData" "never run against the real sshd_config"
  ps1_run_funcs "" "$line" >/dev/null; ps1_run_funcs "" "$line" >/dev/null
  assert_eq "$(printf '# sshd\nPasswordAuthentication no\nPubkeyAuthentication yes\nMatch Group administrators\n       AuthorizedKeysFile __PROGRAMDATA__/ssh/administrators_authorized_keys')" "$(tr -d '\r' < "$cfg")" "commented default replaced in place, twice = once"
  bare="$HOME/bare_config"; wb="$(cygpath -w "$bare")"
  printf 'PubkeyAuthentication yes\nMatch Group administrators\n       AuthorizedKeysFile x\n' > "$bare"
  line="${line//"$w"/"$wb"}"
  ps1_run_funcs "" "$line" >/dev/null; ps1_run_funcs "" "$line" >/dev/null
  assert_eq "$(printf 'PasswordAuthentication no\nPubkeyAuthentication yes\nMatch Group administrators\n       AuthorizedKeysFile x')" "$(tr -d '\r' < "$bare")" "missing setting added at the top (outside Match), once"
}

# Item 12: the guard must be sourced before any tmux autostart in the rc file.
test_guard_line_goes_first() {
  mk_sandbox
  printf 'export EDITOR=nvim\nherdr_inside || tmux new-session -A -s main\n' > "$HOME/.bashrc"
  cp "$HOME/.bashrc" "$HOME/.zshrc"
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  install_guard_lines; install_guard_lines
  local rc
  for rc in "$HOME/.bashrc" "$HOME/.zshrc"; do
    assert_eq "source \"$ROOT/shell/herdr-guard.sh\"" "$(sed -n 2p "$rc")" "source line at the top of $rc"
    assert_eq 1 "$(grep -c 'herdr-guard.sh' "$rc")" "once in $rc"
    assert_eq "$(printf 'export EDITOR=nvim\nherdr_inside || tmux new-session -A -s main')" "$(tail -n 2 "$rc")" "rest of $rc kept, after the guard"
  done
}

test_guard_creates_zshrc_on_macos() {
  mk_sandbox
  INSTALL_LIB_ONLY=1 source "$ROOT/install.sh"
  HERD_OS=macos install_guard_lines
  assert_file "$HOME/.zshrc"
  assert_contains "$(cat "$HOME/.zshrc")" "source \"$ROOT/shell/herdr-guard.sh\"" "guard in new zshrc"
  [ ! -e "$HOME/.bashrc" ] || { echo "bashrc created"; return 1; }
}
