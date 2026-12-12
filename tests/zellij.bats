#!/usr/bin/env bats
# zellij-nav's handoff to Neovim, and the theme hook's zellij theme.

load helper

nav=$REPO/modules/zellij/.local/bin/zellij-nav
hook=$REPO/modules/zellij/.config/theme/hooks.d/zellij

# A stub zellij records each call and answers list-clients with the
# command in $tmp/command, which runs in terminal_3.
setup() {
  tmp=$(scratch)
  stub zellij <<EOF
echo "\$*" >>"$tmp/calls"
if [ "\$2" = list-clients ]; then
  echo 'CLIENT_ID  ZELLIJ_PANE_ID RUNNING_COMMAND'
  echo "1          terminal_3     \$(cat "$tmp/command")"
fi
EOF
  export PATH="$tmp/bin:$PATH" ZELLIJ_ORIGIN_PANE_ID=terminal_3
}

# Prints the calls after list-clients.
calls() {
  grep -v '^action list-clients$' "$tmp/calls"
}

@test "at a shell prompt the keys move and resize zellij panes" {
  echo N/A >"$tmp/command"
  "$nav" move left
  "$nav" resize down
  assert_eq "$(calls)" "action move-focus left
action resize increase down"
}

@test "in Neovim the keys go on as Ctrl-hjkl and Alt-Shift-hjkl" {
  echo '/usr/bin/nvim README.md' >"$tmp/command"
  "$nav" move up
  "$nav" resize right
  assert_eq "$(calls)" "action send-keys --pane-id terminal_3 Ctrl k
action send-keys --pane-id terminal_3 Alt Shift l"
}

@test "a program named like Neovim but another doesn't take the keys" {
  echo 'nvimpager file' >"$tmp/command"
  "$nav" move right
  assert_eq "$(calls)" "action move-focus right"
}

@test "a bad action or direction fails and calls nothing" {
  echo N/A >"$tmp/command"
  run -2 "$nav" jump left
  run -2 "$nav" move sideways
  [ ! -e "$tmp/calls" ] || fail "called zellij: $(cat "$tmp/calls")"
}

@test "the theme hook writes the palette and the 16 terminal colors" {
  export XDG_CONFIG_HOME=$tmp/config THEME=test THEME_BACKGROUND=101010 THEME_FOREGROUND=f0f0f0
  for i in $(seq 0 15); do
    export "THEME_COLOR_$i=$(printf '0000%02x' "$i")"
  done
  mkdir -p "$XDG_CONFIG_HOME/zellij"
  touch "$XDG_CONFIG_HOME/zellij/config.kdl"

  "$hook"
  theme=$XDG_CONFIG_HOME/zellij/themes/dots.kdl
  grep -qx '    bg "#101010"' "$theme" || fail "no background: $(cat "$theme")"
  grep -qx '    blue "#000004"' "$theme" || fail "no blue: $(cat "$theme")"
  grep -qx '      bright_white "#00000f"' "$theme" || fail "no bright white: $(cat "$theme")"
  assert_eq "$(grep -c '^      ' "$theme")" 16
  assert_eq "$(find "$XDG_CONFIG_HOME/zellij" -type f | sort)" "$XDG_CONFIG_HOME/zellij/config.kdl
$theme"
}

@test "without a zellij config the theme hook writes nothing" {
  export XDG_CONFIG_HOME=$tmp/config
  "$hook"
  [ ! -e "$XDG_CONFIG_HOME/zellij" ] || fail "wrote $(find "$XDG_CONFIG_HOME/zellij")"
}
