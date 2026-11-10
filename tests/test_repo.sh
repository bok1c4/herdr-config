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

test_runner_fails_on_nonfinal_assert() {
  local tmp out rc=0
  tmp="$(mktemp -d)"
  cat > "$tmp/test_bad.sh" <<'INNER'
test_bad() { assert_eq a b "first fails"; assert_eq a a "last passes"; }
INNER
  out=$(bash "$ROOT/tests/run.sh" "$tmp/test_bad.sh" 2>&1) || rc=$?
  assert_contains "$out" "FAIL test_bad" "failing non-final assert must FAIL the test"
  [ "$rc" -ne 0 ] || { echo "runner exited 0 despite failing test"; return 1; }
}
