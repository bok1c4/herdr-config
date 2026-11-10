#!/usr/bin/env bash
# Tests for herd dispatch and fanout (stubs only; nothing real is started).

load_herd() { HERD_LIB_ONLY=1 source "$ROOT/bin/herd"; }

TOP=/home/u/code/prtf
WT=/home/u/code/prtf-wt/fix-x

# $1 = extra override rules (printf format, first match wins), put before the defaults.
# Defaults: repo present at $TOP, worktree absent, branch absent (local and on
# origin), origin/HEAD set, fetch ok, common git dir $TOP/.git.
mk_dispatch() {
  mk_sandbox; load_herd
  export HERD_REPO="$(mktemp -d)/repo"; mkdir -p "$HERD_REPO"
  {
    [ -n "$1" ] && printf "$1"
    printf 'rev-parse --show-toplevel|0|%s\n' "$TOP"
    printf 'worktree list|0|worktree %s\n' "$TOP"
    printf 'rev-parse --git-dir|1|\n'
    printf 'rev-parse --verify --quiet origin/HEAD|0|\n'
    printf 'rev-parse --verify --quiet refs/heads/|1|\n'
    printf 'rev-parse --verify --quiet refs/remotes/|1|\n'
    printf 'rev-parse --git-common-dir|0|%s/.git\n' "$TOP"
  } > "$STUB_DIR/hc.rules"
  cp "$STUB_DIR/hc.rules" "$STUB_DIR/git.rules"
  echo "agent://addr1" > "$STUB_DIR/hc.run.out"
}

test_dispatch_new_branch() {
  mk_dispatch
  out="$(herd_dispatch mac implementer prtf fix-x "Fix the bug")"
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "hc exec --on mac git -C code/prtf rev-parse --show-toplevel" "resolve top"
  assert_contains "$log" "git -C $TOP fetch --quiet" "fetch"
  assert_contains "$log" "worktree add -b fix-x $WT origin/HEAD" "new branch"
  assert_contains "$log" "hc run --bg --on mac --cwd $WT --name fix-x implementer Fix the bug" "run"
  assert_contains "$out" "agent://addr1" "address printed"
  assert_not_contains "$log" "~" "no tilde passed"
  assert_not_contains "$log" "test -e" "no POSIX test"
}

test_dispatch_strips_cr_in_top() {
  mk_dispatch 'rev-parse --show-toplevel|0|C:/Users/u/code/prtf\r\n'
  herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null
  assert_contains "$(cat "$STUB_LOG")" "--cwd C:/Users/u/code/prtf-wt/fix-x --name" "cr stripped"
}

test_dispatch_existing_branch() {
  mk_dispatch 'rev-parse --verify --quiet refs/heads/|0|\n'
  herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "worktree add $WT fix-x" "existing branch"
  assert_not_contains "$log" "worktree add -b" "no -b"
}

test_dispatch_no_origin_head() {
  mk_dispatch 'rev-parse --verify --quiet origin/HEAD|1|\n'
  herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null
  assert_contains "$(cat "$STUB_LOG")" "worktree add -b fix-x $WT HEAD" "falls back to HEAD"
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
  mk_dispatch 'rev-parse --show-toplevel|128|\n'
  rc=0; err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1)" || rc=$?
  assert_eq 4 "$rc" "exit 4"
  assert_contains "$err" "herd: ~/code/prtf not found on mac" "message"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_fetch_failure_continues() {
  mk_dispatch 'fetch|1|\n'
  err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1 >/dev/null)"
  assert_contains "$err" "herd: fetch failed on mac; using local refs" "warning"
  assert_contains "$(cat "$STUB_LOG")" "hc run --bg --on mac" "still ran"
}

test_dispatch_worktree_exists() {
  mk_dispatch "worktree list|0|worktree $WT\n"
  rc=0; err="$(herd_dispatch mac implementer prtf fix-x "Fix" 2>&1)" || rc=$?
  assert_eq 5 "$rc" "exit 5"
  assert_contains "$err" "already exists" "message"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_worktree_exists_windows_paths() {
  mk_dispatch 'rev-parse --show-toplevel|0|C:/u/code/prtf\r\nworktree list|0|worktree C:\\u\\code\\prtf-wt\\fix-x\r\n'
  rc=0; herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null 2>&1 || rc=$?
  assert_eq 5 "$rc" "normalised match"
}

test_dispatch_plain_directory_exists() {
  mk_dispatch 'rev-parse --git-dir|0|\n'
  rc=0; herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null 2>&1 || rc=$?
  assert_eq 5 "$rc" "exit 5"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no run"
}

test_dispatch_run_failure_cleans_up() {
  mk_dispatch 'run --bg|1|\n'
  rc=0; herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null 2>&1 || rc=$?
  assert_eq 1 "$rc" "failure returned"
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "git -C $TOP worktree remove --force $WT" "worktree removed"
  assert_contains "$log" "git -C $TOP branch -D fix-x" "created branch deleted"
}

test_dispatch_run_failure_keeps_existing_branch() {
  mk_dispatch 'run --bg|1|\nrev-parse --verify --quiet refs/heads/|0|\n'
  rc=0; herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null 2>&1 || rc=$?
  assert_eq 1 "$rc" "failure returned"
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "worktree remove --force $WT" "worktree removed"
  assert_not_contains "$log" "branch -D" "pre-existing branch kept"
}

test_dispatch_local() {
  mk_dispatch
  herd_dispatch local reviewer prtf fix-x "Review it" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_not_contains "$log" "--on" "no --on"
  assert_not_contains "$log" "hc exec" "no exec"
  assert_contains "$log" "git -C $HOME/code/prtf rev-parse --show-toplevel" "local resolve"
  assert_contains "$log" "hc run --bg --cwd $WT --name fix-x reviewer Review it" "local run"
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

mk_fanout() { # $1 = extra rules; tasks file in a fake repo
  mk_dispatch "$1"
  TASKS="$(mktemp -d)/tasks.md"
}

test_fanout_round_robin() {
  mk_fanout
  printf '# Plan\n\n- a-one: do one\n- b-two: do two\n- c-three: do three\n' > "$TASKS"
  out="$(herd_fanout "$TASKS" local mac)"
  runs="$(grep '^hc run' "$STUB_LOG")"
  assert_eq "3" "$(printf '%s\n' "$runs" | wc -l | tr -d ' ')" "3 runs"
  assert_eq "hc run --bg --cwd /home/u/code/prtf-wt/a-one --name a-one implementer do one" "$(printf '%s\n' "$runs" | sed -n 1p)" "task1 local"
  assert_contains "$(printf '%s\n' "$runs" | sed -n 2p)" "--on mac --cwd /home/u/code/prtf-wt/b-two --name b-two implementer do two" "task2 mac"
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
  mk_fanout 'exec --on mac|255|\n'
  printf -- '- t-one: first\n- t-two: second\n' > "$TASKS"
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

# Item 5: exit 5 (worktree exists) is not a reason to fail over.
test_fanout_already_dispatched_no_failover() {
  mk_fanout "worktree list|0|worktree /home/u/code/prtf-wt/t-one\n"
  grep -v '^worktree list|0|worktree /home/u/code/prtf-wt/t-one$' "$STUB_DIR/git.rules" > "$STUB_DIR/g" && mv "$STUB_DIR/g" "$STUB_DIR/git.rules"
  printf -- '- t-one: first\n' > "$TASKS"
  rc=0; out="$(herd_fanout "$TASKS" mac local 2>/dev/null)" || rc=$?
  assert_contains "$out" "t-one already dispatched on mac" "reported"
  assert_not_contains "$out" "t-one -> local" "no duplicate on local"
  assert_not_contains "$(cat "$STUB_LOG")" "hc run" "no agent started"
  assert_eq 0 "$rc" "re-run is not a failure"
}

test_fanout_run_failure_no_failover() {
  mk_fanout 'run --bg --on mac|1|\n'
  printf -- '- t-one: first\n' > "$TASKS"
  rc=0; out="$(herd_fanout "$TASKS" mac local 2>/dev/null)" || rc=$?
  assert_contains "$out" "t-one not dispatched" "not dispatched"
  assert_eq "1" "$(grep -c '^hc run' "$STUB_LOG")" "only the mac attempt"
  assert_eq 1 "$rc" "nonzero"
}

test_fanout_repo_missing_fails_over() {
  mk_fanout 'exec --on mac git -C code/prtf rev-parse --show-toplevel|128|\n'
  printf -- '- t-one: first\n' > "$TASKS"
  out="$(herd_fanout "$TASKS" mac local 2>/dev/null)"
  assert_contains "$out" "t-one -> local" "exit 4 fails over"
}

# Item 6: tasks.md inside a worktree still names the main repo.
test_fanout_repo_name_from_worktree() {
  mk_fanout
  { printf 'rev-parse --show-toplevel|0|/home/u/code/prtf-wt/feat\n'; printf 'rev-parse --git-common-dir|0|/home/u/code/prtf/.git\n'; cat "$STUB_DIR/git.rules"; } > "$STUB_DIR/g" && mv "$STUB_DIR/g" "$STUB_DIR/git.rules"
  printf -- '- t-one: first\n' > "$TASKS"
  out="$(herd_fanout "$TASKS" mac)"
  assert_contains "$(cat "$STUB_LOG")" "hc exec --on mac git -C code/prtf rev-parse --show-toplevel" "repo is prtf"
  assert_not_contains "$(cat "$STUB_LOG")" "code/feat" "not the worktree dir"
}

test_repo_name_real_worktree() {
  local d real_path; d="$(mktemp -d)"
  real_path="$(printf '%s' "$PATH" | tr ':' '\n' | grep -vxF "$ROOT/tests/stubs" | paste -sd: -)"
  (
    export PATH="$real_path"; load_herd
    git init -q "$d/myrepo" && mkdir -p "$d/myrepo/sub"
    git -C "$d/myrepo" -c user.name=t -c user.email=t@x.test commit -q --allow-empty -m init
    git -C "$d/myrepo" worktree add -q -b feat "$d/myrepo-wt/feat"
    mkdir -p "$d/myrepo-wt/feat/docs"
    assert_eq myrepo "$(herd__repo_name "$d/myrepo")" "main checkout"
    assert_eq myrepo "$(herd__repo_name "$d/myrepo/sub")" "subdir"
    assert_eq myrepo "$(herd__repo_name "$d/myrepo-wt/feat")" "worktree"
    assert_eq myrepo "$(herd__repo_name "$d/myrepo-wt/feat/docs")" "worktree subdir"
    herd__repo_name "$d" >/dev/null 2>&1 && { echo "outside a repo must fail"; exit 1; }
    exit 0
  )
}

# Item 7: a branch that only exists on origin is checked out from it.
test_dispatch_remote_only_branch_tracks_origin() {
  mk_dispatch 'rev-parse --verify --quiet refs/remotes/origin/fix-x|0|\n'
  herd_dispatch mac implementer prtf fix-x "Fix" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_contains "$log" "worktree add --track -b fix-x $WT origin/fix-x" "tracks origin/fix-x"
  assert_not_contains "$log" "$WT origin/HEAD" "not re-created from origin/HEAD"
}

# Item 8: this machine's own name means local.
test_dispatch_self_name_is_local() {
  mk_dispatch
  export HERD_NAME=desk-win
  herd_dispatch desk-win reviewer prtf fix-x "Review it" >/dev/null
  log="$(cat "$STUB_LOG")"
  assert_not_contains "$log" "--on" "no --on"
  assert_not_contains "$log" "hc exec" "no exec"
  assert_contains "$log" "hc run --bg --cwd $WT --name fix-x reviewer Review it" "local run"
}

test_fanout_self_name_is_local() {
  mk_fanout
  export HERD_NAME=desk-win
  printf -- '- a-one: do one\n- b-two: do two\n' > "$TASKS"
  out="$(herd_fanout "$TASKS" desk-win mac)"
  assert_contains "$out" "a-one -> local" "self mapped to local"
  assert_contains "$out" "b-two -> mac" "mac"
  assert_not_contains "$(cat "$STUB_LOG")" "--on desk-win" "never --on self"
}

test_fanout_default_machines_skip_self() {
  mk_fanout
  export HERD_NAME=desk-win
  printf -- '- t-one: first\n- t-two: second\n- t-three: third\n' > "$TASKS"
  echo '[{"name":"desk-win"},{"name":"mac"}]' > "$STUB_DIR/hc.machine-ls.out"
  out="$(herd_fanout "$TASKS")"
  assert_contains "$out" "t-one -> local" "local"
  assert_contains "$out" "t-two -> mac" "mac"
  assert_contains "$out" "t-three -> local" "self listed by hc is not a second local slot"
}
