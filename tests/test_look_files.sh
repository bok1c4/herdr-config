#!/usr/bin/env bash
# Tests for the shipped look/keys files (app/).

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

BASE_BINDINGS='
ctrl-shift-h|pane.go:left
ctrl-shift-j|pane.go:down
ctrl-shift-k|pane.go:up
ctrl-shift-l|pane.go:right
alt-shift-h|pane.swap:left
alt-shift-j|pane.swap:down
alt-shift-k|pane.swap:up
alt-shift-l|pane.swap:right
ctrl-shift-\\|pane.split:right
ctrl-shift-o|pane.split:right
ctrl-shift--|pane.split:down
ctrl-shift-e|pane.split:down
ctrl-shift-z|pane.zoom
ctrl-shift-x|pane.close
ctrl-shift-t|tab.new
ctrl-shift-w|tab.close
alt-]|tab.next
alt-[|tab.prev
ctrl-tab|tab.next
ctrl-shift-tab|tab.prev
ctrl-1|tab.select:1
ctrl-5|tab.select:5
ctrl-9|tab.select:9
alt-1|space.select:1
alt-5|space.select:5
alt-9|space.select:9
ctrl-shift-pagedown|space.next
ctrl-shift-pageup|space.prev
ctrl-shift-n|space.new
alt-down|agent.next
alt-up|agent.prev
ctrl-shift-b|layout.toggle:sidebar
ctrl-shift-p|app.palette
ctrl-shift-m|mod.open:picker
ctrl-shift-y|layout.switch
ctrl-,|app.settings
ctrl-shift-/|app.help
f2|tab.rename
shift-f2|space.rename
ctrl-=|app.zoom_in
ctrl--|app.zoom_out
ctrl-0|app.zoom_reset
'

test_keys_table() {
  load_herd
  local os out line k a
  for os in windows macos linux; do
    out="$(herd_build_keys "$os")"
    while IFS='|' read -r k a; do
      [ -n "$k" ] || continue
      assert_contains "$out" "\"$k\": \"$a\"" "$os: $k"
    done <<< "$BASE_BINDINGS"
  done
}

test_keys_leave_vim_alone() {
  load_herd
  local os out k
  for os in windows macos linux; do
    out="$(herd_build_keys "$os")"
    for k in alt-h alt-j alt-k alt-l alt-left alt-right ctrl-h ctrl-j ctrl-k ctrl-l; do
      case "$os:$k" in macos:alt-left|macos:alt-right) continue;; esac  # terminal-section word jumps, see below
      assert_not_contains "$out" "\"$k\"" "$os binds $k"
    done
  done
  # the global section never binds alt-left/right on any OS
  for os in windows macos linux; do
    assert_not_contains "$(sed '1d;$d' "$ROOT/app/keys.base.json")" '"alt-left"' "base alt-left"
    assert_not_contains "$(sed '1d;$d' "$ROOT/app/keys.base.json")" '"alt-right"' "base alt-right"
  done
}

test_terminal_overlays() {
  load_herd
  local os out
  for os in windows linux; do
    out="$(herd_build_keys "$os")"
    assert_contains "$out" '"ctrl-shift-c": "terminal.copy"' "$os copy"
    assert_contains "$out" '"ctrl-shift-v": "terminal.paste"' "$os paste"
    assert_contains "$out" '"ctrl-shift-f": "terminal.search"' "$os search"
    assert_contains "$out" '"ctrl-v": "terminal.paste_image"' "$os image paste"
  done
  out="$(herd_build_keys macos)"
  assert_contains "$out" '"cmd-c": "terminal.copy"' "mac copy"
  assert_contains "$out" '"cmd-v": "terminal.paste"' "mac paste"
  assert_contains "$out" '"cmd-f": "terminal.search"' "mac search"
}

test_theme_shape() {
  local t="$ROOT/app/themes/gruvbox-bok1c4.json" c
  assert_file "$t"
  local s; s="$(cat "$t")"
  assert_contains "$s" '"background": "#1d2021"' bg
  assert_contains "$s" '"foreground": "#ebdbb2"' fg
  assert_contains "$s" '"selection": "#fabd2f"' sel
  assert_contains "$s" '"ansi": [' ansi
  local n=0
  for c in '#282828' '#cc241d' '#98971a' '#d79921' '#458588' '#b16286' '#689d6a' '#a89984' \
           '#928374' '#fb4934' '#b8bb26' '#fabd2f' '#83a598' '#d3869b' '#8ec07c' '#ebdbb2'; do
    assert_contains "$(tr -d '\n' < "$t" | sed 's/.*"ansi"//; s/\].*//')" "\"$c\"" "ansi $c"
    n=$((n+1))
  done
  assert_eq 16 "$n" "16 colors"
  assert_eq 16 "$(tr -d '\n' < "$t" | sed 's/.*"ansi"//; s/\].*//' | grep -o '#[0-9a-f]\{6\}' | wc -l | tr -d ' ')" "ansi count"
}

test_settings() {
  local s; s="$(cat "$ROOT/app/settings.json")"
  assert_contains "$s" '"theme": "gruvbox-bok1c4"' theme
  assert_contains "$s" '"font": "JetBrains Mono"' font
  assert_contains "$s" '"ui_font": "JetBrains Mono"' ui_font
  assert_contains "$s" '"pane_scrollbars": true' scrollbars
  assert_contains "$s" '"zoom": 1.2' zoom
  assert_contains "$s" '"enabled": true' sounds
  assert_contains "$s" '"font_size": 14' font_size
  assert_contains "$s" '"font_ligatures": false' ligatures
}

test_assert_json_sane_rejects_bad() {
  assert_json_sane '{"a": 1}' ok
  assert_json_sane '{"a": "x,}", "b": ["]"]}' commas-in-strings-ok
  if assert_json_sane '{"a": 1,}' trailing >/dev/null; then echo 'accepted bad json'; return 1; fi
  if assert_json_sane '{"a": [1,
  ]}' trailing-array >/dev/null; then echo "accepted bad json"; return 1; fi
  if assert_json_sane '{"a": {"b": 1}' unbalanced >/dev/null; then echo 'accepted bad json'; return 1; fi
  if assert_json_sane '{"a": 1,, "b": 2}' dbl >/dev/null; then echo 'accepted bad json'; return 1; fi
  if assert_json_sane '' empty >/dev/null; then echo 'accepted bad json'; return 1; fi
  if assert_json_sane '[1]' notobject >/dev/null; then echo 'accepted bad json'; return 1; fi
}

test_json_valid() {
  load_herd
  local os
  for os in windows macos linux; do
    assert_json_sane "$(herd_build_keys "$os")" "keys $os"
  done
  assert_json_sane "$ROOT/app/themes/gruvbox-bok1c4.json" theme
  assert_json_sane "$ROOT/app/settings.json" settings
}

test_terminal_overlays_complete() {
  load_herd
  local os out term
  for os in windows linux; do
    out="$(herd_build_keys "$os")"
    assert_contains "$out" '"ctrl-backspace": "send:\u0017"' "$os ctrl-backspace"
    assert_contains "$out" '"ctrl-left": "send:\u001bb"' "$os ctrl-left"
    assert_contains "$out" '"ctrl-right": "send:\u001bf"' "$os ctrl-right"
    assert_contains "$out" '"ctrl-insert": "terminal.copy"' "$os ctrl-insert"
    assert_contains "$out" '"shift-insert": "terminal.paste"' "$os shift-insert"
    assert_not_contains "$out" '"cmd-' "$os has cmd- keys"
  done
  out="$(herd_build_keys macos)"
  assert_contains "$out" '"alt-left": "send:\u001bb"' "mac alt-left"
  assert_contains "$out" '"alt-right": "send:\u001bf"' "mac alt-right"
  assert_contains "$out" '"alt-backspace": "send:\u0017"' "mac alt-backspace"
  assert_contains "$out" '"ctrl-v": "terminal.paste_image"' "mac image paste"
  # alt-left/right only inside the terminal section
  term="$(printf '%s\n' "$out" | sed -n '/^  "terminal": {/,/^  }/p')"
  assert_contains "$term" '"alt-left"' "alt-left in terminal"
  assert_contains "$term" '"alt-right"' "alt-right in terminal"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n '/^  "global": {/,/^  },\{0,1\}$/p')" '"alt-left"' "alt-left in global"
  assert_not_contains "$(printf '%s\n' "$out" | sed -n '/^  "global": {/,/^  },\{0,1\}$/p')" '"alt-right"' "alt-right in global"
}
