#!/usr/bin/env bats
# shellcheck disable=SC2154 # agentvm.bash sets script, tmp, and repo.
# What a single agentvm launch gives the VM. The tests inspect one shell
# session, which setup_file runs.

load helper
load agentvm

setup_file() {
  agentvm_setup "$BATS_FILE_TMPDIR"
  export tmp repo
  vm shell >"$tmp/out" 2>&1 || echo $? >"$tmp/failed"
}

teardown_file() {
  prune_all
}

@test "the launch succeeds" {
  [ ! -e "$tmp/failed" ] || fail "the launch failed: $(cat "$tmp/out"): $(cat "$ARGV_LOG")"
}

@test "stopping the proxy prints no job message" {
  refute_grep Terminated "$tmp/out"
}

@test "the snapshot holds the working tree, under a ref, without touching the index" {
  assert_eq "$(git -C "$repo" ls-tree --name-only "$(cat "$SNAPSHOT_LOG")")" a
  assert_eq "$(git -C "$repo" rev-parse refs/agentvm/snapshot)" "$(cat "$SNAPSHOT_LOG")"
  assert_eq "$(git -C "$repo" status --porcelain --untracked-files=no)" ""
}

@test "the VM gets no network device" {
  assert_grep '--network none' "$ARGV_LOG"
}

@test "the proxy password reaches the guest through the exchange directory, never an argument list" {
  pass=$(cat "$tmp/pass")
  [ -n "$pass" ]
  assert_eq "$(cat "$PROXY_LOG")" "nono:$pass"
  refute_grep "$pass" "$ARGV_LOG"
}

@test "the bridge relays the proxy socket into the VM" {
  assert_grep 'TCP:127.0.0.1:4242' "$ARGV_LOG"
  assert_grep '/proxy.sock:/opt/agentvm/proxy.sock' "$ARGV_LOG"
}

@test "the proxy starts with the agentvm profile and no other" {
  assert_grep '^nono proxy -p agentvm --port 0 --proxy' "$ARGV_LOG"
}

@test "the session directory goes when the session ends" {
  assert_eq "$(ls -d "$XDG_STATE_HOME"/agentvm/session.* 2>/dev/null)" ""
}

@test "only its user reaches the proxy's run directory" {
  # The proxy's socket takes any host user.
  assert_eq "$(ls -ld "$(run_dir)" | cut -c1-10)" drwx------
}

@test "the VM gets neither the host's agent state nor the dotfiles" {
  # Ignored files in the dotfiles stay out too.
  refute_grep "source=$XDG_STATE_HOME/agents[,/]" "$ARGV_LOG"
  refute_grep "source=$DOTFILES_DIR," "$ARGV_LOG"
}

@test "the caches belong to the repository" {
  # Otherwise one repository's VM could plant tools that another
  # repository's session runs.
  assert_grep "source=$XDG_STATE_HOME/agentvm/copies/.*/home/.cache,target=" "$ARGV_LOG"
}

@test "the guest may only read the clipboard folder" {
  # The host writes pasted images there, so a writable folder lets the
  # guest plant a link that the host's next write follows.
  assert_grep "source=$HOME/.cache/agentvm-clipboard,target=$HOME/.cache/agentvm-clipboard,readonly " "$ARGV_LOG"
}

@test "ls names the VM with its repository" {
  run -0 vm ls
  [[ $output == *"running"*"my repo"* ]]
}
