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
  local h="$HOME/.config/herdr-app"; mkdir -p "$h"
  echo live-view > "$h/view.json"; echo live-shared > "$h/shared.json"
  HERD_OS=linux herd_config_apply
  assert_eq live-view "$(cat "$h/view.json")" "view.json"
  assert_eq live-shared "$(cat "$h/shared.json")" "shared.json"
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
