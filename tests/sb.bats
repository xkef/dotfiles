#!/usr/bin/env bats
# The profile and settings sb passes to nono.

load helper

# A stub nono records its arguments. PATH holds only the stubs and the
# tools the test needs, and the throwaway HOME has no
# ~/.local/libexec/agents, so sb skips the real agent-skills and
# agent-trace.
setup() {
  tmp=$(scratch)
  stub nono 'printf "%s\n" "$@" >"$NONO_LOG"'
  mkdir -p "$tmp/home/.claude"
  cp modules/agents/.claude/settings.dotfiles.json "$tmp/home/.claude/"
  PATH="$tmp/bin:$(dirname "$(command -v fish)"):$(dirname "$(command -v jq)"):/usr/bin:/bin"
  export PATH HOME="$tmp/home" NONO_LOG="$tmp/nono.log"
}

sb() {
  fish --no-config -c "source modules/agents/.config/fish/functions/sb.fish; sb $*" 2>/dev/null
}

# Prints the argument after the line $1 in file $2.
arg_after() {
  grep -A1 -x -- "$1" "$2" | tail -1
}

@test "the repo settings reach Claude Code with its own sandbox off" {
  sb claude
  assert_grep '^claude$' "$NONO_LOG"
  settings=$(arg_after --settings "$NONO_LOG")
  assert_eq "$(jq -c .sandbox.enabled <<<"$settings")" false
  [ "$(jq -c .hooks.Stop <<<"$settings")" != null ]
}

@test "a grant that makes a PATH directory writable stops the launch" {
  sb claude
  assert_grep '^--strict-broker-path$' "$NONO_LOG"
}

@test "on macOS, the proxy CA joins the trust store for gh" {
  if [ "$(uname)" != Darwin ]; then
    skip "macOS only"
  fi
  sb claude
  assert_grep '^--trust-proxy-ca$' "$NONO_LOG"
}

@test "every launch picks a profile the repo ships" {
  for launch in claude pi; do
    sb "$launch"
    profile=$(arg_after --profile "$NONO_LOG")
    [ -f "modules/agents/.config/nono/profiles/$profile.json" ] || fail "sb $launch picked a missing profile: $profile"
  done
}

@test "in the agent VM, Claude Code runs without nono, its own sandbox, or permission prompts" {
  # The VM is the sandbox. Its image holds the skills, and installs
  # inside the VM would land on a disk that the VM throws away.
  stub claude 'printf "%s\n" "$@" >"$CLAUDE_LOG"'
  export CLAUDE_LOG="$tmp/claude.log"
  mkdir -p "$HOME/.local/libexec/agents"
  printf '#!/bin/sh\ntouch "%s"\n' "$tmp/skills-ran" >"$HOME/.local/libexec/agents/agent-skills"
  chmod +x "$HOME/.local/libexec/agents/agent-skills"
  fish --no-config -c "source modules/agents/.config/fish/functions/sb.fish
    function __sb_in_vm; true; end
    sb claude" 2>/dev/null
  [ ! -e "$NONO_LOG" ]
  [ ! -e "$tmp/skills-ran" ]
  assert_grep '^--dangerously-skip-permissions$' "$CLAUDE_LOG"
  assert_eq "$(jq -c .sandbox.enabled <<<"$(arg_after --settings "$CLAUDE_LOG")")" false
}

# Succeeds if this process may stream the unified log, which only an
# unsandboxed macOS process may.
can_stream() {
  local probe
  [ "$(uname)" = Darwin ] || return 1
  /usr/bin/log stream --predicate 'sender == "none"' >/dev/null 2>&1 3>&- &
  probe=$!
  sleep 1
  kill "$probe" 2>/dev/null || return 1
  # Reaping the probe here keeps bash's "Terminated" notice out of the
  # output.
  wait "$probe" 2>/dev/null || true
}

# Prints the given PIDs that still run.
running() {
  local pid
  for pid; do
    if kill -0 "$pid" 2>/dev/null; then
      echo "$pid"
    fi
  done
}

@test "the denial recorder stops its log stream when the shell that started it dies" {
  # A closed terminal kills the shell that runs sb before sb can stop
  # the recorder. bats waits on fd 3, so the background processes close
  # it.
  if ! can_stream; then
    skip "log stream needs unsandboxed macOS"
  fi
  sleep 300 3>&- &
  owner=$!
  XDG_STATE_HOME="$tmp/state" modules/agents/.local/libexec/agents/agent-trace record "$owner" 3>&- &
  recorder=$!
  sleep 2
  streams=$(pgrep -x -P "$recorder" log || true)
  [ -n "$streams" ] || fail "the recorder started no log stream"

  kill "$owner"
  wait "$owner" 2>/dev/null || true
  for _ in $(seq 15); do
    # shellcheck disable=SC2086 # one PID per word
    alive=$(running $recorder $streams)
    [ -z "$alive" ] && break
    sleep 1
  done
  if [ -n "$alive" ]; then
    for pid in $alive; do kill "$pid" 2>/dev/null; done
    fail "the log stream outlived the shell that started it"
  fi
}
