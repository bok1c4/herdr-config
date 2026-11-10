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
  install_guard_lines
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
