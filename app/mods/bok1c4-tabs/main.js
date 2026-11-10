// bok1c4 tab bar: cloned from Herdr's `tabs` (0.1.13) and restyled like tmux's
// status line (Gruvbox, JetBrains Mono, square corners). A green `herdr`
// block, then the shown space's tabs as `1:name <glyph>` (the active one on
// bg1), `+`, the Files/Changes toggles, and on the right `machine · HH:MM`
// (this computer's herd name, or the space's machine). Windows/Linux: the
// window buttons. Click selects, drag reorders, double-click renames,
// right-click opens the tab menu; the wheel steps through tabs.

import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { spaces, panes, agents, terminals, run, openOverlay, theme, window, shared, layout, settings, exec, readTextFile, appHome } from "herdr";
import { PALETTE, mark, statusBy, programLabel, selfName, hhmm, untilNextMinute } from "./status.js";

const FONT = "JetBrains Mono";

function find(node, id) {
  if (node?.id === id) return node;
  for (const child of node?.children ?? []) {
    const found = find(child, id);
    if (found) return found;
  }
  return null;
}

export default class Tabs extends View {
  init(_props, cx) {
    this.pressed = null;
    this.panels = JSON.parse(localStorage.getItem("panels") ?? "{}");
    // This computer's herd name: self.json from `herd config apply`, else the hostname.
    this.self = null;
    cx.spawn(async (cx) => {
      this.self = await selfName(exec, readTextFile, `${appHome()}/mods/bok1c4-tabs/self.json`);
      cx.notify();
    });
    // The clock: redraw when the minute turns, not more often.
    const tick = (cx) => { cx.notify(); cx.timer.after(untilNextMinute(), tick); };
    cx.timer.after(untilNextMinute(), tick);
  }

  // The side panel is remembered per space: switching shows that space's choice
  // (closed if it never had one), and opening or closing it records it.
  syncPanel(space, panel, body, enabled) {
    if (!space || !panel) return;
    const now = panel.hidden ? null : body?.active ?? null;
    if (space.id !== this.space) {
      const first = this.space === undefined;
      this.space = space.id; this.pending = null;
      if (!(first && !(space.id in this.panels))) {
        const stored = this.panels[space.id] ?? null, want = enabled.includes(stored) ? stored : null;
        if (want !== now) {
          this.pending = { want, until: Date.now() + 1000 };
          if (want) { run("layout.select", { stack: "panel-body", child: want }); run("layout.show", { id: "panel" }); }
          else run("layout.hide", { id: "panel" });
          return;
        }
      }
    }
    // Until the restore lands (or something else won), the old state isn't a choice.
    if (this.pending) {
      if (this.pending.want !== now && Date.now() < this.pending.until) return;
      this.pending = null;
    }
    if (this.panels[space.id] === now) return;
    this.panels[space.id] = now;
    localStorage.setItem("panels", JSON.stringify(this.panels));
  }

  // A tab nobody named is called after what runs in it, as tmux does.
  label(c, ps) {
    if (c.named) return c.name;
    const mine = ps.filter((p) => p.tab === c.id);
    const p = mine.find((x) => x.program?.agent) ?? mine.find((x) => x.focused) ?? mine[0];
    return p ? (p.mod ?? programLabel(p.program)) || c.name : c.name;
  }

  render() {
    const t = theme();
    const space = spaces().find(p => p.active);
    const shown = space?.tabs ?? [];
    const ps = panes();
    // From its agents (error from the core): Herdr calls an error blocked.
    const byTab = statusBy(agents(), terminals(), "tab");
    const stop = (_e, cx) => cx.stop_propagation();
    const seg = () => h_flex().h_full().px(8).flex_none().items_center();
    const button = (id, label, action, danger) => div().id(id).h_full().px(8).flex_none().flex().items_center().justify_center().text_color(t.muted)
      .hover(s => s.bg(danger ? PALETTE.red : PALETTE.bg1).text_color(danger ? PALETTE.bg0_h : t.foreground))
      .on_mouse_down("left", stop).on_click(action).child(label);
    const item = (c, i) => {
      const status = byTab.get(c.id) ?? c.status;
      return seg().id(`tab-${c.id}`).gap(0).cursor_pointer()
        .when(c.active, el => el.bg(PALETTE.bg1))
        .when(!c.active, el => el.hover(s => s.bg(PALETTE.bg0)))
        .on_mouse_down("left", (e, cx) => { cx.stop_propagation(); this.pressed = i; if (e.click_count === 2) run("tab.rename", { id: c.id }); })
        .on_mouse_up("left", () => {
          const from = this.pressed; this.pressed = null;
          if (from !== null && from !== i) run("tab.move", { id: shown[from].id, index: space.tabs.findIndex(x => x.id === c.id) + 1 });
          else run("tab.select", { id: c.id });
        })
        .on_mouse_down("right", (_e, cx) => { cx.stop_propagation(); openOverlay({ mod: "menu", kind: "popup", width: 200, props: { tab: "tab", target: { id: c.id, space: space.id } } }); })
        .child(div().flex_none().text_color(t.muted).child(`${c.index}:`))
        .child(div().max_w(170).truncate().text_color(c.active ? t.foreground : t.muted).child(this.label(c, ps)))
        .when(c.zoomed, el => el.child(div().flex_none().text_color(t.muted).child("Z")))
        .when(status != null && status !== "idle", el => el.child(div().flex_none().w(6)).child(mark(status, 12)));
    };
    const root = layout(), sidebar = find(root, "sidebar"), w = window();
    // Old saved rails and a dragged-narrow sidebar can be smaller than the window buttons.
    const lightsPadding = w?.platform === "macos" && w.titlebar === "none" && !w.fullscreen && root?.traffic_lights
      ? Math.max(0, (root.traffic_lights[0] + 64) / settings().zoom - (sidebar?.hidden ? 0 : sidebar?.size?.px ?? 0))
      : 0;
    const panel = find(root, "panel"), body = find(root, "panel-body");
    const enabled = shared("workspace.panels") ?? ["files", "changes"];
    this.syncPanel(space, panel, body, enabled);
    const panelButton = (id, label) => {
      const on = panel && !panel.hidden && body?.active === id;
      return seg().id(`panel-${id}`).text_color(on ? t.foreground : t.muted)
        .when(on, el => el.bg(PALETTE.bg1))
        .hover(s => s.bg(PALETTE.bg1)).on_mouse_down("left", stop)
        .on_click(() => {
          if (on) run("layout.hide", { id: "panel" });
          else { run("layout.select", { stack: "panel-body", child: id }); run("layout.show", { id: "panel" }); }
        }).child(label);
    };
    const machine = space?.machine ?? this.self ?? "local";
    return h_flex().size_full().min_w(0).pl(lightsPadding).items_center().bg(t.chrome).border_b(1).border_color(PALETTE.bg2)
      .font_family(FONT).text_size(13)
      .on_mouse_up("left", () => { this.pressed = null; })
      .on_scroll_wheel(e => { if (Math.abs(e.delta.y) >= 1) run(e.delta.y > 0 ? "tab.prev" : "tab.next"); })
      .child(seg().bg(PALETTE.green).text_color(PALETTE.bg0_h).font_medium().child("herdr"))
      .child(h_flex().id("tab-scroll").flex_1().min_w(0).h_full().items_center().overflow_x_scrollbar().children(shown.map(item))
        .child(button("tab-new", "+", () => openOverlay({ mod: "new-menu", kind: "popup", width: 250, height: 512 }))))
      .when(enabled.includes("files"), el => el.child(panelButton("files", "files")))
      .when(enabled.includes("changes"), el => el.child(panelButton("changes", "changes")))
      .child(seg().text_color(t.muted).child(`${machine} · ${hhmm()}`))
      .when(w?.buttons, el => el.child(button("minimize", w.platform === "windows" ? svg("mods/bok1c4-tabs/win-min.svg").size(14) : "−", () => run("window.minimize")))
        .child(button("maximize", w.platform === "windows" ? svg(`mods/bok1c4-tabs/${w.maximized ? "win-restore" : "win-max"}.svg`).size(14) : "□", () => run("window.maximize")))
        .child(button("close-window", w.platform === "windows" ? svg("mods/bok1c4-tabs/win-close.svg").size(14) : "×", () => run("window.close"), true)));
  }
}
