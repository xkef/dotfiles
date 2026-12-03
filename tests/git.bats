#!/usr/bin/env bats
# A machine without the private archive has no signing key, so the
# tracked config must not demand one. The identity turns signing on next
# to its key.

load helper

setup() {
  tmp=$BATS_TEST_TMPDIR
  mkdir -p "$tmp/home/.config/git" "$tmp/repo"
  ln -s "$REPO/modules/core/.config/git/config" "$tmp/home/.config/git/config"
  export HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" SSH_AUTH_SOCK=
  git -C "$tmp/repo" init -q
}

git_test() {
  git -C "$tmp/repo" -c user.name=test -c user.email=test@example.com "$@"
}

@test "a commit needs no private identity" {
  git_test commit -q --allow-empty -m test
}

@test "an annotated tag needs no private identity" {
  git_test commit -q --allow-empty -m test
  git_test tag -a -m test v0
}
