// bok1c4 sidebar chrome: cloned from Herdr's `workspace-chrome` (0.1.13) and
// restyled (Gruvbox, JetBrains Mono, square corners). The brand block: the
// pixel penguin (prtf's PixelIcon, 14x16 at 2px) and `herdr` in yellow, with
// search and fold-the-sidebar buttons. With `props.footer`: one 24px row
// level with the status bar, `settings` (a dot when an update is ready) and
// `+ machine`. On the narrow rail: icons only.

import { View, div, image, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { theme, run, props, window, shared, setShared, updates, layout } from "herdr";
import { PALETTE } from "./status.js";

const FONT = "JetBrains Mono";

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

// The sidebar's rail goes by its width, not a flag: dragging its edge narrows it too.
const narrow = () => (find(layout(), "sidebar")?.size?.px ?? Infinity) < 160;

// To the rail (on macOS wide enough for the traffic lights), or back to the width it had.
function toggleSidebar() {
  const width = find(layout(), "sidebar")?.size?.px;
  if (!narrow()) setShared("sidebar.width", width);
  // Mods edited before the rail went by width still read the flag.
  setShared("sidebar.collapsed", !narrow());
  run("layout.resize", { id: "sidebar", px: narrow() ? (shared("sidebar.width") ?? 268) : window()?.platform === "macos" ? 76 : 44 });
}

export default class WorkspaceChrome extends View {
  button(id, label, action, tip) {
    const t = theme();
    return div().id(id).h(24).px(6).flex_none().flex().items_center().justify_center().text_color(t.muted)
      .hover(s => s.bg(PALETTE.bg1).text_color(t.foreground)).tooltip(tip)
      .on_mouse_down("left", (_e, cx) => cx.stop_propagation()).on_click(action).child(label);
  }

  footer(t, collapsed) {
    const item = (id, icon, label, action) => h_flex().id(id).h_full().px(collapsed ? 0 : 8).gap(6).items_center()
      .when(collapsed, el => el.flex_1().justify_center())
      .text_color(t.muted).hover(s => s.bg(PALETTE.bg1).text_color(t.foreground)).cursor_pointer()
      .on_click(action).child(svg(`mods/bok1c4-chrome/${icon}.svg`).size(12))
      .when(!collapsed, el => el.child(label));
    return h_flex().size_full().bg(t.chrome).border_t(1).border_color(PALETTE.bg2).font_family(FONT).text_size(12)
      .child(item("settings", "settings", "settings", () => run("app.settings"))
        .when(Boolean(updates().app.ready), el => el.child(div().size(6).bg(PALETTE.yellow))))
      .when(!collapsed, el => el.child(item("machine", "plus", "machine", () => run("mod.open", { name: "machine-add" }))));
  }

  render() {
    const t = theme();
    const collapsed = narrow();
    if (props()?.footer) return this.footer(t, collapsed);
    const mac = window()?.platform === "macos" && !window()?.fullscreen;
    const penguin = image("mods/bok1c4-chrome/penguin.svg").w(28).h(32).flex_none();
    if (collapsed) {
      // On the macOS rail the traffic lights fill the row; the agents list's » unfolds it.
      return h_flex().size_full().bg(t.chrome).items_center().justify_center()
        .when(!mac, el => el.child(div().id("sidebar-toggle").tooltip("Unfold the sidebar")
          .on_mouse_down("left", (_e, cx) => cx.stop_propagation()).on_click(toggleSidebar).child(penguin)));
    }
    return h_flex().size_full().bg(t.chrome).pl(mac ? 76 : 10).pr(6).gap(2).items_center().font_family(FONT)
      .child(h_flex().flex_1().min_w(0).gap(8).items_center()
        .child(penguin)
        .child(div().text_size(15).font_medium().text_color(PALETTE.yellow).child("herdr")))
      .child(this.button("search", svg("mods/bok1c4-chrome/search.svg").size(14), () => run("mod.open", { name: "picker" }), "Find a space or tab"))
      .child(this.button("sidebar-toggle", svg("mods/bok1c4-chrome/sidebar.svg").size(14), toggleSidebar, "Fold the sidebar"));
  }
}
