#!/usr/bin/env bats

load helper

setup() {
  tmp=$BATS_TEST_TMPDIR
  use_test_jj
  # A stub dots on PATH records the apply that update starts.
  stub dots 'echo "$*" >>"$DOTS_LOG"'
  export PATH="$tmp/bin:$PATH" DOTS_LOG="$tmp/dots.log"
  # mise keeps its trusted configs in its state dir, so pin that before
  # XDG_STATE_HOME moves. Otherwise a local mise.local.toml goes untrusted.
  export MISE_STATE_DIR="${MISE_STATE_DIR:-${XDG_STATE_HOME:-$HOME/.local/state}/mise}"
  export XDG_STATE_HOME="$tmp/state"
}

@test "update applies on a plain git clone" {
  # The README installs with a plain git clone, which has no .jj directory.
  git init -q -b main "$tmp/origin"
  git -C "$tmp/origin" -c user.name=t -c user.email=t@t commit -q --allow-empty -m init
  git clone -q "$tmp/origin" "$tmp/clone"
  DOTFILES_DIR="$tmp/clone" fish --no-config modules/core/.local/bin/dots update
  assert_grep '^apply$' "$DOTS_LOG"
}
