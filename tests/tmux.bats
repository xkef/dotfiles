#!/usr/bin/env bats
# The scripts that the tmux config runs.

load helper

setup() {
  tmp=$(scratch)
  export PATH="$tmp/bin:$PATH"
}

@test "mux-sysstat recovers from an empty state file" {
  # The agent sandbox denies ps.
  stub ps 'echo 1.0'
  export XDG_RUNTIME_DIR="$tmp"
  : >"$tmp/mux-sysstat-smooth"
  run -0 modules/core/.local/bin/mux-sysstat
  assert_grep 'normal'
  [ -s "$tmp/mux-sysstat-smooth" ]
}

@test "tmux-links opens every picked link" {
  # nvim reads a stdin that is no terminal, so the stub does too.
  stub tmux 'printf "file:///a:3\nfile:///b:4\n"'
  stub tv cat
  stub nvim "echo \"\$*\" >>'$tmp/opened'; cat >/dev/null"
  modules/core/.local/bin/tmux-links %1 </dev/null
  assert_eq "$(cat "$tmp/opened")" $'+4 /b\n+3 /a'
}
