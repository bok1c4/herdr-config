#!/usr/bin/env bash
# Test helpers. Sourced by tests/run.sh.

assert_eq() { # expected actual msg
  [ "$1" = "$2" ] || { echo "assert_eq failed: $3"; echo "  expected: $1"; echo "  actual:   $2"; return 1; }
}
assert_contains() { # haystack needle msg
  case "$1" in *"$2"*) return 0;; esac
  echo "assert_contains failed: $3"; echo "  needle:   $2"; echo "  haystack: $1"; return 1
}
assert_not_contains() { # haystack needle msg
  case "$1" in *"$2"*) echo "assert_not_contains failed: $3"; echo "  unexpected: $2"; echo "  haystack:   $1"; return 1;; esac
  return 0
}
assert_file() { # path
  [ -f "$1" ] || { echo "assert_file failed: missing $1"; return 1; }
}

# Fresh sandbox: HOME with a space in the path, stubs first on PATH.
mk_sandbox() {
  local base
  base="$(mktemp -d)"
  export HOME="$base/home dir"
  mkdir -p "$HOME/AppData/Roaming" "$base/stubstate"
  export APPDATA="$HOME/AppData/Roaming"
  export STUB_DIR="$base/stubstate"
  export STUB_LOG="$STUB_DIR/calls.log"
  : > "$STUB_LOG"
  export PATH="$ROOT/tests/stubs:$PATH"
}

# Cheap JSON sanity check (no jq/python): $1 = file path or JSON text.
# Catches empty input, non-object root, unbalanced {}/[] outside strings,
# `,,`, and a comma directly before } or ]. On Windows with powershell.exe
# also parses with ConvertFrom-Json.
assert_json_sane() { # file-or-string msg
  local text msg="$2" r
  if [ -f "$1" ]; then text="$(cat "$1")"; else text="$1"; fi
  r="$(printf '%s\n' "$text" | tr -d '\r' | awk '
    { all = all $0 "\n" }
    END {
      n = length(all); out = ""; ins = 0
      for (i = 1; i <= n; i++) {
        c = substr(all, i, 1)
        if (ins) { if (c == "\\") i++; else if (c == "\"") { ins = 0; out = out "S" } continue }
        if (c == "\"") { ins = 1; continue }
        if (c ~ /[ \t\n]/) continue
        out = out c
      }
      if (ins) { print "unterminated string"; exit }
      if (out == "") { print "empty"; exit }
      if (substr(out, 1, 1) != "{" || substr(out, length(out), 1) != "}") { print "root is not an object"; exit }
      if (out ~ /,,/) { print "double comma"; exit }
      if (out ~ /,[}\]]/) { print "trailing comma"; exit }
      if (out ~ /\{,|\[,/) { print "leading comma"; exit }
      st = ""
      for (i = 1; i <= length(out); i++) {
        c = substr(out, i, 1)
        if (c == "{" || c == "[") st = st c
        else if (c == "}" || c == "]") {
          t = substr(st, length(st), 1)
          if ((c == "}" && t != "{") || (c == "]" && t != "[")) { print "unbalanced"; exit }
          st = substr(st, 1, length(st) - 1)
        }
      }
      if (st != "") print "unbalanced"
    }')"
  if [ -n "$r" ]; then echo "assert_json_sane failed: $msg ($r)"; return 1; fi
  if command -v powershell.exe >/dev/null 2>&1; then
    local f; f="$(mktemp)"; printf '%s\n' "$text" > "$f"
    if ! powershell.exe -NoProfile -NonInteractive -Command \
      "try { Get-Content -Raw -LiteralPath '$(cygpath -w "$f" 2>/dev/null || echo "$f")' | ConvertFrom-Json | Out-Null } catch { exit 1 }" >/dev/null 2>&1; then
      rm -f "$f"; echo "assert_json_sane failed: $msg (ConvertFrom-Json rejected it)"; return 1
    fi
    rm -f "$f"
  fi
  return 0
}

# Flattens a JSON file (no jq/python) to one "path<TAB>value" line per scalar:
# `.children[1].content.mod	bok1c4-status`. Strings are printed unquoted
# (escapes kept as written); arrays count from 0.
json_flat() { # file
  tr -d '\r' < "$1" | awk '
    { s = s $0 "\n" }
    function path(   p, l) {
      p = ""
      for (l = 1; l <= d; l++) p = p (type[l] == "o" ? "." key[l] : "[" idx[l] "]")
      return p
    }
    END {
      n = length(s); d = 0; i = 1
      while (i <= n) {
        c = substr(s, i, 1)
        if (c == "{" || c == "[") {
          d++; type[d] = (c == "{") ? "o" : "a"; idx[d] = 0; key[d] = ""; wantkey[d] = (c == "{"); i++; continue
        }
        if (c == "}" || c == "]") { d--; i++; continue }
        if (c == ",") { if (type[d] == "a") idx[d]++; else wantkey[d] = 1; i++; continue }
        if (c == ":") { wantkey[d] = 0; i++; continue }
        if (c ~ /[ \t\n]/) { i++; continue }
        if (c == "\"") {
          j = i + 1; v = ""
          while (j <= n) {
            ch = substr(s, j, 1)
            if (ch == "\\") { v = v ch substr(s, j + 1, 1); j += 2; continue }
            if (ch == "\"") break
            v = v ch; j++
          }
          i = j + 1
          if (type[d] == "o" && wantkey[d]) key[d] = v; else print path() "\t" v
          continue
        }
        j = i; v = ""
        while (j <= n) { ch = substr(s, j, 1); if (ch ~ /[,}\] \t\n]/) break; v = v ch; j++ }
        i = j; print path() "\t" v
      }
    }'
}

# The value at an exact json_flat path ("" when absent).
json_get() { # file path
  json_flat "$1" | awk -F'\t' -v p="$2" '$1 == p { print $2; exit }'
}
