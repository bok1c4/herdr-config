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

# Animation only through gpui-kit's native frames/loop: in status.js's
# mark(), which every bok1c4 mod imports.
test_native_animation() {
  local s="$ROOT/app/mods/_shared/status.js" d
  assert_contains "$(cat "$s")" '.frames(SPINNER, SPIN_MS)' "status.js spins with frames"
  assert_contains "$(cat "$s")" '.loop("opacity", PULSE)' "status.js pulses with loop"
  for d in $(repo_mods); do
    assert_contains "$(cat "$d/main.js")" 'from "./status.js"' "$d imports ./status.js"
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

# --- Task 9: the bok1c4 layout and its tabs, pane header, status bar, brand ---

LAYOUT_JSON="$ROOT/app/layouts/bok1c4.json"

# The json_flat path of the node whose id is $2 ("" when none).
node_path() { # file id
  json_flat "$1" | awk -F'\t' -v id="$2" '$2 == id && $1 ~ /(^|\.)id$/ { sub(/\.id$/, "", $1); print $1; exit }'
}

test_layout_json_sane() {
  assert_file "$LAYOUT_JSON"
  assert_json_sane "$LAYOUT_JSON" "bok1c4.json"
  assert_eq "main" "$(json_get "$LAYOUT_JSON" '.cloned_from.name')" "cloned from main"
}

# Ruling R3: match `"mod": "<name>"`; node ids like "spaces" may stay.
test_layout_uses_clones() {
  local f m; assert_file "$LAYOUT_JSON"; f="$(cat "$LAYOUT_JSON")"
  for m in bok1c4-spaces bok1c4-agents bok1c4-tabs bok1c4-pane bok1c4-status bok1c4-chrome; do
    grep -qE "\"mod\": *\"$m\"" "$LAYOUT_JSON" || { echo "layout does not use $m"; return 1; }
  done
  for m in spaces agents tabs pane workspace-status workspace-chrome; do
    if grep -qE "\"mod\": *\"$m\"" "$LAYOUT_JSON"; then echo "layout still uses shipped $m"; return 1; fi
  done
}

test_layout_square() {
  local radii
  assert_file "$LAYOUT_JSON"
  radii="$(grep -oE '"radius": *[0-9.]+' "$LAYOUT_JSON" | grep -vE ': *0$' || true)"
  assert_eq "" "$radii" "every radius is 0"
  grep -qE '"radius": *0' "$LAYOUT_JSON" || { echo "pane frame radius not set to 0"; return 1; }
  assert_eq "layouts/bok1c4.svg" "$(json_get "$LAYOUT_JSON" '.preview')" "root preview"
  assert_not_contains "$(cat "$LAYOUT_JSON")" '"shadow"' "no shadows"
}

test_layout_has_status_bar() {
  local work last
  assert_file "$LAYOUT_JSON"
  work="$(node_path "$LAYOUT_JSON" work)"
  [ -n "$work" ] || { echo "no work column"; return 1; }
  assert_eq "column" "$(json_get "$LAYOUT_JSON" "$work.type")" "work is a column"
  last="$(json_flat "$LAYOUT_JSON" | awk -F'\t' -v p="$work.children[" '
    index($1, p) == 1 { r = substr($1, length(p) + 1); split(r, a, "]"); if (a[1] + 0 > m) m = a[1] + 0 }
    END { print m + 0 }')"
  assert_eq "bok1c4-status" "$(json_get "$LAYOUT_JSON" "$work.children[$last].content.mod")" "last child of work"
  assert_eq "block" "$(json_get "$LAYOUT_JSON" "$work.children[$last].type")" "status is a block"
  assert_eq "24" "$(json_get "$LAYOUT_JSON" "$work.children[$last].size.px")" "status bar 24 px"
}

# Pane frames: gap 6, 1px bg2 border, yellow focus, square, the bok1c4-pane header.
test_layout_pane_frames() {
  local main pane
  main="$(node_path "$LAYOUT_JSON" main)"
  [ -n "$main" ] || { echo "no main block"; return 1; }
  pane="$main.content.pane"
  assert_eq "active" "$(json_get "$LAYOUT_JSON" "$main.content.tab")" "main shows the active tab"
  assert_eq "6" "$(json_get "$LAYOUT_JSON" "$pane.gap")" "pane gap"
  assert_eq "0" "$(json_get "$LAYOUT_JSON" "$pane.radius")" "pane radius"
  assert_eq "1" "$(json_get "$LAYOUT_JSON" "$pane.border.width")" "pane border width"
  assert_eq "#504945" "$(json_get "$LAYOUT_JSON" "$pane.border.color")" "pane border bg2"
  assert_eq "#fabd2f" "$(json_get "$LAYOUT_JSON" "$pane.focus.color")" "focus border yellow"
  assert_eq "bok1c4-pane" "$(json_get "$LAYOUT_JSON" "$pane.header.content.mod")" "pane header mod"
  assert_eq "#504945" "$(json_get "$LAYOUT_JSON" '.divider.color')" "root divider bg2"
}

test_layout_preview_svg() {
  local f="$ROOT/app/layouts/bok1c4.svg"
  assert_file "$f"
  assert_contains "$(head -c 200 "$f")" "<svg" "preview is an svg"
  assert_contains "$(cat "$f")" "#fabd2f" "preview uses the yellow accent"
}

test_apply_installs_layout() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo"
  local a="$HERD_REPO/app" h="$HOME/.config/herdr-app"
  mkdir -p "$a/layouts" "$HERD_REPO/core"
  echo '{"id":"root","preview":"layouts/x.svg"}' > "$a/layouts/x.json"
  echo '<svg/>' > "$a/layouts/x.svg"
  HERD_OS=linux herd_config_apply
  assert_eq "$(cat "$a/layouts/x.json")" "$(cat "$h/layouts/x.json")" "layout installed"
  assert_file "$h/layouts/x.svg"
}

# One mark(): the glyph element lives in status.js, every mod imports it.
test_shared_mark() {
  local s f; s="$(cat "$ROOT/app/mods/_shared/status.js")"
  assert_contains "$s" 'export function mark(' "status.js exports mark"
  assert_contains "$s" '.frames(SPINNER' "mark spins with frames"
  assert_contains "$s" '.loop("opacity"' "mark pulses with loop"
  for f in spaces agents tabs pane status; do
    f="$ROOT/app/mods/bok1c4-$f/main.js"; assert_file "$f"
    assert_not_contains "$(cat "$f")" 'function mark(' "$f has no own mark()"
    assert_contains "$(cat "$f")" 'mark(' "$f draws statuses with mark()"
    assert_contains "$(cat "$f")" 'from "./status.js"' "$f imports ./status.js"
  done
}

test_no_rounded_corners() {
  local d
  for d in $(repo_mods); do
    assert_not_contains "$(cat "$d/main.js")" '.rounded(' "$d square corners"
  done
}

test_tabs_look() {
  local f; f="$(cat "$ROOT/app/mods/bok1c4-tabs/main.js")"
  assert_contains "$f" '"herdr"' "green herdr block"
  assert_contains "$f" 'PALETTE.green' "herdr block is green"
  assert_contains "$f" '`${c.index}:`' "tmux-style index"
  assert_contains "$f" 'PALETTE.bg1' "active tab on bg1"
  assert_contains "$f" 'hhmm(' "clock"
  assert_contains "$f" 'self.json' "reads the self name"
}

test_pane_header_look() {
  local f; f="$(cat "$ROOT/app/mods/bok1c4-pane/main.js")"
  # The brackets are drawn as 1px lines so they meet the frame's top border
  # (a font glyph leaves a gap above it).
  assert_contains "$f" '┤ <glyph> <program> · <title> ├' "title shape"
  assert_contains "$f" 'bracket("left"' "left bracket"
  assert_contains "$f" 'bracket("right"' "right bracket"
  assert_contains "$f" '.h_full().bg(color)' "bracket stem spans the header"
  assert_contains "$f" 'PALETTE.yellow' "yellow when focused"
}

test_status_bar_look() {
  local f; f="$(cat "$ROOT/app/mods/bok1c4-status/main.js")"
  assert_contains "$f" '"utf-8"' "utf-8 segment"
  assert_contains "$f" 'toUpperCase()' "machine name upper case"
  for c in PALETTE.yellow PALETTE.bg1 PALETTE.aqua PALETTE.bg0_h; do
    assert_contains "$f" "$c" "status bar uses $c"
  done
  assert_contains "$f" 'hhmm(' "clock"
  assert_contains "$f" 'self.json' "reads the self name"
  assert_file "$ROOT/app/mods/bok1c4-status/git-branch.svg"
}

test_brand_penguin() {
  local d="$ROOT/app/mods/bok1c4-chrome"
  assert_file "$d/penguin.svg"
  assert_contains "$(cat "$d/main.js")" 'mods/bok1c4-chrome/penguin.svg' "brand shows the penguin"
  assert_contains "$(cat "$d/penguin.svg")" '#fabd2f' "penguin feet yellow"
}

test_clock_helpers() {
  local s; s="$(cat "$ROOT/app/mods/_shared/status.js")"
  assert_contains "$s" 'export function hhmm(' "hhmm exported"
  assert_contains "$s" 'export function untilNextMinute(' "untilNextMinute exported"
}

# Herdr reports a core `error` terminal as `blocked` in agents(), a tab's and a
# space's status: tabs and spaces take their status from their agents, error
# from terminals() (statusBy), so an erroring agent shows ✗, not ▲.
test_status_by_agents() {
  local s; s="$(cat "$ROOT/app/mods/_shared/status.js")"
  assert_contains "$s" 'export function statusBy(' "status.js exports statusBy"
  assert_contains "$(cat "$ROOT/app/mods/bok1c4-tabs/main.js")" 'statusBy(agents(), terminals(), "tab")' "tabs use statusBy"
  assert_contains "$(cat "$ROOT/app/mods/bok1c4-spaces/main.js")" 'statusBy(agents(), terminals(), "space")' "spaces use statusBy"
  assert_not_contains "$(cat "$ROOT/app/mods/bok1c4-tabs/main.js")" 'topStatus([c.status, "error"])' "no blocked-beats-error raise"
}
