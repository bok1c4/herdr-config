#!/usr/bin/env bash
# Tests for the bok1c4-* mods and their shared status helper (app/mods/).

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

# The repo's own bok1c4-* mod folders (fails when there are none).
repo_mods() {
  local d found=0
  for d in "$ROOT"/app/mods/bok1c4-*/; do
    [ -f "$d/main.js" ] || continue
    printf '%s\n' "${d%/}"; found=1
  done
  [ "$found" -eq 1 ] || { echo "no app/mods/bok1c4-* mods" >&2; return 1; }
}

test_shared_status_exports() {
  local f="$ROOT/app/mods/_shared/status.js" name
  assert_file "$f"
  for name in "function statusGlyph" "function statusColor" "function statusPulse" \
              "const SPINNER" "const RANK"; do
    assert_contains "$(cat "$f")" "export $name" "status.js exports $name"
  done
  assert_contains "$(cat "$f")" '"⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"' "spinner frames"
  for name in '#8ec07c' '#fb4934' '#b8bb26' '#928374' '▲' '✓' '○' '✗' \
              'blocked: 5' 'error: 4' 'done: 3' 'working: 2' 'idle: 1'; do
    assert_contains "$(cat "$f")" "$name" "status.js has $name"
  done
}

# The committed copies match the source of truth (apply would rewrite them).
test_repo_status_copies_in_sync() {
  local d src="$ROOT/app/mods/_shared/status.js" mods
  assert_file "$src"
  mods="$(repo_mods)"
  while IFS= read -r d; do
    assert_file "$d/status.js"
    cmp -s "$src" "$d/status.js" || { echo "stale copy: $d/status.js"; return 1; }
  done <<< "$mods"
}

test_status_copies_identical() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo"
  local a="$HERD_REPO/app" h="$HOME/.config/herdr-app" m
  mkdir -p "$a/mods/_shared" "$a/mods/bok1c4-one" "$a/mods/bok1c4-two" "$a/mods/other" "$HERD_REPO/core"
  echo 'export const RANK = { blocked: 5 };' > "$a/mods/_shared/status.js"
  for m in bok1c4-one bok1c4-two other; do echo 'export default 1;' > "$a/mods/$m/main.js"; done
  echo 'stale' > "$a/mods/bok1c4-two/status.js"
  HERD_OS=linux herd_config_apply
  for m in bok1c4-one bok1c4-two; do
    assert_eq "$(cat "$a/mods/_shared/status.js")" "$(cat "$a/mods/$m/status.js")" "repo $m/status.js"
    assert_eq "$(cat "$a/mods/_shared/status.js")" "$(cat "$h/mods/$m/status.js")" "live $m/status.js"
  done
  [ ! -e "$h/mods/_shared" ] || { echo "_shared installed"; return 1; }
  [ ! -e "$a/mods/other/status.js" ] || { echo "status.js copied into a non-bok1c4 mod"; return 1; }
}

test_no_timers() {
  local mods hits
  mods="$(repo_mods)"
  hits="$(grep -rnE 'setTimeout|setInterval' "$ROOT/app/mods/_shared" $mods 2>/dev/null || true)"
  assert_eq "" "$hits" "no setTimeout/setInterval in mods"
}

# Animation only through gpui-kit's native frames/loop.
test_native_animation() {
  local f
  for f in "$ROOT"/app/mods/bok1c4-spaces/main.js "$ROOT"/app/mods/bok1c4-agents/main.js; do
    assert_file "$f"
    assert_contains "$(cat "$f")" 'from "./status.js"' "$f imports ./status.js"
    assert_contains "$(cat "$f")" '.frames(SPINNER' "$f spins with frames"
    assert_contains "$(cat "$f")" '.loop("opacity"' "$f pulses with loop"
  done
}

test_spaces_look() {
  local d="$ROOT/app/mods/bok1c4-spaces" f os
  f="$(cat "$d/main.js")"
  for os in windows apple linux server; do assert_file "$d/os-$os.svg"; done
  assert_contains "$f" '┤ machines ├' "machines header"
  assert_not_contains "$f" '.rounded(' "square corners"
  local s; s="$(cat "$ROOT/app/mods/_shared/status.js")"
  for os in '"desk-win"' '"desk-linux"' '"mac"' '#fabd2f' '#fe8019' '#d3869b' '#83a598'; do
    assert_contains "$s" "$os" "machine palette $os"
  done
}

test_agents_look() {
  local f; f="$(cat "$ROOT/app/mods/bok1c4-agents/main.js")"
  assert_contains "$f" '┤ agents ├' "agents header"
  assert_contains "$f" 'setAgentOrder(' "keeps agent order"
  assert_contains "$f" 'RANK' "sorts by RANK"
  assert_not_contains "$f" '.rounded(' "square corners"
}

test_mods_check() {
  if ! command -v herdr-app >/dev/null 2>&1; then echo "skip: herdr-app not on PATH"; return 0; fi
  case "$(command -v herdr-app)" in "$ROOT"/tests/stubs/*) echo "skip: herdr-app is a stub"; return 0 ;; esac
  local app="${HERDR_APP_HOME:-$HOME/.config/herdr-app}" d n=0
  for d in "$app"/mods/bok1c4-*/; do
    [ -f "$d/main.js" ] || continue
    herdr-app check "${d%/}" || { echo "check failed: $d"; return 1; }
    n=$((n + 1))
  done
  [ "$n" -gt 0 ] || echo "skip: no bok1c4-* mods installed"
}

test_apply_writes_self_json() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo" HERD_NAME=desk-win
  local a="$HERD_REPO/app" h="$HOME/.config/herdr-app"
  mkdir -p "$a/mods/bok1c4-one" "$a/mods/other" "$HERD_REPO/core"
  echo 'export default 1;' > "$a/mods/bok1c4-one/main.js"
  echo 'export default 1;' > "$a/mods/other/main.js"
  HERD_OS=linux herd_config_apply
  assert_eq '{"name":"desk-win"}' "$(cat "$h/mods/bok1c4-one/self.json")" "self.json installed"
  [ ! -e "$a/mods/bok1c4-one/self.json" ] || { echo "self.json written into the repo"; return 1; }
  [ ! -e "$h/mods/other/self.json" ] || { echo "self.json in a non-bok1c4 mod"; return 1; }
}

test_apply_without_self_name() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo"; unset HERD_NAME
  hostname() { echo stranger; }
  local a="$HERD_REPO/app" h="$HOME/.config/herdr-app"
  mkdir -p "$a/mods/bok1c4-one" "$HERD_REPO/core" "$h/mods/bok1c4-one"
  echo 'export default 1;' > "$a/mods/bok1c4-one/main.js"
  echo '{"name":"old"}' > "$h/mods/bok1c4-one/self.json"
  local rc=0; HERD_OS=linux herd_config_apply || rc=$?
  assert_eq 0 "$rc" "apply succeeds without a self name"
  [ ! -e "$h/mods/bok1c4-one/self.json" ] || { echo "stale self.json kept"; return 1; }
}

test_mods_read_self_and_platform() {
  local f
  for f in "$ROOT"/app/mods/bok1c4-spaces/main.js "$ROOT"/app/mods/bok1c4-agents/main.js; do
    assert_contains "$(cat "$f")" 'self.json' "$f reads self.json"
    assert_not_contains "$(cat "$f")" 'shared("bok1c4.self") ??' "$f does not trust the cached shared name"
  done
  assert_contains "$(cat "$ROOT/app/mods/bok1c4-spaces/main.js")" 'platformOs(window()' "local OS from window().platform"
  assert_contains "$(cat "$ROOT/app/mods/_shared/status.js")" 'export function platformOs' "platformOs exported"
}
