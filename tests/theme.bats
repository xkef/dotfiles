#!/usr/bin/env bats

load helper

theme=modules/core/.local/bin/theme

# The palettes come from the repo. A stub hook records what theme passes
# to every hook.
setup() {
  tmp=$(scratch)
  export XDG_CONFIG_HOME="$tmp/config" XDG_STATE_HOME="$tmp/state"
  mkdir -p "$XDG_CONFIG_HOME/theme/hooks.d"
  ln -s "$REPO/modules/core/.config/theme/palettes" "$XDG_CONFIG_HOME/theme/palettes"
  cat >"$XDG_CONFIG_HOME/theme/hooks.d/record" <<EOF
#!/bin/sh
echo "\$THEME \$THEME_BACKGROUND \$THEME_FOREGROUND \$THEME_COLOR_0 \$THEME_COLOR_15" >"$tmp/hook.log"
EOF
  chmod +x "$XDG_CONFIG_HOME/theme/hooks.d/record"
}

@test "a machine without a theme reports the dark default" {
  assert_eq "$("$theme" --current)" catppuccin-frappe
}

@test "a theme records itself and hands its palette to the hooks" {
  "$theme" catppuccin-mocha
  assert_eq "$(cat "$XDG_STATE_HOME/theme/current")" catppuccin-mocha
  assert_eq "$("$theme" --current)" catppuccin-mocha
  assert_eq "$(cat "$tmp/hook.log")" "catppuccin-mocha 1e1e2e cdd6f4 45475a bac2de"
}

@test "an unknown name fails and keeps the current theme" {
  "$theme" catppuccin-mocha
  run ! "$theme" nope
  assert_eq "$("$theme" --current)" catppuccin-mocha
}

@test "every theme parses into a full palette" {
  for name in $("$theme" --list); do
    "$theme" "$name"
    [ "$(wc -w <"$tmp/hook.log")" -eq 5 ] || fail "$name palette: $(cat "$tmp/hook.log")"
  done
}

@test "the rex hook gives up on an app launch that hangs" {
  [ -d /Applications/Rex.app ] || skip "Rex.app is not installed"
  stub defaults 'exit 0'
  stub rex 'exit 0'
  stub sleep 'exit 0'
  stub open "/bin/sleep 5; touch '$tmp/open-returned'"
  # bats waits for every process that holds descriptor 3.
  PATH="$tmp/bin:$PATH" run -0 modules/rex/.config/theme/hooks.d/rex 3>&-
  assert_grep "didn't connect"
  [ ! -e "$tmp/open-returned" ] || fail "the hook waited for open"
}
