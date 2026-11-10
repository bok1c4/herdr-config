// bok1c4 status icons and machine colors: one source of truth for every
// bok1c4-* mod. Edit app/mods/_shared/status.js only; `herd config apply`
// copies it into each app/mods/bok1c4-*/status.js before installing.
// Data and small functions, plus mark(): the one status glyph element every
// mod draws, animated with gpui-kit's native `.frames(SPINNER, SPIN_MS)` and
// `.loop("opacity", PULSE)` (never timers).

import { div } from "gpui-kit";

// Gruvbox dark (docs spec "### 3. Look").
export const PALETTE = {
  bg0_h: "#1d2021", bg0: "#282828", bg1: "#3c3836", bg2: "#504945", bg3: "#665c54",
  fg1: "#ebdbb2", fg4: "#a89984", gray: "#928374",
  yellow: "#fabd2f", aqua: "#8ec07c", green: "#b8bb26", orange: "#fe8019",
  red: "#fb4934", blue: "#83a598", purple: "#d3869b",
};

export const SPINNER = ["⠋", "⠙", "⠹", "⠸", "⠼", "⠴", "⠦", "⠧", "⠇", "⠏"];
export const SPIN_MS = 90;
// Blocked: opacity swings 1 -> 0.25 -> 1.
export const PULSE = { from: 0.25, to: 1, period: 1100 };

// Most urgent first: a space, tab or list shows its highest-ranked status.
export const RANK = { blocked: 5, error: 4, done: 3, working: 2, idle: 1 };

const GLYPH = { blocked: "▲", error: "✗", done: "✓", idle: "○" };
const COLOR = {
  working: PALETTE.aqua, blocked: PALETTE.red, error: PALETTE.red,
  done: PALETTE.green, idle: PALETTE.gray,
};

// The glyph for a status; `frame` picks the spinner frame for working.
// Unknown or null: "" (draw nothing).
export function statusGlyph(status, frame = 0) {
  if (status === "working") {
    const n = SPINNER.length;
    return SPINNER[(((Math.floor(frame) || 0) % n) + n) % n];
  }
  return GLYPH[status] ?? "";
}

// Palette hex for a status; unknown or null: gray.
export function statusColor(status) {
  return COLOR[status] ?? PALETTE.gray;
}

// Blocked pulses; nothing else does.
export function statusPulse(status) {
  return status === "blocked";
}

export function rankOf(status) {
  return RANK[status] ?? 0;
}

// The most urgent of several statuses (null when none is known).
export function topStatus(list) {
  let top = null;
  for (const s of list) if (rankOf(s) > rankOf(top)) top = s;
  return top;
}

// Machines: fixed colors for the known ones, aqua then blue alternating for
// the rest (in the order given). OS by name; a mod can't read machines.txt.
export const MACHINE_COLORS = { "desk-win": PALETTE.yellow, "desk-linux": PALETTE.orange, "mac": PALETTE.purple };
const OTHER = [PALETTE.aqua, PALETTE.blue];
const MACHINE_OS = { "desk-win": "windows", "desk-linux": "linux", "mac": "apple" };

// names: every machine shown, in display order -> { name: hex }.
export function machineColors(names) {
  const out = {};
  let i = 0;
  for (const n of names) {
    if (n in out) continue;
    out[n] = MACHINE_COLORS[n] ?? OTHER[i++ % OTHER.length];
  }
  return out;
}

// "windows" | "linux" | "apple" | "server": the icon for a remote machine
// (os-<it>.svg), by its name. This computer: platformOs(window().platform).
export function machineOs(name) {
  return MACHINE_OS[name] ?? "server";
}

// window().platform ("windows" | "macos" | "linux") -> the icon name.
export function platformOs(platform) {
  return { windows: "windows", macos: "apple", linux: "linux" }[platform] ?? "server";
}

// This computer's name (machines() and spaces() say null for it): the herd
// name `herd config apply` wrote to `file` (a mod's self.json,
// {"name":"desk-win"}), else the short lowercase hostname, else "local".
// Pass herdr's `exec` and `readTextFile`.
export async function selfName(exec, readTextFile, file) {
  if (readTextFile && file) {
    try {
      const text = await readTextFile(file);
      const name = text ? String(JSON.parse(text).name ?? "").trim() : "";
      if (name) return name;
    } catch {}
  }
  try {
    const r = await exec("hostname", []);
    const h = r.code === 0 ? r.stdout.trim().split(".")[0].toLowerCase() : "";
    return h || "local";
  } catch {
    return "local";
  }
}

// A status glyph element: spinner for working (native frames), blocked
// pulses (native loop), nothing drawn for an unknown status. `w`: its width.
export function mark(status, w = 14) {
  return div().w(w).flex_none().text_color(statusColor(status))
    .when(status === "working", (el) => el.frames(SPINNER, SPIN_MS))
    .when(statusPulse(status), (el) => el.loop("opacity", PULSE))
    .child(statusGlyph(status, 0));
}

// Each tab's (key "tab") or space's (key "space") most urgent agent status,
// as a Map id -> status. Herdr reports a terminal the core calls `error` as
// `blocked` (in agents(), a tab's and a space's status), so the error comes
// from the core's terminals(): an erroring agent shows ✗, not ▲.
// `list`: agents(); `terms`: terminals().
export function statusBy(list, terms, key) {
  const errors = new Set((terms ?? []).filter((k) => k.status === "error").map((k) => k.address));
  const out = new Map();
  for (const a of list ?? []) {
    const s = errors.has(a.address) ? "error" : a.status;
    out.set(a[key], topStatus([out.get(a[key]) ?? null, s]));
  }
  return out;
}

// "14:32" (local time).
export function hhmm(date = new Date()) {
  return `${String(date.getHours()).padStart(2, "0")}:${String(date.getMinutes()).padStart(2, "0")}`;
}

// ms until the next minute starts (a clock redraws then, not every second).
export function untilNextMinute(now = Date.now()) {
  return 60000 - (now % 60000) + 50;
}

// A program's short tmux-like name: "claude", "nvim", a shell's own name
// ("powershell", "bash"). `p`: a Program from panes()/agents().
export function programLabel(p) {
  if (!p) return "";
  const key = String(p.key ?? "");
  if (p.shell || !key || key === "program" || key === "agent") return String(p.name || key).toLowerCase();
  return key;
}

// A folder for people: home as "~", forward slashes.
export function tildePath(cwd, home) {
  if (!cwd) return "";
  const c = String(cwd).replace(/\\/g, "/"), h = String(home ?? "").replace(/\\/g, "/").replace(/\/+$/, "");
  if (h && c.toLowerCase() === h.toLowerCase()) return "~";
  if (h && c.toLowerCase().startsWith(h.toLowerCase() + "/")) return "~" + c.slice(h.length);
  return c;
}
