#!/usr/bin/env bash
# Tests for herd dispatch and fanout (stubs only; nothing real is started).

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

# Default: reachable, repo present, worktree absent, branch absent.
mk_dispatch() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo"; mkdir -p "$HERD_REPO"
  printf 'test -e|1|\nrev-parse --verify|1|\n' > "$STUB_DIR/hc.rules"
  echo "agent://addr1" > "$STUB_DIR/hc.run.out"
}

test_dispatch_new_branch() {
  mk_dispatch
  out="$(herd_dispatch mac implementer prtf fix-x "Fix the bug")"
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "fetch --quiet" "fetch"
  assert_contains "$log" "worktree add -b fix-x ~/code/prtf-wt/fix-x origin/HEAD" "new branch"
  assert_contains "$log" "hc run --bg --on mac --cwd ~/code/prtf-wt/fix-x --name fix-x implementer Fix the bug" "run"
  assert_contains "$out" "agent://addr1" "address printed"
}

test_dispatch_existing_branch() {
  mk_dispatch
  printf 'test -e|1|\n' > "$STUB_DIR/hc.rules"   # worktree absent, branch check succeeds
  herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "worktree add ~/code/prtf-wt/fix-x fix-x" "existing branch"
  assert_not_contains "$log" "worktree add -b" "no -b"
}

test_dispatch_offline() {
  mk_dispatch
  echo 255 > "$STUB_DIR/hc.exec.rc"
  rc=0; err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1)" || rc=$?
  assert_eq 3 "$rc" "exit 3"
  assert_contains "$err" "herd: mac is offline" "message"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_repo_missing() {
  mk_dispatch
  printf 'fetch|128|\n' > "$STUB_DIR/hc.rules"
  rc=0; err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1)" || rc=$?
  assert_eq 4 "$rc" "exit 4"
  assert_contains "$err" "herd: ~/code/prtf not found on mac" "message"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_worktree_exists() {
  mk_dispatch
  printf 'test -e|0|\n' > "$STUB_DIR/hc.rules"
  rc=0; err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1)" || rc=$?
  assert_eq 5 "$rc" "exit 5"
  assert_contains "$err" "already exists" "message"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_local() {
  mk_dispatch
  herd_dispatch local reviewer prtf fix-x "Review it" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_not_contains "$log" "--on" "no --on"
  assert_not_contains "$log" "hc exec" "no exec"
  assert_contains "$log" "hc run --bg --cwd $HOME/code/prtf-wt/fix-x --name fix-x reviewer Review it" "local run"
}

test_dispatch_bad_input() {
  mk_dispatch
  local a
  for a in "mac wizard prtf fix-x task" "mac tester prtf Bad_Branch task" "mac tester prtf fix-x " "mac tester prtf -x task" "mac tester '' fix-x task"; do
    rc=0; eval "herd_dispatch $a" >/dev/null 2>&1 || rc=$?
    assert_eq 2 "$rc" "usage error for: $a"
  done
  assert_eq "" "$(cat "$STUB_LOG")" "nothing run"
}

mk_fanout() { # tasks file in a fake repo
  mk_dispatch
  TASKS="$(mktemp -d)/tasks.md"
  echo "/some/where/prtf" > "$STUB_DIR/git.out"
}

test_fanout_round_robin() {
  mk_fanout
  printf '# Plan\n\n- a-one: do one\n- b-two: do two\n- c-three: do three\n' > "$TASKS"
  out="$(herd_fanout "$TASKS" local mac)"
  runs="$(grep '^hc run' "$STUB_LOG")"
  assert_eq "3" "$(printf '%s\n' "$runs" | wc -l | tr -d ' ')" "3 runs"
  assert_eq "hc run --bg --cwd $HOME/code/prtf-wt/a-one --name a-one implementer do one" "$(printf '%s\n' "$runs" | sed -n 1p)" "task1 local"
  assert_contains "$(printf '%s\n' "$runs" | sed -n 2p)" "--on mac --cwd ~/code/prtf-wt/b-two --name b-two implementer do two" "task2 mac"
  assert_contains "$(printf '%s\n' "$runs" | sed -n 3p)" "--name c-three" "task3"
  assert_not_contains "$(printf '%s\n' "$runs" | sed -n 3p)" "--on" "task3 local"
  assert_contains "$out" "a-one -> local" "summary1"
  assert_contains "$out" "b-two -> mac" "summary2"
  assert_contains "$out" "c-three -> local" "summary3"
}

test_fanout_skips_bad_lines() {
  mk_fanout
  printf '# H\nprose\n\n- ok-1: fine\n- Bad_Name: nope\n- nocolon\n- ok-2: also\n' > "$TASKS"
  err="$(herd_fanout "$TASKS" local 2>&1 >"$STUB_DIR/o")"; out="$(cat "$STUB_DIR/o")"
  assert_contains "$err" "Bad_Name" "warn 1"
  assert_contains "$err" "nocolon" "warn 2"
  assert_not_contains "$err" "prose" "prose ignored silently"
  assert_eq "2" "$(grep -c '^hc run' "$STUB_LOG")" "two runs"
  assert_contains "$out" "ok-2 -> local" "summary"
}

test_fanout_failover() {
  mk_fanout
  printf -- '- t-one: first\n- t-two: second\n' > "$TASKS"
  printf 'exec --on mac|255|\ntest -e|1|\nrev-parse --verify|1|\n' > "$STUB_DIR/hc.rules"
  out="$(herd_fanout "$TASKS" mac local 2>/dev/null)"
  assert_contains "$out" "t-one -> local" "t-one failed over"
  assert_contains "$out" "t-two -> local" "t-two"
  assert_not_contains "$(grep '^hc run' "$STUB_LOG")" "--on mac" "never ran on mac"
}

test_fanout_all_offline() {
  mk_fanout
  printf -- '- t-one: first\n' > "$TASKS"
  echo 255 > "$STUB_DIR/hc.exec.rc"
  rc=0; out="$(herd_fanout "$TASKS" mac mac2 2>/dev/null)" || rc=$?
  assert_contains "$out" "t-one not dispatched" "not dispatched"
  assert_eq 1 "$rc" "nonzero"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_fanout_default_machines() {
  mk_fanout
  printf -- '- t-one: first\n- t-two: second\n' > "$TASKS"
  echo '[{"name":"mac"}]' > "$STUB_DIR/hc.machine-ls.out"
  out="$(herd_fanout "$TASKS")"
  assert_contains "$out" "t-one -> local" "local first"
  assert_contains "$out" "t-two -> mac" "then mac"
}
