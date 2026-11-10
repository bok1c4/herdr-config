#!/usr/bin/env bash
# Tests for role templates and skills.

ROLES="planner implementer reviewer tester"

test_templates_frontmatter() {
  local r f
  for r in $ROLES; do
    f="$ROOT/core/templates/$r.md"
    assert_file "$f"
    assert_eq "---" "$(head -n1 "$f" | tr -d '\r')" "$r starts with ---"
    assert_contains "$(cat "$f")" "name: $r" "$r name"
    assert_contains "$(cat "$f")" "description: " "$r description"
    assert_contains "$(cat "$f")" "command: claude --dangerously-skip-permissions" "$r command"
  done
}

test_templates_rules() {
  local r t
  for r in $ROLES; do
    t="$(cat "$ROOT/core/templates/$r.md")"
    assert_contains "$t" "hc send" "$r reports with hc send"
    assert_contains "$t" "only" "$r scope rule"
  done
  for r in implementer tester reviewer; do
    t="$(cat "$ROOT/core/templates/$r.md")"
    assert_contains "$t" "no sub-agents" "$r no sub-agents"
  done
  assert_contains "$(cat "$ROOT/core/templates/planner.md")" '- <branch>: <task>' "planner tasks.md format"
}

test_reviewer_read_only() {
  local t; t="$(cat "$ROOT/core/templates/reviewer.md")"
  assert_contains "$t" "Do not edit files or commit" "reviewer read-only"
}

test_skills_have_frontmatter() {
  local s f
  for s in herd herdr-core herdr-app; do
    f="$ROOT/skills/$s/SKILL.md"
    assert_file "$f"
    assert_eq "---" "$(head -n1 "$f" | tr -d '\r')" "$s starts with ---"
    assert_contains "$(cat "$f")" "name: $s" "$s name"
    assert_contains "$(cat "$f")" "description: " "$s description"
  done
}

test_apply_installs_templates_and_skills() {
  mk_sandbox
  HERD_LIB_ONLY=1 source "$ROOT/bin/herd"
  export HERD_REPO="$ROOT" HERD_CORE_HOME="$HOME/core home"
  herd_config_apply --headless
  assert_file "$HERD_CORE_HOME/templates/tester.md"
  assert_file "$HERD_CORE_HOME/config.toml"
  assert_file "$HOME/.claude/skills/herd/SKILL.md"
  assert_file "$HOME/.claude/skills/herdr-core/SKILL.md"
  assert_file "$HOME/.claude/skills/herdr-app/SKILL.md"
}
