#!/usr/bin/env bats
# The nono profiles keep host-run files read-only.

load helper

profiles=$REPO/modules/agents/.config/nono/profiles

# The toolchain homes the agents profile must set. A toolchain home that
# the profile doesn't set points at the host's.
home_vars=(CARGO_HOME RUSTUP_HOME GOPATH GOBIN GOCACHE UV_CACHE_DIR
  UV_PYTHON_INSTALL_DIR UV_TOOL_DIR UV_TOOL_BIN_DIR npm_config_cache MAVEN_USER_HOME
  MISE_CACHE_DIR)

# nono resolves the profiles and their paths under a throwaway HOME. The
# claude profile grants /tmp/claude-$UID, which may hold $TMPDIR, so the
# HOME lives in the checkout. nono skips a grant whose path doesn't
# exist, so every path exists before the checks.
setup() {
  if ! command -v nono >/dev/null; then
    skip "nono is not installed"
  fi
  tmp=$(scratch)
  export HOME="$tmp/home"
  export XDG_CONFIG_HOME="$HOME/.config" XDG_DATA_HOME="$HOME/.local/share" \
    XDG_CACHE_HOME="$HOME/.cache" XDG_STATE_HOME="$HOME/.local/state"
  mkdir -p "$XDG_CONFIG_HOME/nono" "$tmp/work"
  cp -R "$profiles" "$XDG_CONFIG_HOME/nono/profiles"
  printf '[updates]\ncheck = false\n' >"$XDG_CONFIG_HOME/nono/config.toml"

  # The host runs what these hold, outside the sandbox: toolchains, crate
  # sources, jars, npx packages, jj's per-repository config, and VS Code
  # extensions.
  host_paths=("$XDG_DATA_HOME/rustup/toolchains" "$XDG_DATA_HOME/uv/tools"
    "$XDG_DATA_HOME/go/bin" "$XDG_DATA_HOME/cargo/registry/src"
    "$XDG_CACHE_HOME/uv" "$HOME/.m2/repository" "$XDG_CONFIG_HOME/jj/repos"
    "$HOME/.npm/_npx" "$HOME/.vscode/extensions")
  if [ "$(uname)" = Darwin ]; then
    host_paths+=("$HOME/Library/Caches/go-build"
      "$HOME/Library/Application Support/Code/User")
  fi

  homes=$(jq -r '.environment.set_vars // {} | to_entries[] | "\(.key)=\(.value)"' "$profiles/agents.json")
  home_paths=()
  for var in "${home_vars[@]}"; do
    value=$(printf '%s\n' "$homes" | sed -n "s/^$var=//p")
    if [ -n "$value" ]; then
      home_paths+=("$(eval "printf '%s' \"$value\"")")
    fi
  done

  mkdir -p "${host_paths[@]}" "${home_paths[@]}" "$HOME/.local/libexec/agents" \
    "$XDG_CACHE_HOME/mise/exec" "$HOME/.agents"
  touch "$HOME/.m2/settings.xml"
}

# Prints ALLOWED or DENIED for operation $1 on path $2 in the claude
# profile.
verdict() {
  nono why --profile claude --allow "$tmp/work" --op "$1" --path "$2" 2>/dev/null |
    grep -m1 -E '^(ALLOWED|DENIED)$'
}

# Prints how often a dry run of the claude profile with arguments $@
# enables LaunchServices.
launch_services() {
  nono run --dry-run -vv --profile claude --allow "$tmp/work" "$@" -- true 2>&1 |
    grep -c -- '--allow-launch-services enabled' || true
}

@test "the profile sets every toolchain home" {
  for var in "${home_vars[@]}"; do
    grep -q "^$var=." <<<"$homes" || fail "the profile leaves $var at the host's"
  done
}

@test "Maven writes the sandbox's repository" {
  assert_grep '^MAVEN_OPTS=.*-Dmaven\.repo\.local=' <(printf '%s\n' "$homes")
}

@test "the agent can't write what the host runs" {
  for path in "${host_paths[@]}"; do
    [ "$(verdict write "$path")" = DENIED ] || fail "the agent may write $path"
  done
}

@test "the agent writes its own toolchain homes" {
  for path in "${home_paths[@]}"; do
    [ "$(verdict write "$path")" = ALLOWED ] || fail "the agent may not write $path"
  done
}

@test "the agent can't read mise's exec cache" {
  # mise caches the output of a config's exec() templates, which may be
  # a token.
  assert_eq "$(verdict read "$XDG_CACHE_HOME/mise/exec")" DENIED
}

@test "the agent can't rewrite the shared instructions and skills" {
  # The next session reads them.
  assert_eq "$(verdict write "$HOME/.agents")" DENIED
}

@test "the agent reads jj and Maven config, agent-state, and the shared instructions" {
  for path in "$XDG_CONFIG_HOME/jj/repos" "$HOME/.m2/settings.xml" \
    "$HOME/.local/libexec/agents" "$HOME/.agents"; do
    [ "$(verdict read "$path")" = ALLOWED ] || fail "the agent may not read $path"
  done
}

@test "LaunchServices takes both the profile's opt-in and the flag" {
  # A direct LaunchServices open starts an app outside the sandbox. sb
  # grants it per launch through SB_ALLOW_LAUNCH_SERVICES. The run with
  # the flag proves that the log line is still the one to look for.
  assert_eq "$(launch_services --allow-launch-services)" 1
  assert_eq "$(launch_services)" 0
}
