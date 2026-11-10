// bok1c4 pane title: cloned from Herdr's `pane` (0.1.13) and restyled
// tmux-like (Gruvbox, JetBrains Mono, square corners). The header strip is
// the pane's top border continued: `┤ <glyph> <program> · <title> ├` with
// its brackets drawn as 1px lines that meet the frame's border, in the
// border's color (yellow, like the title, while the pane has the keyboard).
// The title: an agent's role (`herd dispatch` template) or name, else what
// the program set; a shell shows its folder. Hover: split, zoom, close.
// Props from the app: { pane, terminal }. Click: focus the pane.

import { View, div, svg } from "gpui-kit";
import { h_flex } from "gpui-base";
import { panes, terminals, props, run, theme, home } from "herdr";
import { PALETTE, mark, programLabel, tildePath } from "./status.js";

const FONT = "JetBrains Mono";

// Program titles often start with their own status art ("✳ Fix login").
const clean = (s) => String(s ?? "").replace(/^[^\p{L}\p{N}~/\\.]+/u, "").trim();

export default class Pane extends View {
  init() { this.hovered = false; }

  me() {
    return panes().find((p) => p.pane === props()?.pane);
  }

  // A terminal's error beats its agent word (panes() has no error).
  status(p) {
    const k = p.terminal ? terminals().find((t) => t.address === p.terminal) : null;
    return { status: k?.status === "error" ? "error" : p.status, term: k };
  }

  title(p, term, program) {
    if (p.terminal === null) return "";
    const own = term?.template || term?.name || "";
    if (own) return own;
    if (p.program?.shell) return tildePath(p.cwd, p.program && !String(p.terminal).includes("/") ? home() : "");
    const t = clean(p.title);
    return t && t.toLowerCase() !== program.toLowerCase() ? t : "";
  }

  button(t, id, icon, command, args) {
    return div()
      .id(id)
      .px(3)
      .flex_none()
      .text_color(t.dim)
      .hover((s) => s.bg(PALETTE.bg1).text_color(t.foreground))
      .on_click((_e, cx) => {
        cx.stop_propagation();
        run(command, args);
      })
      .child(svg(`mods/bok1c4-pane/${icon}.svg`).size(12));
  }

  // `┤` (side "left") or `├` (side "right") drawn with 1px lines rather than
  // the font's glyph, so its stem meets the frame's top border exactly: the
  // title then reads as cut into that border. The stub sits at the text's middle.
  bracket(side, color) {
    const stub = div().w(5).h(1).bg(color);
    return h_flex().h_full().flex_none().items_center()
      .when(side === "left", (el) => el.child(stub))
      .child(div().w(1).h_full().bg(color))
      .when(side === "right", (el) => el.child(stub));
  }

  render() {
    const t = theme();
    const p = this.me();
    if (!p) return div();
    const { status, term } = this.status(p);
    const program = p.mod ? p.mod : programLabel(p.program) || "shell";
    const title = this.title(p, term, program);
    const edge = p.focused ? PALETTE.yellow : PALETTE.bg2;
    const ink = p.focused ? PALETTE.yellow : t.muted;
    const pane = p.pane;
    return h_flex()
      .id(`pane-head-${pane}`)
      .size_full()
      .items_center()
      .pl(4)
      .bg(t.background)
      .font_family(FONT)
      .text_size(12)
      .on_hover((hovered, cx) => { this.hovered = hovered; cx.notify(); })
      .on_click(() => run("pane.focus", { pane }))
      .child(this.bracket("left", edge))
      .child(h_flex().flex_shrink(1).min_w(0).px(6).gap(6).items_center().text_color(ink)
        .when(status != null, (el) => el.child(mark(status, 10)))
        .child(div().flex_none().child(program))
        .when(Boolean(title), (el) => el
          .child(div().flex_none().text_color(t.dim).child("·"))
          .child(div().min_w(0).truncate().child(title)))
        .when(p.zoomed, (el) => el.child(div().flex_none().text_color(t.dim).child("[z]"))))
      .child(this.bracket("right", edge))
      .child(div().flex_1())
      .when(this.hovered, (el) => el
        .child(h_flex().flex_none().px(4).gap(2).items_center()
          .child(this.button(t, `ph-r-${pane}`, "split-right", "pane.split", { direction: "right", pane }))
          .child(this.button(t, `ph-d-${pane}`, "split-down", "pane.split", { direction: "down", pane }))
          .child(this.button(t, `ph-z-${pane}`, p.zoomed ? "unzoom" : "zoom", "pane.zoom", { pane }))
          .child(this.button(t, `ph-x-${pane}`, "close", "pane.close", { pane }))));
  }
}
