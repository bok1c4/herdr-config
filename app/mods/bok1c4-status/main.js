// bok1c4 status bar: cloned from Herdr's `workspace-status` (0.1.13) and
// restyled like Neovim's lualine (Gruvbox, JetBrains Mono, square segments):
// MACHINE on yellow (this computer; a space on another machine shows that
// machine in its own color) | git branch on bg1 | folder | agent counts
// with their glyphs (working, blocked, done, error) | utf-8 on bg1 | HH:MM
// on aqua. Branch and folder are the focused pane's.

import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { spaces, agents, panes, terminals, machines, theme, home, exec, readTextFile, appHome } from "herdr";
import { PALETTE, mark, machineColors, selfName, hhmm, untilNextMinute, tildePath } from "./status.js";

const FONT = "JetBrains Mono";
const COUNTED = ["working", "blocked", "done", "error"];

export default class WorkspaceStatus extends View {
  init(_props, cx) {
    // This computer's herd name: self.json from `herd config apply`, else the hostname.
    this.self = null;
    cx.spawn(async (cx) => {
      this.self = await selfName(exec, readTextFile, `${appHome()}/mods/bok1c4-status/self.json`);
      cx.notify();
    });
    // The clock: redraw when the minute turns, not more often.
    const tick = (cx) => { cx.notify(); cx.timer.after(untilNextMinute(), tick); };
    cx.timer.after(untilNextMinute(), tick);
  }

  // The machine block: this computer on yellow, another machine in its color
  // (the same colors the machines sidebar gives it).
  machine(space) {
    const self = this.self ?? "local";
    const there = space?.machine;
    if (!there) return { name: self, bg: PALETTE.yellow };
    const others = [...new Set([...machines().map((m) => m.name), ...spaces().map((s) => s.machine)].filter(Boolean))].sort();
    return { name: there, bg: machineColors([self, ...others])[there] ?? PALETTE.aqua };
  }

  // How many agents are in each status (error from the core's terminals:
  // agents() has no error word).
  counts() {
    const errors = new Set(terminals().filter((k) => k.status === "error").map((k) => k.address));
    const n = { working: 0, blocked: 0, done: 0, error: 0 };
    for (const a of agents()) {
      const s = errors.has(a.address) ? "error" : a.status;
      if (s in n) n[s]++;
    }
    return n;
  }

  render() {
    const t = theme();
    const space = spaces().find((s) => s.active);
    const pane = panes().find((p) => p.focused && p.terminal);
    const branch = pane?.branch ?? space?.branch ?? null;
    const local = !space?.machine;
    const folder = tildePath(pane?.cwd ?? space?.folder ?? "", local ? home() : "");
    const m = this.machine(space);
    const n = this.counts();
    const seg = () => h_flex().h_full().px(8).flex_none().items_center().gap(5);
    return h_flex().size_full().min_w(0).items_center().bg(t.chrome).border_t(1).border_color(PALETTE.bg2)
      .font_family(FONT).text_size(12).text_color(t.muted)
      .child(seg().bg(m.bg).text_color(PALETTE.bg0_h).font_medium().child(m.name.toUpperCase()))
      .when(Boolean(branch), (el) => el.child(seg().bg(PALETTE.bg1).text_color(t.foreground)
        .child(svg("mods/bok1c4-status/git-branch.svg").size(12).text_color(t.muted))
        .child(branch)))
      .child(div().flex_1().min_w(0).px(8).truncate().child(folder))
      .child(seg().gap(10).children(COUNTED.filter((s) => n[s] > 0).map((s) =>
        h_flex().flex_none().items_center().gap(4).child(mark(s, 12)).child(div().text_color(t.foreground).child(String(n[s]))))))
      .child(seg().bg(PALETTE.bg1).child("utf-8"))
      .child(seg().bg(PALETTE.aqua).text_color(PALETTE.bg0_h).font_medium().child(hhmm()));
  }
}
