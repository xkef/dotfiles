#!/usr/bin/env bats
# How agents vm runs Claude Code through agentvm and feeds the picker.

load helper

libexec=$REPO/modules/agents/.local/libexec/agents

# A stub agentvm, where the agentvm module installs it, records its
# arguments one per line.
setup() {
  tmp=$(scratch)
  export HOME="$tmp/home" ARGV_LOG="$tmp/argv.log" XDG_STATE_HOME="$tmp/state"
  mkdir -p "$HOME/.local/libexec/agentvm"
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"$ARGV_LOG"\n' >"$HOME/.local/libexec/agentvm/agentvm"
  chmod +x "$HOME/.local/libexec/agentvm/agentvm"
  entry="$XDG_STATE_HOME/agents/wezterm-7"
}

vm() {
  "$libexec/vm-agent" "$@"
}

# Passes the guest's record to vm-status from WezTerm pane 7.
status() {
  env -u TMUX_PANE WEZTERM_PANE=7 "$libexec/vm-status" "$@"
}

@test "without a command, and with help, it prints the help and starts nothing" {
  for args in "" help -h --help; do
    # shellcheck disable=SC2086 # An empty $args passes no argument.
    run -0 vm $args
    [[ $output == *"Usage: agents vm"* ]] || fail "agents vm $args printed no help"
    [ ! -e "$ARGV_LOG" ] || fail "agents vm $args started agentvm"
  done
}

@test "claude runs with its credentials, transcripts per repository, and the picker's status command" {
  vm claude --resume
  assert_eq "$(cat "$ARGV_LOG")" "$(printf '%s\n' --extends agentvm-claude \
    --env CLAUDE_CODE_OAUTH_TOKEN=nono-proxy --env DISABLE_AUTOUPDATER=1 \
    --persist .claude/projects --on-status "$libexec/vm-status" run -- claude --resume)"
}

@test "--github stacks the GitHub routes and a placeholder for gh" {
  vm shell --github
  assert_grep '^github$' "$ARGV_LOG"
  assert_grep '^GH_TOKEN=nono-proxy$' "$ARGV_LOG"
  assert_grep '^shell$' "$ARGV_LOG"
}

@test "--publish serves a port" {
  vm shell --publish 3000
  assert_grep '^--publish$' "$ARGV_LOG"
  assert_grep '^3000$' "$ARGV_LOG"
}

@test "build, stop, and ls pass through" {
  vm build --fresh
  assert_eq "$(cat "$ARGV_LOG")" "$(printf 'build\n--fresh')"
  vm stop
  assert_eq "$(tail -n 1 "$ARGV_LOG")" stop
  vm ls
  assert_eq "$(cat "$ARGV_LOG")" ls
}

@test "an unknown command fails" {
  run ! vm bogus
}

@test "vm-status writes the pane's picker entry and task from the guest's record" {
  status wezterm-0 "$(printf 'claude\tbusy\tBash\t1\t/work')"
  assert_eq "$(cut -f1-3 "$entry")" "$(printf 'claude\tbusy\tBash')"
  status wezterm-0.task "fix the tests"
  assert_eq "$(cat "$entry.task")" "fix the tests"
}

@test "vm-status clears the entry for an unknown state" {
  status wezterm-0 "$(printf 'claude\tbusy\tBash\t1\t/work')"
  status wezterm-0 "$(printf 'claude\tpwned\tBash\t1\t/work')"
  [ ! -e "$entry" ]
}

@test "vm-status clears the entry when the VM stops" {
  status wezterm-0 "$(printf 'claude\tidle\t-\t1\t/work')"
  status
  [ ! -e "$entry" ]
}
