#!/usr/bin/env bats
# Which Bash commands the Claude Code guard hook blocks.

load helper

guard=$REPO/modules/agents/.claude/hooks/claude-bash-guard

# Built at run time, so this file doesn't trip the hook while it's edited.
printf -v trailer '%s-%s' Claude Session

# jj runs in this scratch directory, so it sits outside the checkout. CI
# checks out with plain git, so the checkout itself is no jj repository
# there. / sits in none.
setup_file() {
  tmp=$BATS_FILE_TMPDIR
  use_test_jj
  export REPO_DIR=$tmp/repo
  jj git init --quiet "$REPO_DIR"
}

# Feeds command $3 run in directory $2 to the guard, and fails unless
# the guard allows it, for $1 allow, or blocks it, for $1 block.
expect() {
  local want=$1 cwd=$2 command=$3 status=0
  jq -n --arg command "$command" --arg cwd "$cwd" '{tool_input: {command: $command}, cwd: $cwd}' |
    env -u NONO_CAP_FILE "$guard" 2>/dev/null || status=$?
  case "$want:$status" in
  allow:0 | block:2) ;;
  *) fail "expected $want, got exit $status: $command" ;;
  esac
}

# Runs expect $1 $2 on every line of stdin, and fails after the last line
# if any of them failed.
expect_all() {
  local command failed=0
  while IFS= read -r command; do
    expect "$1" "$2" "$command" || failed=1
  done
  return "$failed"
}

@test "git and jj pushes are blocked in every spelling" {
  expect_all block / <<'EOF'
git push
git push origin main
git --no-pager push
git -C /x push
git -c push.default=current push
/usr/bin/git push
command git push
env GIT_TRACE=1 git push
exec git push
xargs git push
echo main | xargs -I{} git push origin {}
timeout 9 git push
GIT_TRACE=1 git push
git --git-dir=.git push
git --git-dir .git push
sh -c "git push"
bash -c 'cd x && git push'
echo $(git push)
true; git push
true && git push
\git push
if true; then git push; fi
jj git push
jj --no-pager git push
jj -R . git push
jj --repository=. git push
jj git --quiet push -b main
/opt/homebrew/bin/jj git push
env jj git push
jj util exec -- git push
jj util exec -- sh -c "jj git push"
jj --config 'aliases.p=["git", "push"]' p
git -c alias.p=push p
EOF
}

@test "a push split over a line continuation is blocked" {
  expect block / $'git \\\n  push'
  expect block / $'jj git \\\n  push -b main'
}

@test "a session trailer in a commit message is blocked" {
  expect block / "git commit -m x --trailer '$trailer: 1'"
  expect block / "git commit -m 'x' -m '$trailer = 1'"
  expect block / "jj describe -m \"x

$trailer: 1\""
}

@test "jj options that run another program are blocked" {
  expect_all block / <<'EOF'
jj diff --tool x
jj show --tool=x
jj --config ui.pager=x log
jj log --config=ui.pager=x
jj diff --config-toml x
jj --config-file x.toml st
EOF
}

@test "git writes are blocked in a jj repository" {
  expect_all block "$REPO_DIR" <<'EOF'
git commit -m x
git -C . rebase main
git stash
git checkout -b x
env git reset --hard
cd x && git add .
EOF
}

@test "reads and look-alike text pass outside a jj repository" {
  # git commit passes only outside a jj repository.
  expect_all allow / <<EOF
git log
git show HEAD
git status
git diff
git log --oneline | head
jj log
jj log -r @
jj diff -r @-
jj st
jj git fetch
jj git remote list
jj describe -m "fix the git commit hook"
rg -n pushd
echo hello
echo $trailer
git commit -m x
git pushy
EOF
}

@test "reads and look-alike text pass in a jj repository" {
  expect_all allow "$REPO_DIR" <<'EOF'
git log
git show HEAD
jj log
rg "git add" .
jj describe -m "drop git stash"
EOF
}

@test "dangerouslyDisableSandbox passes without nono" {
  echo '{"tool_input": {"command": "ls", "dangerouslyDisableSandbox": true}}' |
    env -u NONO_CAP_FILE "$guard"
}

@test "dangerouslyDisableSandbox is blocked under nono" {
  run -2 env NONO_CAP_FILE=/x "$guard" \
    <<<'{"tool_input": {"command": "ls", "dangerouslyDisableSandbox": true}}'
}
