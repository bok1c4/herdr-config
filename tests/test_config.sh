#!/usr/bin/env bash
# Tests for herd config apply/capture.

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

# Build a temp repo layout with fixture app/core files; sets HERD_REPO.
mk_repo() {
  export HERD_REPO="$(mktemp -d)/repo"
  mkdir -p "$HERD_REPO/app/themes" "$HERD_REPO/core"
  echo '{"theme":"gruvbox"}' > "$HERD_REPO/app/settings.json"
  echo '{"name":"gruvbox"}' > "$HERD_REPO/app/themes/gruvbox-bok1c4.json"
  printf '{\n  "global": {\n    "quit": "ctrl-q"\n  }\n}\n' > "$HERD_REPO/app/keys.base.json"
  printf '{\n  "terminal": {\n    "copy": "ctrl-c"\n  }\n}\n' > "$HERD_REPO/app/keys.linux.json"
  printf '{\n  "terminal": {\n    "copy": "cmd-c"\n  }\n}\n' > "$HERD_REPO/app/keys.macos.json"
  printf '{\n  "terminal": {\n    "copy": "ctrl-shift-c"\n  }\n}\n' > "$HERD_REPO/app/keys.windows.json"
  echo 'core-cfg' > "$HERD_REPO/core/config.toml"
}

test_os_override() {
  load_herd
  assert_eq macos "$(HERD_OS=macos herd_os)" "os override"
}

test_core_home_windows() {
  mk_sandbox; load_herd
  assert_eq "$APPDATA/herdr-core" "$(HERD_OS=windows herd_core_home)" "windows core home"
  assert_eq "$HOME/.config/herdr-core" "$(HERD_OS=linux herd_core_home)" "linux core home"
}

test_apply_copies_into_home_with_space() {
  mk_sandbox; mk_repo; load_herd
  HERD_OS=linux herd_config_apply
  assert_file "$HOME/.config/herdr-app/settings.json"
  assert_file "$HOME/.config/herdr-app/themes/gruvbox-bok1c4.json"
  assert_eq "$(cat "$HERD_REPO/app/settings.json")" "$(cat "$HOME/.config/herdr-app/settings.json")" "settings equal"
  assert_eq "$(cat "$HERD_REPO/app/themes/gruvbox-bok1c4.json")" "$(cat "$HOME/.config/herdr-app/themes/gruvbox-bok1c4.json")" "theme equal"
  assert_file "$HOME/.config/herdr-app/keys.json"
  [ ! -e "$HOME/.config/herdr-app/keys.base.json" ] || { echo "part file installed"; return 1; }
  assert_file "$HOME/.config/herdr-core/config.toml"
}

test_apply_never_touches_unsynced() {
  mk_sandbox; mk_repo; load_herd
  local a="$HERD_REPO/app" h="$HOME/.config/herdr-app" f
  mkdir -p "$a/data" "$a/layouts/.state" "$a/mods/_shared"
  for f in view.json shared.json seen.json installed.json window.json data/x.json \
           layouts/.state/s.json foo.error mods/_shared/status.js; do echo seeded > "$a/$f"; done
  echo '{"theme":"gruvbox"}' > "$a/ok.json"
  HERD_OS=linux herd_config_apply
  assert_file "$h/keys.json"; assert_file "$h/ok.json"
  for f in view.json shared.json seen.json installed.json window.json data/x.json \
           layouts/.state/s.json foo.error mods/_shared/status.js keys.base.json keys.windows.json; do
    [ ! -e "$h/$f" ] || { echo "leaked into live home: $f"; return 1; }
  done
  # pre-existing live files stay untouched
  echo live-view > "$h/view.json"
  HERD_OS=linux herd_config_apply
  assert_eq live-view "$(cat "$h/view.json")" "view.json untouched"
}

test_apply_backs_up_changed_live_file() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  echo old-settings > "$h/settings.json"
  HERD_OS=linux herd_config_apply
  local b; b="$(ls "$h"/settings.json.bak-* | head -1)"
  assert_eq old-settings "$(cat "$b")" "backup content"
  assert_eq "$(cat "$HERD_REPO/app/settings.json")" "$(cat "$h/settings.json")" "new content"
}

test_apply_idempotent() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  echo old > "$h/settings.json"
  HERD_OS=linux herd_config_apply
  local n1; n1="$(ls "$h" | grep -c '\.bak-' || true)"
  HERD_OS=linux herd_config_apply
  local n2; n2="$(ls "$h" | grep -c '\.bak-' || true)"
  assert_eq "$n1" "$n2" "no new backups"
}

test_build_keys_merges_sections() {
  mk_sandbox; mk_repo; load_herd
  local out; out="$(herd_build_keys macos)"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '"global"')" "global once"
  assert_eq 1 "$(printf '%s\n' "$out" | grep -c '"terminal"')" "terminal once"
  assert_contains "$out" "cmd-c" "macos overlay"
  out="$(herd_build_keys linux)"
  assert_not_contains "$out" "cmd-c" "no mac overlay on linux"
  assert_contains "$out" "ctrl-c" "linux overlay"
}

test_headless_skips_app() {
  mk_sandbox; mk_repo; load_herd
  HERD_OS=linux herd_main config apply --headless
  assert_file "$HOME/.config/herdr-core/config.toml"
  [ ! -d "$HOME/.config/herdr-app" ] || { echo "herdr-app created"; return 1; }
}

test_capture_splits_keys() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  echo '{"theme":"live"}' > "$h/settings.json"
  cat > "$h/keys.json" <<'K'
{
  "global": {
    "quit": "ctrl-x"
  },
  "terminal": {
    "copy": "ctrl-y"
  }
}
K
  HERD_OS=linux herd_config_capture
  assert_eq '{"theme":"live"}' "$(cat "$HERD_REPO/app/settings.json")" "settings captured"
  assert_contains "$(cat "$HERD_REPO/app/keys.base.json")" '"quit": "ctrl-x"' "base has global"
  assert_not_contains "$(cat "$HERD_REPO/app/keys.base.json")" "ctrl-y" "base lacks terminal"
  assert_contains "$(cat "$HERD_REPO/app/keys.linux.json")" '"copy": "ctrl-y"' "os has terminal"
  assert_not_contains "$(cat "$HERD_REPO/app/keys.linux.json")" "ctrl-x" "os lacks global"
  # round trip
  local out; out="$(herd_build_keys linux)"
  assert_contains "$out" '"global"' "rt global"; assert_contains "$out" '"terminal"' "rt terminal"
}

mk_live_keys() { # file; global, terminal, layout:terminals, mod:editor
  cat > "$1" <<'K'
{
  "global": {
    "quit": "ctrl-x"
  },
  "terminal": {
    "copy": "ctrl-y"
  },
  "layout:terminals": {
    "split": "ctrl-s"
  },
  "mod:editor": {
    "save": "ctrl-w"
  }
}
K
}

test_capture_apply_roundtrip_keeps_all_sections() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  mk_live_keys "$h/keys.json"
  HERD_OS=linux herd_config_capture
  assert_contains "$(cat "$HERD_REPO/app/keys.base.json")" '"layout:terminals"' "base has layout"
  assert_not_contains "$(cat "$HERD_REPO/app/keys.linux.json")" "layout:terminals" "os lacks layout"
  rm "$h/keys.json"
  HERD_OS=linux herd_config_apply
  local k; k="$(cat "$h/keys.json")"
  for s in '"global"' '"terminal"' '"layout:terminals"' '"mod:editor"' ctrl-s ctrl-w; do
    assert_contains "$k" "$s" "roundtrip $s"
  done
}

test_capture_one_line_empty_section() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  printf '{\n  "global": {},\n  "terminal": {\n    "copy": "ctrl-y"\n  },\n  "mod:m": {\n    "a": "b"\n  }\n}\n' > "$h/keys.json"
  HERD_OS=linux herd_config_capture
  assert_contains "$(cat "$HERD_REPO/app/keys.base.json")" '"global": {}' "global kept"
  assert_contains "$(cat "$HERD_REPO/app/keys.base.json")" '"mod:m"' "later section kept"
  assert_contains "$(cat "$HERD_REPO/app/keys.linux.json")" 'ctrl-y' "terminal kept"
}

test_capture_missing_terminal_writes_empty_object() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  printf '{\n  "global": {\n    "quit": "q"\n  }\n}\n' > "$h/keys.json"
  HERD_OS=linux herd_config_capture
  assert_contains "$(cat "$HERD_REPO/app/keys.linux.json")" '"terminal": {}' "empty terminal"
  assert_contains "$(cat "$HERD_REPO/app/keys.base.json")" '"quit": "q"' "global kept"
}

test_capture_missing_global_fails_without_writing() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  printf '{\n  "terminal": {\n    "copy": "x"\n  }\n}\n' > "$h/keys.json"
  echo '{"theme":"live"}' > "$h/settings.json"
  local before; before="$(cat "$HERD_REPO/app/keys.base.json" "$HERD_REPO/app/keys.linux.json" "$HERD_REPO/app/settings.json")"
  local err rc=0; err="$(HERD_OS=linux herd_config_capture 2>&1)" || rc=$?
  [ "$rc" -ne 0 ] || { echo "expected failure"; return 1; }
  assert_contains "$err" "global" "stderr message"
  assert_eq "$before" "$(cat "$HERD_REPO/app/keys.base.json" "$HERD_REPO/app/keys.linux.json" "$HERD_REPO/app/settings.json")" "repo untouched"
}

test_capture_unclosed_section_fails() {
  mk_sandbox; mk_repo; load_herd
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  printf '{\n  "global": {\n    "quit": "q"\n' > "$h/keys.json"
  local before; before="$(cat "$HERD_REPO/app/keys.base.json")"
  local rc=0; HERD_OS=linux herd_config_capture 2>/dev/null || rc=$?
  [ "$rc" -ne 0 ] || { echo "expected failure"; return 1; }
  assert_eq "$before" "$(cat "$HERD_REPO/app/keys.base.json")" "repo untouched"
}

test_repo_resolves_symlink() {
  mk_sandbox
  local d; d="$(mktemp -d)"
  mkdir -p "$d/real/bin" "$d/link"
  cp "$ROOT/bin/herd" "$d/real/bin/herd"
  MSYS=winsymlinks:nativestrict ln -s "$d/real/bin/herd" "$d/link/herd" 2>/dev/null || true
  if [ ! -L "$d/link/herd" ]; then echo "SKIP: cannot create real symlink here"; return 0; fi
  local out; out="$(env -u HERD_REPO HERD_LIB_ONLY=1 bash -c 'source "$1"; herd_repo' _ "$d/link/herd")"
  assert_eq "$(cd "$d/real" && pwd)" "$out" "symlink resolved to real repo"
}
