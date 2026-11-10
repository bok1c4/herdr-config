#!/usr/bin/env bash
# Tests for machines, ssh config, key merge, register, sync, status.

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

mk_sync_repo() { # sets HERD_REPO with 3 machines, one key, minimal core
  mk_sandbox
  export HERD_REPO="$(mktemp -d)/repo"
  export HERDR_APP_HOME="$HOME/app-home" HERD_CORE_HOME="$HOME/core-home"
  mkdir -p "$HERD_REPO/ssh" "$HERD_REPO/core"
  printf '# comment\n\ndesk-win boris windows\nmac boris macos\n\ndesk-linux boris linux\n' > "$HERD_REPO/machines.txt"
  echo 'ssh-ed25519 AAAAkey1 boris@desk-win' > "$HERD_REPO/ssh/authorized_keys"
  export HERD_NAME=desk-win HERD_OS=linux
}

test_machines_skips_comments() {
  mk_sync_repo; load_herd
  assert_eq "$(printf 'desk-win boris windows\nmac boris macos\ndesk-linux boris linux')" "$(herd_machines)" "machines"
}

test_self_name_from_hostname() {
  mk_sync_repo; load_herd; unset HERD_NAME
  hostname() { echo MAC; }
  assert_eq "mac" "$(herd_self_name)" "hostname match"
  hostname() { echo stranger; }
  assert_eq "" "$(herd_self_name)" "no match"
  HERD_NAME=x; assert_eq "x" "$(herd_self_name)" "override"
}

test_ssh_block_idempotent() {
  mk_sync_repo; load_herd
  local f="$HOME/ssh_config"
  printf 'Host x\n  HostName x.example\n' > "$f"
  herd_install_ssh_block "$f"
  local once; once="$(cat "$f")"
  herd_install_ssh_block "$f"
  assert_eq "$once" "$(cat "$f")" "idempotent"
  assert_eq "1" "$(grep -c '^# >>> herdr-config >>>' "$f")" "one start marker"
  assert_eq "1" "$(grep -c '^# <<< herdr-config <<<' "$f")" "one end marker"
  assert_contains "$once" "Host x" "kept unrelated"
  assert_contains "$once" "Host mac" "has mac"
  assert_contains "$once" "  User boris" "user"
  assert_contains "$once" "IdentityFile ~/.ssh/id_ed25519" "identity"
}

test_ssh_block_replaces_old() {
  mk_sync_repo; load_herd
  local f="$HOME/ssh_config"
  printf 'Host x\n  HostName x\n' > "$f"
  herd_install_ssh_block "$f"
  echo 'laptop2 boris macos' >> "$HERD_REPO/machines.txt"
  herd_install_ssh_block "$f"
  assert_eq "1" "$(grep -c '^# >>> herdr-config >>>' "$f")" "still one block"
  assert_contains "$(cat "$f")" "Host laptop2" "new host"
  assert_eq "1" "$(grep -c '^Host mac$' "$f")" "no duplicate hosts"
  assert_contains "$(cat "$f")" "Host x" "kept"
}

test_merge_keys_idempotent() {
  mk_sync_repo; load_herd
  printf 'ssh-ed25519 AAAAkey1 a\nssh-ed25519 AAAAkey2 b\n' > "$HOME/src"
  printf 'ssh-ed25519 AAAAkey2 b' > "$HOME/dest"   # no trailing newline
  herd_merge_keys "$HOME/src" "$HOME/dest"
  herd_merge_keys "$HOME/src" "$HOME/dest"
  assert_eq "2" "$(wc -l < "$HOME/dest" | tr -d ' ')" "two lines"
  assert_eq "1" "$(grep -c AAAAkey1 "$HOME/dest")" "key1 once"
  assert_eq "1" "$(grep -c AAAAkey2 "$HOME/dest")" "key2 once"
}

test_merge_keys_creates_with_modes() {
  mk_sync_repo; load_herd
  herd_merge_keys "$HERD_REPO/ssh/authorized_keys" "$HOME/.ssh/authorized_keys"
  assert_file "$HOME/.ssh/authorized_keys"
  case "$(uname -s)" in MINGW*|MSYS*|CYGWIN*) return 0;; esac
  assert_eq "600" "$(stat -c %a "$HOME/.ssh/authorized_keys" 2>/dev/null || stat -f %Lp "$HOME/.ssh/authorized_keys")" "file mode"
  assert_eq "700" "$(stat -c %a "$HOME/.ssh" 2>/dev/null || stat -f %Lp "$HOME/.ssh")" "dir mode"
}

test_self_register_idempotent() {
  mk_sync_repo; load_herd
  echo 'ssh-ed25519 AAAAnew boris@new' > "$HOME/new.pub"
  assert_eq "changed" "$(herd_self_register newbox boris linux "$HOME/new.pub")" "first"
  assert_eq "unchanged" "$(herd_self_register newbox boris linux "$HOME/new.pub")" "second"
  assert_eq "1" "$(grep -c '^newbox boris linux$' "$HERD_REPO/machines.txt")" "line once"
  assert_eq "1" "$(grep -c AAAAnew "$HERD_REPO/ssh/authorized_keys")" "key once"
}

# Common sync fixture: hc lists mac only; ssh ok everywhere.
sync_fixture() {
  mk_sync_repo; load_herd
  echo '{"machines":[{"name":"mac","target":"mac","session":null}]}' > "$STUB_DIR/hc.machine-ls.out"
}

test_sync_adds_reachable_missing() {
  sync_fixture
  local out; out="$(herd_sync)"
  local log; log="$(cat "$STUB_LOG")"
  assert_contains "$log" "git -C $HERD_REPO pull --ff-only" "pull"
  assert_contains "$log" "hc machine add desk-linux --name desk-linux --install" "added"
  assert_contains "$log" "ssh -o BatchMode=yes -o ConnectTimeout=5 desk-linux exit 0" "reach check (exit 0 works in sh, cmd and PowerShell)"
  assert_not_contains "$log" "desk-linux true" "no sh-only true probe"
  assert_not_contains "$log" "hc machine add mac" "no add mac"
  assert_not_contains "$log" "hc machine add desk-win" "no add self"
  assert_contains "$out" "mac present" "mac"
  assert_contains "$out" "desk-linux added" "linux"
  assert_contains "$(cat "$HOME/.ssh/authorized_keys")" "AAAAkey1" "keys merged"
  assert_contains "$(cat "$HOME/.ssh/config")" "Host desk-linux" "ssh block"
}

test_sync_offline() {
  sync_fixture
  echo 255 > "$STUB_DIR/ssh.desk-linux.rc"
  local out rc=0; out="$(herd_sync)" || rc=$?
  assert_eq 0 "$rc" "exit 0"
  assert_contains "$out" "desk-linux offline" "offline"
  assert_not_contains "$(cat "$STUB_LOG")" "hc machine add" "no add"
}

test_sync_pull_failure_stops() {
  sync_fixture
  echo "pull|1|" > "$STUB_DIR/git.rules"
  local rc=0; herd_sync >/dev/null 2>&1 || rc=$?
  [ "$rc" -ne 0 ] || { echo "expected non-zero"; return 1; }
  assert_not_contains "$(cat "$STUB_LOG")" "hc machine add" "no add"
}

test_sync_windows_prints_admin_step() {
  sync_fixture
  export HERD_OS=windows
  local out; out="$(herd_sync)"
  assert_contains "$out" "administrators_authorized_keys" "admin file named"
  assert_contains "$out" "icacls" "icacls"
  assert_contains "$out" "Add-Content" "appends missing lines"
  assert_not_contains "$out" "Copy-Item" "no overwrite"
  assert_contains "$out" "Test-Path" "creates if missing"
  assert_contains "$out" "Administrators" "admins"
  assert_contains "$out" "SYSTEM" "system"
  [ ! -f "$HOME/.ssh/authorized_keys" ] || { echo "windows must not write ~/.ssh/authorized_keys"; return 1; }
  assert_contains "$out" "desk-linux added" "continues"
}

test_status_offline_and_present() {
  sync_fixture
  echo 'local-session' > "$STUB_DIR/hc.ls.out"
  echo 1 > "$STUB_DIR/hc.exec.rc"
  local out; out="$(herd_status)"
  assert_contains "$out" "┤ desk-win ├" "local header"
  assert_contains "$out" "local-session" "local ls"
  assert_contains "$out" "┤ mac ├" "remote header"
  assert_contains "$out" "offline" "offline"
  assert_contains "$(cat "$STUB_LOG")" "hc exec --on mac hc ls" "remote call"
}

test_ssh_block_orphan_begin_keeps_rest() {
  mk_sync_repo; load_herd
  local f="$HOME/ssh_config"
  printf 'Host a\n  HostName a\n# >>> herdr-config >>>\nHost other\n  HostName o\n' > "$f"
  herd_install_ssh_block "$f"
  local once; once="$(cat "$f")"
  assert_contains "$once" "Host other" "other survives"
  assert_contains "$once" "Host a" "a survives"
  assert_eq "1" "$(grep -c '^# >>> herdr-config >>>' "$f")" "one begin"
  assert_eq "1" "$(grep -c '^# <<< herdr-config <<<' "$f")" "one end"
  herd_install_ssh_block "$f"
  assert_eq "$once" "$(cat "$f")" "idempotent after repair"
}

test_register_writes_self_file() {
  mk_sync_repo; load_herd
  echo 'ssh-ed25519 AAAAkey1 boris@desk-win' > "$HOME/k.pub"
  assert_eq "unchanged" "$(herd_self_register desk-win boris windows "$HOME/k.pub")" "repo unchanged"
  assert_eq "desk-win" "$(cat "$HERD_CORE_HOME/herd-self")" "self file"
  assert_eq "unchanged" "$(herd_self_register desk-win boris windows "$HOME/k.pub")" "idempotent"
  assert_eq "desk-win" "$(cat "$HERD_CORE_HOME/herd-self")" "self file again"
}

test_self_name_env_file_hostname_order() {
  mk_sync_repo; load_herd; unset HERD_NAME
  hostname() { echo MAC; }
  assert_eq "mac" "$(herd_self_name)" "hostname when no file"
  mkdir -p "$HERD_CORE_HOME"; printf ' desk-linux \r\n' > "$HERD_CORE_HOME/herd-self"
  assert_eq "desk-linux" "$(herd_self_name)" "file beats hostname (trimmed)"
  HERD_NAME=x; assert_eq "x" "$(herd_self_name)" "env beats file"
}

test_sync_self_from_file() {
  sync_fixture; unset HERD_NAME
  hostname() { echo guest; }
  mkdir -p "$HERD_CORE_HOME"; echo desk-win > "$HERD_CORE_HOME/herd-self"
  local out; out="$(herd_sync)"
  assert_contains "$out" "desk-win self" "self recognised"
  assert_not_contains "$(cat "$STUB_LOG")" "hc machine add desk-win" "no add self"
  assert_not_contains "$(cat "$STUB_LOG")" "desk-win exit 0" "no ssh to self"
}

test_sync_no_upstream_skips_pull() {
  sync_fixture
  printf '@{u}|128|\n' > "$STUB_DIR/git.rules"
  local out rc=0; out="$(herd_sync 2>&1)" || rc=$?
  assert_eq 0 "$rc" "exit 0: $out"
  assert_contains "$out" "herd: no upstream for" "message"
  assert_contains "$out" "skipping pull" "message2"
  assert_not_contains "$(cat "$STUB_LOG")" "pull --ff-only" "no pull"
  assert_contains "$(cat "$STUB_LOG")" "hc machine add desk-linux" "sync continued"
}

test_ssh_block_accepts_new_host_keys() {
  mk_sync_repo; load_herd
  local f="$HOME/ssh_config" block
  herd_install_ssh_block "$f"
  block="$(cat "$f")"
  assert_eq "3" "$(grep -c '^  StrictHostKeyChecking accept-new$' "$f")" "one accept-new per host"
  assert_contains "$block" "$(printf 'Host mac\n  HostName mac\n  User boris\n  IdentityFile ~/.ssh/id_ed25519\n  StrictHostKeyChecking accept-new')" "inside the mac block"
}

test_register_rejects_bad_input() {
  mk_sync_repo; load_herd
  echo 'ssh-ed25519 AAAAnew boris@new' > "$HOME/new.pub"
  local before a rc; before="$(cat "$HERD_REPO/machines.txt" "$HERD_REPO/ssh/authorized_keys")"
  for a in "Bad_Name boris linux" "-x boris linux" "abcdefghijabcdefghijabcdefghijabc boris linux" "newbox '' linux" "newbox 'a b' linux" "newbox boris win" "newbox boris ''"; do
    rc=0; eval "herd_self_register $a \"\$HOME/new.pub\"" >/dev/null 2>&1 || rc=$?
    assert_eq 2 "$rc" "usage error for: $a"
  done
  assert_eq "$before" "$(cat "$HERD_REPO/machines.txt" "$HERD_REPO/ssh/authorized_keys")" "repo files untouched"
  [ ! -e "$HERD_CORE_HOME/herd-self" ] || { echo "herd-self written"; return 1; }
}

test_register_cli_usage_error() {
  mk_sync_repo
  local err rc=0
  err="$(bash "$ROOT/bin/herd" register Desk-Win boris windows "$HOME/none.pub" 2>&1)" || rc=$?
  assert_eq 2 "$rc" "exit 2"
  assert_contains "$err" "usage: register" "message"
  assert_not_contains "$(cat "$HERD_REPO/machines.txt")" "Desk-Win" "not added"
}
