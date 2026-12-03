#!/usr/bin/env bats
# The agent-state transitions, list format, and cleanup.

load helper

state=modules/agents/.local/libexec/agents/agent-state

# The tests pick the pane themselves, and tmux takes precedence.
setup() {
  tmp=$(scratch)
  export XDG_STATE_HOME="$tmp" WEZTERM_PANE=7
  unset TMUX_PANE
}

# Prints one field of the pane's list line: 1 pane, 2 agent, 3 state,
# 4 tool, 5 epoch, 6 cwd, 7 task, 8 name.
field() {
  "$state" list | awk -F '\t' -v pane="wezterm-$1" -v n="$2" '$1 == pane { print $n }'
}

@test "outside a multiplexer the write commands do nothing" {
  env -u WEZTERM_PANE "$state" set claude busy
  assert_eq "$("$state" list)" ""
}

@test "set records the state, tool, and cwd, and shows an empty task and name as -" {
  "$state" set claude busy Bash /work/repo
  assert_eq "$(field 7 3)" busy
  assert_eq "$(field 7 4)" Bash
  assert_eq "$(field 7 6)" /work/repo
  assert_eq "$(field 7 7)" -
  assert_eq "$(field 7 8)" -
}

@test "a later state replaces the record, and an empty tool reads as -" {
  "$state" set claude busy Bash /work/repo
  "$state" set claude waiting
  assert_eq "$(field 7 3)" waiting
  assert_eq "$(field 7 4)" -
}

@test "a tab or newline in a value can't split the record" {
  "$state" set claude idle $'a\tb' $'/x\ny'
  assert_eq "$(field 7 4)" "a b"
  assert_eq "$(field 7 6)" "/x y"
}

@test "the task survives state writes and is cut to 60 characters" {
  "$state" task "$(printf 'x%.0s' {1..80})"
  "$state" set claude busy
  assert_eq "$(field 7 7)" "$(printf 'x%.0s' {1..60})"
}

@test "an unknown or dropped state is refused" {
  run ! "$state" set claude sleeping
  run ! "$state" set claude running
}

@test "in tmux the key names the host and the tmux pane, even inside WezTerm" {
  TMUX_PANE=%3 HOSTNAME=box.local "$state" set pi busy
  assert_eq "$("$state" list | awk -F '\t' '$1 == "tmux-box-3" { print $3 }')" busy
}

@test "list <mux> keeps that multiplexer's entries on this host, keyed by its pane id" {
  "$state" set claude busy
  TMUX_PANE=%3 HOSTNAME=box.local "$state" set pi busy
  TMUX_PANE=%4 HOSTNAME=vm.local "$state" set pi busy
  assert_eq "$(HOSTNAME=box.local "$state" list tmux | cut -f1)" %3
  assert_eq "$("$state" list wezterm | cut -f1)" 7
}

@test "name-of prints a window's first named pane, cut to 12, or the window name" {
  TMUX_PANE=%3 HOSTNAME=box.local "$state" set pi busy
  TMUX_PANE=%3 HOSTNAME=box.local "$state" name "event-stream-long"
  assert_eq "$(HOSTNAME=box.local "$state" name-of nono %5 %3)" event-stream
  assert_eq "$(HOSTNAME=box.local "$state" name-of nono %5)" nono
  assert_eq "$(HOSTNAME=vm.local "$state" name-of nono %3)" nono
}

@test "clear removes the record, the task, and the name" {
  "$state" set claude busy
  "$state" task "fix it"
  "$state" name deip
  assert_eq "$(field 7 8)" deip
  "$state" clear
  assert_eq "$("$state" list)" ""
  assert_eq "$(ls "$tmp/agents")" ""
}
