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
