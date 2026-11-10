// bok1c4 "┤ agents ├": cloned from Herdr's `agents` (0.1.13) and restyled
// tmux-like (Gruvbox, JetBrains Mono, square corners). One flat list of every
// agent, most urgent first (status.js RANK: blocked > error > done > working >
// idle; pinned, then most recently changed, break ties): glyph, name, then a
// muted `machine/space`. A blocked agent gets its report on a muted second
// line. Sub-agents follow their parent with tree lines. Click focuses (a
// sub-agent: peek), right-click pins. agent.next/prev follow this order.

import { View, div } from "gpui-kit";
import { v_flex, h_flex } from "gpui-base";
import { agents, terminals, focused, run, exec, readTextFile, appHome, theme, shared, setShared, setAgentOrder, window, layout } from "herdr";
import { SPINNER, SPIN_MS, PULSE, RANK, statusGlyph, statusColor, statusPulse, selfName } from "./status.js";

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

// A status glyph: spinner for working (native frames), blocked pulses
// (native loop), nothing for an unknown status.
export function mark(status) {
  return div().w(14).flex_none().text_color(statusColor(status))
    .when(status === "working", (el) => el.frames(SPINNER, SPIN_MS))
    .when(statusPulse(status), (el) => el.loop("opacity", PULSE))
    .child(statusGlyph(status, 0));
}

// The agent's report as one line. Core keeps an OSC 7501 record
// ({state, kind?, progress?, msg?}); its msg if any, else what its kind means.
const KIND = { permission: "needs permission", question: "has a question", auth: "needs sign-in" };
export function reportText(r) {
  if (r == null) return "";
  if (typeof r === "string") return r.trim();
  if (typeof r !== "object") return String(r);
  for (const k of ["msg", "message", "text", "summary", "detail"]) {
    if (typeof r[k] === "string" && r[k].trim()) return r[k].trim();
  }
  return KIND[r.kind] ?? "";
}

const oneLine = (s) => s.replace(/\s+/g, " ").trim();

export default class Agents extends View {
  init(_props, cx) {
    this.folded = new Set();
    // Each agent's last state and when it changed (ms), kept across restarts.
    this.changed = JSON.parse(localStorage.getItem("changed") ?? "{}");
    // This computer's name (machines() calls it null): the herd name that
    // `herd config apply` wrote to self.json, else the hostname. Shared as
    // "bok1c4.self" for other mods; never read back from there (it may be old).
    this.self = null;
    cx.spawn(async (cx) => {
      this.self = await selfName(exec, readTextFile, `${appHome()}/mods/bok1c4-agents/self.json`);
      if (shared("bok1c4.self") !== this.self) setShared("bok1c4.self", this.self);
      cx.notify();
    });
  }

  // Stamps agents whose state changed. Done and idle count as one: looking at a
  // finished agent turns done into idle, and looking isn't the agent doing anything.
  track(list, now) {
    let dirty = false;
    for (const a of list) {
      const s = a.status === "done" ? "idle" : a.status;
      if (this.changed[a.address]?.s === s) continue;
      this.changed[a.address] = { s, at: now };
      dirty = true;
    }
    if (!dirty) return;
    // Gone and old: the list alone is empty right after a start.
    const listed = new Set(list.map((a) => a.address));
    for (const [k, c] of Object.entries(this.changed)) if (!listed.has(k) && now - c.at > 30 * 86400000) delete this.changed[k];
    localStorage.setItem("changed", JSON.stringify(this.changed));
  }

  since(a) {
    return this.changed[a.address]?.at ?? 0;
  }

  // Looking at a done agent makes it idle; it keeps done's place until you
  // leave it rather than drop away under you. Any other change moves it at once.
  hold(list) {
    const cur = list.find((a) => a.focused);
    const same = cur && cur.address === this.held?.address;
    if (!same || cur.status !== "idle") this.held = cur ? { address: cur.address, rank: RANK[cur.status] ?? 0 } : null;
  }

  // What to show: core's error beats the app's word (agents() has no error).
  statusOf(a) {
    return this.term.get(a.address)?.status === "error" ? "error" : a.status;
  }

  rank(a) {
    const s = this.statusOf(a);
    const sawDone = a.address === this.held?.address && this.held.rank === RANK.done && s === "idle";
    return sawDone ? RANK.done : RANK[s] ?? 0;
  }

  // A sub-agent without a pane isn't in agents(): its raw word. It's never
  // done: it reports to its parent, and the parent's done is the news.
  kidStatus(k) {
    const s = k.status === "error" ? "error" : this.listed.get(k.address) ?? k.status;
    return s === "done" ? "idle" : s;
  }

  // Live sub-agents of `addr`, depth first, each with its tree prefix.
  tree(all, addr, lead = "") {
    const kids = all.filter((k) => k.parent === addr && k.state === "live");
    return kids.flatMap((k, i) => {
      const last = i === kids.length - 1;
      return [
        { t: k, prefix: `${lead}${last ? "└" : "├"}` },
        ...this.tree(all, k.address, `${lead}${last ? " " : "│"}`),
      ];
    });
  }

  // Where it runs: "machine/space" (an address `vps/t7` names its machine).
  where(address, space) {
    const machine = address.includes("/") ? address.split("/")[0] : this.self ?? "local";
    return space ? `${machine}/${space}` : machine;
  }

  // Its role first (`herd dispatch` runs a template, named after the branch),
  // then its own name, a tab someone named, the program.
  nameOf(address, a) {
    const k = this.term.get(address);
    const tab = a?.tab_name && !/^\d+$/.test(a.tab_name) ? a.tab_name : "";
    return k?.template || k?.name || tab || k?.program?.name || a?.program?.name || address;
  }

  subRow(t, s, shown) {
    const k = s.t;
    const on = k.address === shown;
    return h_flex()
      .id(`sub-${k.address}`)
      .h(22)
      .pl(12)
      .pr(10)
      .flex_none()
      .gap(6)
      .items_center()
      .when(on, (el) => el.bg(t.selected))
      .hover((el) => el.bg(t.hover))
      .on_click(() => run("terminal.peek", { terminal: k.address }))
      .child(div().flex_none().text_color(t.dim).child(s.prefix))
      .child(mark(this.kidStatus(k)))
      .child(div().flex_1().min_w(0).truncate().text_color(on ? t.foreground : t.muted).child(this.nameOf(k.address, null)));
  }

  render() {
    const t = theme();
    const collapsed = narrow();
    let list = agents();
    const all = terminals();
    this.term = new Map(all.map((k) => [k.address, k]));
    this.listed = new Map(list.map((a) => [a.address, a.status]));
    const shown = focused()?.agent;
    const now = Date.now();
    this.track(list, now);
    this.hold(list);
    const urgency = new Map(list.map((a) => [a.address,
      Math.max(this.rank(a), ...this.tree(all, a.address).map((s) => RANK[this.kidStatus(s.t)] ?? 0))]));
    const rankOf = (a) => urgency.get(a.address);
    list = [...list].sort((x, y) => rankOf(y) - rankOf(x) || (y.pinned - x.pinned) || this.since(y) - this.since(x) || y.seq - x.seq);
    setAgentOrder(list.map((a) => a.address));

    const row = (a, i, subs) => {
      const st = this.statusOf(a);
      const on = a.focused || a.address === shown;
      if (collapsed) {
        return h_flex()
          .id(`ag-${a.address}`)
          .h(22)
          .px(6)
          .flex_none()
          .items_center()
          .gap(4)
          .when(on, (el) => el.bg(t.selected))
          .hover((s) => s.bg(t.hover))
          .on_click(() => run("pane.focus", { pane: a.pane }))
          .child(div().flex_1().min_w(0).whitespace_nowrap().text_right().text_color(t.muted).child(String(i + 1)))
          .child(mark(st));
      }
      const k = this.term.get(a.address);
      const report = st === "blocked" ? oneLine(reportText(k?.report)) : "";
      const folded = this.folded.has(a.address);
      const head = h_flex()
        .id(`ag-${a.address}`)
        .h(22)
        .px(10)
        .flex_none()
        .gap(6)
        .items_center()
        .when(on, (el) => el.bg(t.selected))
        .cursor_pointer()
        .hover((s) => s.bg(t.hover))
        .tooltip(`${this.nameOf(a.address, a)} · ${this.where(a.address, a.space_name)} · ${st}${a.pinned ? " · pinned" : ""}`)
        .on_click(() => run("pane.focus", { pane: a.pane }))
        .on_mouse_down("right", (_e, cx) => {
          run("terminal.pin", { terminal: a.address, pinned: !a.pinned });
          cx.notify();
        })
        .child(mark(st))
        .child(div().flex_shrink(0).max_w(120).truncate().text_color(st === "idle" && !on ? t.muted : t.foreground)
          .child(this.nameOf(a.address, a)))
        .when(a.pinned, (el) => el.child(div().flex_none().text_color(t.dim).child("*")))
        .child(div().flex_1().min_w(0).truncate().text_color(t.muted).child(this.where(a.address, a.space_name)))
        .when(subs.length > 0, (el) => el.child(div().id(`fold-${a.address}`).flex_none().px(2).text_color(t.dim)
          .hover((s) => s.text_color(t.foreground))
          .on_click((_e, cx) => {
            cx.stop_propagation();
            folded ? this.folded.delete(a.address) : this.folded.add(a.address);
            cx.notify();
          })
          .child(folded ? `+${subs.length}` : "−")));
      const out = [head];
      if (report) out.push(div().id(`report-${a.address}`).h(20).flex_none().pl(30).pr(10).truncate().text_size(12).text_color(t.muted).child(report));
      if (!folded) out.push(...subs.map((s) => this.subRow(t, s, shown)));
      return out;
    };

    const rows = list.flatMap((a, i) => row(a, i, collapsed ? [] : this.tree(all, a.address)));

    return v_flex()
      .size_full()
      .min_h(0)
      .bg(t.chrome)
      .font_family(FONT)
      .text_size(13)
      .child(h_flex().h(24).flex_none().px(10).items_center().text_color(t.muted)
        .child(collapsed ? div().flex_1().text_center().child("┤├") : div().child("┤ agents ├")))
      .when(list.length === 0 && !collapsed, (el) =>
        el.child(div().px(10).text_size(12).text_color(t.dim).child("no agents reporting yet")),
      )
      .child(v_flex().id("ag-list").flex_1().min_h(0).pb(8).overflow_y_scrollbar().mode("always").children(rows))
      .when(collapsed, (el) =>
        el.child(
          h_flex()
            .h(24)
            .items_center()
            .justify_center()
            .child(
              div()
                .id("collapse")
                .text_color(t.dim)
                .hover((s) => s.text_color(t.foreground))
                .on_click(toggleSidebar)
                .child("»"),
            ),
        ),
      );
  }
}
