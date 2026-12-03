#!/usr/bin/env bats
# setup/link links, backs up, prunes, and reruns clean.

load helper

setup() {
  tmp=$(scratch)
  export HOME="$tmp/home"
  state="$tmp/state"
  mkdir -p "$HOME/.config/fish"
}

link_modules() {
  setup/link "$state" "$@" >/dev/null
}

@test "a dry run links nothing" {
  setup/link --dry-run "$state" core >/dev/null
  [ ! -e "$HOME/.config/starship.toml" ]
}

@test "a file in the way moves to the backup, and the link takes its place" {
  echo mine >"$HOME/.config/fish/config.fish"
  link_modules core
  assert_eq "$(readlink "$HOME/.config/fish/config.fish")" "$REPO/modules/core/.config/fish/config.fish"
  assert_eq "$(cat "$(find "$state/backup" -path '*/.config/fish/config.fish')")" mine
}

@test "mise's global.toml links as config.toml" {
  # mise would load global.toml as a project config, so it links under
  # the name mise reads.
  link_modules core
  [ -L "$HOME/.config/mise/config.toml" ]
}

@test "a module's README.md stays out of ~" {
  # A module's top-level README.md documents the module.
  link_modules agents
  [ ! -e "$HOME/README.md" ]
}

@test "files git ignores stay out of ~" {
  # Finder writes .DS_Store files into the checkout. A fresh clone has
  # none, so only a used checkout exercises this.
  link_modules core agents
  run -0 bash -c "find '$HOME' -type l -exec readlink {} + | git check-ignore --stdin || true"
  assert_eq "$output" ""
}

@test "a rerun has nothing to do, and says so" {
  link_modules core
  assert_eq "$(setup/link "$state" core)" "no link changes"
}

@test "a link whose source left goes, and a foreign link stays" {
  # A recorded path that no longer points into the repo is the user's.
  link_modules core
  ln -s "$REPO/modules/core/gone" "$HOME/.gone"
  echo "$HOME/.gone" >>"$state/links"
  ln -s /elsewhere "$HOME/.mine"
  echo "$HOME/.mine" >>"$state/links"
  link_modules core
  [ ! -L "$HOME/.gone" ]
  [ -L "$HOME/.mine" ]
}

@test "a module that leaves the selection takes its links along" {
  link_modules core agents
  [ -L "$HOME/.claude/CLAUDE.md" ]
  link_modules core
  [ ! -L "$HOME/.claude/CLAUDE.md" ]
}

@test "a source that is a link links to the file it resolves to" {
  link_modules core agents
  assert_eq "$(readlink "$HOME/.pi/agent/AGENTS.md")" "$REPO/modules/agents/.agents/AGENTS.md"
}
