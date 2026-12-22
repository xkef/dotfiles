#!/usr/bin/env bats

load helper

setup() {
  tmp=$(scratch)
  export HOME="$tmp/home" XDG_STATE_HOME="$tmp/state"
  state="$XDG_STATE_HOME/dotfiles"
  mkdir -p "$HOME"
}

apply() {
  fish --no-config setup/apply "$@"
}

@test "a plan on a new machine shows the defaults, skips private, and writes nothing" {
  run -0 apply --plan --no-admin
  assert_grep '^admin: no$'
  assert_grep 'private *skip, private is not selected'
  assert_grep '^  core:$'
  [ ! -e "$state/modules" ]
}

@test "a new machine selects every module that fits it" {
  run -0 apply --plan
  for module in core helix zed kickstart wezterm; do
    assert_grep "^  $module:$"
  done
}

@test "private joins the plan and the dry run, with no directory to link" {
  mkdir -p "$state"
  printf 'core\nprivate\n' >"$state/modules"
  run -0 apply --plan
  refute_grep 'private *skip'
  apply --dry-run >/dev/null
}

@test "a dry run with --modules doesn't write the selection" {
  apply --dry-run --modules core,wezterm >/dev/null
  [ ! -e "$state/modules" ]
}

@test "a dry run leaves the checkout alone" {
  mkdir -p "$tmp/repo/modules/core"
  cp -R setup "$tmp/repo/setup"
  fish --no-config "$tmp/repo/setup/apply" --dry-run >/dev/null
  [ ! -L "$tmp/repo/state" ]
  [ ! -L "$tmp/repo/vm" ]
}

@test "--modules needs core and known modules" {
  run ! apply --plan --modules agents
  run ! apply --plan --modules core,nope
}

@test "--help lists the options" {
  run -0 apply --help
  assert_grep '--no-admin'
}
