#!/usr/bin/env bats
# shellcheck disable=SC2154 # agentvm.bash sets script, tmp, and repo.
# agentvm keeps its sandbox: proxy, shares, copy, review, status, and the
# VM's life. agentvm-launch.bats checks what a single launch gives the VM.

load helper
load agentvm

setup() {
  agentvm_setup "$BATS_TEST_TMPDIR"
}

teardown() {
  prune_all
}

clear_log() {
  : >"$ARGV_LOG"
}

# Prints the PIDs of the VM's proxy and bridge.
proxy_pids() {
  cat "$(run_dir)/pids" "$(run_dir)/proxy.pid"
}

# Fails if a PID in $@ still runs.
assert_stopped() {
  local pid
  sleep 0.2
  for pid; do
    ! kill -0 "$pid" 2>/dev/null || fail "process $pid of the proxy still runs"
  done
}

@test "the next session runs in the VM through exec, with the host's TERM" {
  # container's default of xterm makes nvim scroll splits with margins
  # that tmux ignores.
  launch shell
  clear_log
  TERM=tmux-256color COLORTERM=truecolor launch shell
  refute_grep '^container run' "$ARGV_LOG"
  refute_grep '^nono' "$ARGV_LOG"
  assert_grep '^container exec .*--env TERM=tmux-256color .* bash /opt/agentvm/guest/session.sh shell' "$ARGV_LOG"
  assert_grep '--env COLORTERM=truecolor ' "$ARGV_LOG"
}

@test "a new profile restarts the proxy on its port and keeps the VM and bridge" {
  # The old proxy holds the port until it exits.
  launch shell
  clear_log
  launch --extends extra shell
  assert_grep '^nono proxy -p agentvm --extends extra --port 4242 ' "$ARGV_LOG"
  refute_grep '^socat' "$ARGV_LOG"
  kill -0 "$(cat "$(run_dir)/proxy.pid")" 2>/dev/null ||
    fail "the proxy did not come back on its port: $(cat "$(run_dir)/proxy.log")"
}

@test "a profile the proxy has doesn't restart it" {
  launch --extends extra shell
  clear_log
  launch --extends extra shell
  refute_grep '^nono' "$ARGV_LOG"
}

@test "a failed restart leaves its profile out, so the next session tries again" {
  launch shell
  NONO_FAILS=1 launch --extends third shell
  clear_log
  launch --extends third shell
  assert_grep '^nono proxy .*--extends third ' "$ARGV_LOG"
}

@test "stop ends the VM, its proxy, and its bridge" {
  launch shell
  pids=$(proxy_pids)
  launch stop
  assert_eq "$(ls "$VMS")" ""
  # shellcheck disable=SC2086 # one PID per word
  assert_stopped $pids
  assert_eq "$(ls -d "$XDG_STATE_HOME"/agentvm/copies/*/run 2>/dev/null)" ""
}

@test "the launcher marks its tmux pane while the session runs" {
  # tmux learns nothing from OSC 7. The window formats show the mark.
  TMUX_PANE=%9 launch shell
  assert_grep '^tmux set -p -t %9 @agentvm 1' "$ARGV_LOG"
  assert_grep '^tmux set -pu -t %9 @agentvm' "$ARGV_LOG"
}

@test "after a lost VM, the next session starts anew and writes through no link the guest left" {
  # As after a reboot, the VM went away under its run directory, where
  # the guest left a link at the next proxy password.
  echo untouched >"$tmp/victim"
  VICTIM="$tmp/victim" launch shell
  rm "$VMS"/*
  clear_log
  launch shell
  assert_grep '^container run' "$ARGV_LOG"
  assert_eq "$(cat "$tmp/victim")" untouched
}

@test "a build prints plain progress, uses the host's cores, keeps the cache, and stops the builder" {
  # The redrawn view flickers the cursor. The context gets the recipe's
  # base apart from the whole tree.
  mkdir -p "$XDG_DATA_HOME/agentvm"
  echo rootfs >"$XDG_DATA_HOME/agentvm/alarm.tar.gz"
  vm build >/dev/null 2>&1 || fail "the build failed: $(cat "$ARGV_LOG")"
  assert_grep '^container build --progress plain --cpus 8 ' "$ARGV_LOG"
  refute_grep '^container builder delete' "$ARGV_LOG"
  assert_grep '^container builder stop' "$ARGV_LOG"
  assert_grep '^base.tar$' "$CONTEXT_LOG"
  assert_grep '^source.tar$' "$CONTEXT_LOG"
}

@test "build --fresh empties the builder and skips the cache" {
  mkdir -p "$XDG_DATA_HOME/agentvm"
  echo rootfs >"$XDG_DATA_HOME/agentvm/alarm.tar.gz"
  vm build --fresh >/dev/null 2>&1
  assert_grep '^container builder delete' "$ARGV_LOG"
  assert_grep '--no-cache' "$ARGV_LOG"
}

@test "without a usable image, the launch fails and says why" {
  NO_IMAGE=1 run ! vm shell
  assert_grep 'blobs/sha256/9ea7'
}

@test "take applies the VM's changes once you answer t, then resets the copy" {
  launch shell
  clear_log
  (cd "$repo" && echo t | CHANGE=1 "$script" take) >/dev/null 2>&1 3>&- || :
  assert_eq "$(cat "$repo/pwned" 2>/dev/null)" pwned
  git -C "$repo" rev-parse -q --verify refs/remotes/agentvm/vm >/dev/null ||
    fail "the VM's commits are not agentvm/vm"
  assert_grep 'session.sh reset$' "$ARGV_LOG"
}

@test "take without an answer keeps the changes" {
  launch shell
  CHANGE=1 launch take
  [ ! -e "$repo/pwned" ]
}

@test "the review waits for a late answer after the VM left stdin non-blocking" {
  (cd "$repo" && { sleep 2 && echo t; } | CHANGE=1 NONBLOCK=1 "$script" shell) >/dev/null 2>&1 3>&- || :
  assert_eq "$(cat "$repo/pwned" 2>/dev/null)" pwned
}

@test "a bundle on a commit the repository lacks never reaches the repository" {
  launch shell
  (cd "$repo" && echo t | CHANGE=1 BASE=0123456789abcdef0123456789abcdef01234567 "$script" take) >/dev/null 2>&1 3>&- || :
  [ ! -e "$repo/pwned" ]
}

@test "--mount with :ro shares a folder read-only" {
  mkdir -p "$tmp/docs"
  launch --mount "$tmp/docs:ro" shell
  assert_grep "--mount type=bind,source=$tmp/docs,target=$tmp/docs,readonly " "$ARGV_LOG"
}

@test "--publish serves a port and tells the guest" {
  launch --publish 3000 shell
  assert_grep "--publish-socket .*/run/ports/3000:/home/$USER/.local/state/agentvm/ports/3000 " "$ARGV_LOG"
  assert_grep '^socat TCP-LISTEN:3000,bind=127.0.0.1,fork,reuseaddr UNIX-CONNECT:.*/run/ports/3000$' "$ARGV_LOG"
  assert_grep '--env AGENTVM_PORTS=3000 ' "$ARGV_LOG"
}

@test "a nested repository gets its copy outside the outer copy" {
  # In the outer copy, the outer repository's VM could swap the folder
  # for a link. The container stub plays that guest.
  outer="$(cd "$tmp" && pwd -P)/outer"
  git init -q "$outer"
  git init -q "$outer/inner"
  (cd "$outer" && NEST_ROOT="$outer" "$script" shell) </dev/null >/dev/null 2>&1 3>&- || :
  clear_log
  (cd "$outer/inner" && "$script" shell) </dev/null >/dev/null 2>&1 3>&- || :
  inner_copy=$(tr ' ' '\n' <"$ARGV_LOG" | sed -n "s|^type=bind,source=\(.*\),target=$outer/inner\$|\1|p")
  [ -n "$inner_copy" ] || fail "the nested repository got no copy"
  [ "$(cd "$inner_copy" && pwd -P)" != "$(cd "$HOME" && pwd -P)" ]
}

@test "the launcher refuses its own state" {
  # A VM pane's reported folder could lead the host into a repository
  # the guest wrote.
  planted="$XDG_STATE_HOME/agentvm/copies/planted"
  mkdir -p "$planted"
  git init -q "$planted"
  run ! bash -c 'cd "$1" && "$2" pane "$1"' sh "$planted" "$script" </dev/null 3>&-
}

@test "a pane for a folder the host lacks fails" {
  run ! vm pane "$tmp/nowhere"
}

@test "a machine's untracked local profile joins the proxy" {
  mkdir -p "$HOME/.config/nono/profiles"
  echo '{}' >"$HOME/.config/nono/profiles/agentvm-local.json"
  launch shell
  assert_grep '^nono proxy -p agentvm --extends agentvm-local ' "$ARGV_LOG"
}

# Runs a session with --on-status and the guest status that the
# environment assignments in $@ describe.
status_session() {
  env "$@" bash -c 'cd "$1" && "$2" --on-status "$3" shell' sh "$repo" "$script" \
    "$REPO/tests/stubs/agentvm/on-status" </dev/null >/dev/null 2>&1 3>&- || :
}

@test "the guest's status files reach --on-status as NAME VALUE, then empty, then nothing" {
  # VALUE is empty when the file goes, and no arguments follow when the
  # session ends.
  status_session GUEST_STATUS='busy\tBash'
  assert_eq "$(cat "$STATUS_LOG")" "$(printf '[state busy\tBash]\n[state ]\n[]')"
}

@test "an escape sequence in a status doesn't reach the status command" {
  status_session GUEST_STATUS='\033]52;c;cHduZWQ=\abusy'
  refute_grep "$(printf '\033')" "$STATUS_LOG"
}

@test "the host reads no status through a link the guest left" {
  printf 'secret\n' >"$tmp/secret"
  status_session GUEST_STATUS='x' GUEST_LINK="$tmp/secret"
  refute_grep secret "$STATUS_LOG"
}

@test "a status file outside the allowed names doesn't reach the status command" {
  status_session GUEST_STATUS='busy' GUEST_NAME='bad name'
  refute_grep 'bad name' "$STATUS_LOG"
}

@test "two sessions in one VM each report only their own status" {
  status_session GUEST_STATUS='busy' &
  sleep 0.5
  status_session GUEST_STATUS=idle STATUS_LOG="$tmp/status2"
  wait
  refute_grep idle "$STATUS_LOG"
  refute_grep busy "$tmp/status2"
}

@test "a bridge that dies before it listens stops the launch and leaves no VM" {
  # Instead of waiting for the socket.
  (cd "$repo" && SOCAT_FAILS=1 "$script" shell) </dev/null >/dev/null 2>&1 3>&- &
  launch=$!
  for _ in $(seq 50); do
    kill -0 "$launch" 2>/dev/null || break
    sleep 0.1
  done
  if kill -0 "$launch" 2>/dev/null; then
    pkill -P "$launch" 2>/dev/null || :
    kill "$launch"
    fail "a dead bridge left the launch waiting"
  fi
  ! wait "$launch" || fail "a dead bridge let the launch succeed"
  assert_eq "$(ls -d "$XDG_STATE_HOME"/agentvm/copies/*/run 2>/dev/null)" ""
}

@test "prune stops every VM with its proxy, frees the builder and images, and keeps the copies" {
  # Every VM includes one an older agentvm started.
  launch shell
  : >"$VMS/agentvm-4242-17"
  pids=$(proxy_pids)
  clear_log
  vm prune >/dev/null 2>&1 || fail "prune failed: $(cat "$ARGV_LOG")"
  assert_eq "$(ls "$VMS")" ""
  # shellcheck disable=SC2086 # one PID per word
  assert_stopped $pids
  assert_grep '^container builder delete' "$ARGV_LOG"
  assert_grep '^container image prune' "$ARGV_LOG"
  [ -n "$(ls -d "$XDG_STATE_HOME"/agentvm/copies/*/copy 2>/dev/null)" ]
}

@test "the review turns control characters into visible text and keeps tabs and UTF-8" {
  # The guest's patch reaches the terminal through the diff pager.
  visible=$(printf 'a\033[2Jb\r\302\233c\tok \303\274\n' |
    bash -c '. "$1"; visible' sh "$script")
  assert_eq "$visible" "$(printf 'a^[[2Jb^M<U+009B>c\tok \303\274')"
}

@test "the prompt in the VM shows the shield that WezTerm puts on VM panes" {
  mark=$(sed -n 's/^M\.MARK = "\(.*\)"$/\1/p' modules/wezterm/.config/wezterm/agentvm.lua)
  [ -n "$mark" ]
  sed -n '/^\[env_var\.PROMPT_AGENTVM\]/,/^format/p' modules/core/.config/starship.toml |
    grep -qxF "symbol = '$mark '"
}
