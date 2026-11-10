#!/usr/bin/env bash
# Repo hygiene tests.

test_no_crlf_in_scripts() {
  local out
  out=$(cd "$ROOT" && git ls-files --eol -- '*.sh' 'bin/herd' 'tests/stubs/*')
  assert_not_contains "$out" "w/crlf" "scripts must have LF working-tree endings"
}

test_stub_logs_calls() {
  mk_sandbox
  hc machine ls >/dev/null
  assert_contains "$(cat "$STUB_LOG")" "hc machine ls" "stub logs its call"
}
