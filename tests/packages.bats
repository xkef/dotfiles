#!/usr/bin/env bats
# A failed cask warns and a failed formula fails.

load helper

# Stubs make the installer take the macOS path. `brew bundle check`
# reports every list incomplete, and brew fails on the list whose file
# name matches BREW_FAIL. The curl stub stands in for the mise.run
# script, which installs into ~/.local/bin of an empty HOME.
setup() {
  tmp=$(scratch)
  stub uname 'echo Darwin'
  stub brew <<'EOF'
echo "$*" >>"$BREW_LOG"
case "$*" in "bundle check"* | *"$BREW_FAIL"*) exit 1 ;; esac
EOF
  stub curl <<'EOF'
printf 'mkdir -p "$HOME/.local/bin"\nprintf "#!/bin/sh\\n" >"$HOME/.local/bin/mise"\nchmod +x "$HOME/.local/bin/mise"\n'
EOF
  export PATH="$tmp/bin:$PATH" BREW_LOG="$tmp/brew.log" CI=false DOTFILES_PACKAGES="core desktop"
  export BREW_FAIL=desktop.casks HOME="$tmp/home"
}

@test "a failed cask warns, and the selected lists install" {
  setup/packages/install 2>/dev/null
  assert_grep core "$BREW_LOG"
  [ -x "$HOME/.local/bin/mise" ]
  refute_grep agents "$BREW_LOG"
}

@test "a failed formula fails the install, even in a list that holds a cask" {
  export BREW_FAIL=core.formulae
  run ! setup/packages/install
}

@test "without admin, a brew prefix this user can't write installs nothing" {
  # A fish on PATH and an installed mise need no download.
  mkdir -p "$HOME/.local/bin"
  printf '#!/bin/sh\n' >"$HOME/.local/bin/mise"
  chmod +x "$HOME/.local/bin/mise"
  stub brew 'case "$*" in --prefix) echo /System ;; *) echo "$*" >>"$BREW_LOG" ;; esac'
  stub curl 'exit 1'
  stub fish ''
  DOTFILES_ADMIN=no setup/packages/install 2>/dev/null
  [ ! -s "$BREW_LOG" ]
}

@test "--list prints the selected lists and installs nothing" {
  run -0 setup/packages/install --list
  assert_grep '^core:$'
  refute_grep '^agents:$'
  [ ! -s "$BREW_LOG" ]
}
