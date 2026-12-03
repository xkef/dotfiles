#!/usr/bin/env bats
# The Claude Code status hook names the tmux window at session start.

load helper

hook=$REPO/modules/agents/.claude/hooks/claude-agent-status

# jj runs in this scratch directory, so it sits outside the checkout.
setup() {
  tmp=$BATS_TEST_TMPDIR
  use_test_jj
  jj git init --quiet "$tmp/repo"
  jj -R "$tmp/repo" workspace add --quiet --name feat "$tmp/feat"
  mkdir -p "$tmp/plain" "$tmp/home/.local/libexec/agents"
  state=$tmp/home/.local/libexec/agents/agent-state
  ln -s "$REPO/modules/agents/.local/libexec/agents/agent-state" "$state"
  export HOME=$tmp/home XDG_STATE_HOME=$tmp/state WEZTERM_PANE=7
  unset TMUX_PANE
}

# Feeds a SessionStart event with source $1 and cwd $2 to the hook.
start() {
  jq -n --arg source "$1" --arg cwd "$2" \
    '{hook_event_name: "SessionStart", source: $source, cwd: $cwd}' | "$hook"
}

name() {
  "$state" list | awk -F '\t' '$1 == "wezterm-7" { print $8 }'
}

@test "the default workspace names the window after the repository" {
  start startup "$tmp/repo"
  assert_eq "$(name)" repo
}

@test "a secondary workspace names the window after itself" {
  start startup "$tmp/feat"
  assert_eq "$(name)" feat
}

@test "a folder outside jj names the window after the folder" {
  start startup "$tmp/plain"
  assert_eq "$(name)" plain
}

@test "compaction keeps the name the agent chose" {
  # Compaction continues the session.
  "$state" name topic
  start compact "$tmp/repo"
  assert_eq "$(name)" topic
}
