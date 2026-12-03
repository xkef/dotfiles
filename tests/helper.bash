# shellcheck shell=bash
# Shared setup for the bats files, which load it with `load helper`.

bats_require_minimum_version 1.5.0

# The tests name repo paths relative to the root, where mise runs them.
cd "$BATS_TEST_DIRNAME/.." || exit
REPO=$PWD

# Prints a new directory under the checkout's .claude/tmp/, which
# teardown removes once the test assigns it to tmp. A shared temp
# directory leaks files between the accounts on a machine, and git
# ignores .claude/. A failed jj or git command in it walks up to this
# repo, so a test that runs either uses $BATS_TEST_TMPDIR, outside the
# checkout, instead.
scratch() {
  mkdir -p .claude/tmp
  mktemp -d "$REPO/.claude/tmp/$(basename "$BATS_TEST_FILENAME" .bats).XXXXXX"
}

teardown() {
  if [[ ${tmp:-} == "$REPO/.claude/tmp/"* ]]; then
    rm -rf "$tmp"
  fi
}

# Gives jj an identity, so that it commits in a scratch repository.
use_test_jj() {
  printf '[user]\nname = "Test"\nemail = "test@example.com"\n' >"$tmp/jj.toml"
  export JJ_CONFIG="$tmp/jj.toml"
}

# Writes the executable $tmp/bin/$1, a sh script with the body $2, or the
# body on stdin.
stub() {
  mkdir -p "$tmp/bin"
  {
    echo '#!/bin/sh'
    if [ $# -gt 1 ]; then
      printf '%s\n' "$2"
    else
      cat
    fi
  } >"$tmp/bin/$1"
  chmod +x "$tmp/bin/$1"
}

fail() {
  echo "$1" >&2
  return 1
}

# Fails with both values unless $1 equals $2.
assert_eq() {
  if [ "$1" = "$2" ]; then
    return
  fi
  printf 'expected: %s\nactual:   %s\n' "$2" "$1" >&2
  return 1
}

# Fails unless a line of file $2, or of $output without $2, matches the
# basic regex $1.
assert_grep() {
  if grep -q -e "$1" "${2:--}" <<<"${output:-}"; then
    return
  fi
  printf 'no line matches: %s\nin:\n%s\n' "$1" "$(cat "${2:--}" <<<"${output:-}")" >&2
  return 1
}

# Fails if a line of file $2, or of $output without $2, matches the basic
# regex $1.
refute_grep() {
  if ! grep -q -e "$1" "${2:--}" <<<"${output:-}"; then
    return
  fi
  printf 'a line matches: %s\n%s\n' "$1" "$(grep -e "$1" "${2:--}" <<<"${output:-}")" >&2
  return 1
}
