# shellcheck shell=bash
# Shared setup for the agentvm bats files, which load it after helper.

script=$REPO/modules/agentvm/.local/libexec/agentvm/agentvm

# Sets up a machine in directory $1 with a repository, repo, without
# commits at a path with a space. git runs in $1, so it sits outside the
# checkout. The stubs in tests/stubs/agentvm stand in for container, the
# VM, the proxy, and its bridge. On Linux, where CI runs, uname reports
# Darwin, and the build's macOS cp -c, an option GNU cp lacks, drops the
# -c.
agentvm_setup() {
  tmp=$1
  mkdir -p "$tmp/home" "$tmp/vms"
  stub uname 'echo Darwin'
  stub sysctl 'echo 8'
  stub cp "[ \"\$1\" != -c ] || shift
exec $(command -v cp) \"\$@\""
  printf '[user]\n\tname = Test\n\temail = test@example.com\n' >"$tmp/gitconfig"
  export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state" XDG_DATA_HOME="$tmp/data" \
    PATH="$tmp/bin:$REPO/tests/stubs/agentvm:$PATH" DOTFILES_DIR="$REPO" STUB_STATE="$tmp" \
    ARGV_LOG="$tmp/argv.log" VMS="$tmp/vms" SNAPSHOT_LOG="$tmp/snapshot" PROXY_LOG="$tmp/proxy" \
    STATUS_LOG="$tmp/status" CONTEXT_LOG="$tmp/context" \
    GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
  mkdir -p "$XDG_STATE_HOME/agentvm"
  openssl req -x509 -newkey ec -pkeyopt ec_paramgen_curve:P-256 -nodes -days 1 -subj /CN=test \
    -keyout "$XDG_STATE_HOME/agentvm/ca.key" -out "$XDG_STATE_HOME/agentvm/ca.pem" 2>/dev/null

  repo="$tmp/my repo"
  git init -q "$repo"
  echo a >"$repo/a"
}

# Runs agentvm in $repo with stdin closed. Its proxy and bridge outlive
# the call, and bats waits on fd 3, so they get no fd 3.
vm() {
  (cd "$repo" && "$script" "$@") </dev/null 3>&-
}

# Runs agentvm in $repo and drops its output and status.
launch() {
  vm "$@" >/dev/null 2>&1 || :
}

# Stops every VM with its proxy and bridge.
prune_all() {
  launch prune
}

run_dir() {
  echo "$XDG_STATE_HOME"/agentvm/copies/*/run
}
