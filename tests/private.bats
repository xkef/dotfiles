#!/usr/bin/env bats
# encrypt and decrypt round-trip the private archive.

load helper

# encrypt archives files under $HOME into private/home.tar.age, and
# decrypt writes them back, where git picks up the identity. Copies of the
# scripts work on a test private/ with a test age key, which a stub op
# returns, and a test signing key, which git config names. The repo's git
# config includes the identity that decrypt writes.
setup() {
  tmp=$(scratch)
  repo="$tmp/repo"
  identity="$tmp/home/.config/git/identity"
  archive="$repo/private/home.tar.age"
  mkdir -p "$repo/setup/private" "$repo/.mise/tasks" "$repo/private" \
    "$tmp/home/.config/git" "$tmp/home/.config/fish" "$tmp/home/.ssh"
  ln -s "$REPO/modules/core/.config/git/config" "$tmp/home/.config/git/config"
  cp setup/private/decrypt setup/private/archive.sh "$repo/setup/private/"
  cp .mise/tasks/encrypt "$repo/.mise/tasks/"
  cp .mise/lib.sh "$repo/.mise/"
  age-keygen -pq -o "$tmp/key" 2>/dev/null
  age-keygen -y "$tmp/key" >"$repo/private/recipients"
  stub op "cat '$tmp/key'"
  ssh-keygen -q -t ed25519 -N '' -f "$tmp/signer"
  ssh-keygen -q -t ed25519 -N '' -f "$tmp/stranger"
  printf 'dotfiles namespaces="dotfiles-archive" %s\n' "$(cat "$tmp/signer.pub")" >"$repo/private/allowed_signers"
}

in_repo() {
  (cd "$repo" && env PATH="$tmp/bin:$PATH" HOME="$tmp/home" \
    GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.signingkey GIT_CONFIG_VALUE_0="$tmp/signer" "$@")
}

decrypt() {
  in_repo setup/private/decrypt
}

encrypt() {
  in_repo .mise/tasks/encrypt "$@"
}

# Archives a git identity, older than the archive, and removes the
# plaintext.
archive_identity() {
  printf '[user]\n\temail = ada@example.com\n[credential "https://github.com"]\n\thelper = ada\n' >"$identity"
  touch -t 200001010000 "$identity"
  encrypt "$identity"
  rm "$identity"
}

# Archives a file with the content "private" at $1 and removes the
# plaintext.
archive_file() {
  echo private >"$1"
  encrypt "$1"
  rm "$1"
}

git_global() {
  HOME="$tmp/home" XDG_CONFIG_HOME="$tmp/home/.config" git config --global --includes "$@"
}

@test "without op, decrypt writes nothing and exits 0" {
  # The apply goes on, and the next one retries.
  env PATH=/usr/bin:/bin HOME="$tmp/home" setup/private/decrypt 2>/dev/null
  [ ! -e "$identity" ]
}

@test "a second encrypt adds to the archive and keeps the first file" {
  archive_identity
  archive_file "$tmp/home/.ssh/github.pub"
  decrypt
  [ -e "$identity" ]
  [ -e "$tmp/home/.ssh/github.pub" ]
}

@test "the decrypted identity is readable only by its owner" {
  archive_identity
  decrypt
  [ -n "$(find "$identity" -perm 600)" ]
}

@test "private/ doesn't name the identity" {
  archive_identity
  assert_eq "$(find "$repo/private" -name '*identity*')" ""
}

@test "encrypt refuses a path outside HOME" {
  run ! encrypt "$tmp/home/../escape"
}

@test "git includes the decrypted identity" {
  archive_identity
  decrypt
  assert_eq "$(git_global user.email)" ada@example.com
}

@test "the identity's credential helper wins over the repo's" {
  archive_identity
  decrypt
  assert_eq "$(git_global --get-all credential.https://github.com.helper | tail -1)" ada
}

@test "an unchanged plaintext decrypts again silently" {
  archive_identity
  decrypt
  run -0 decrypt
  assert_eq "$output" ""
}

@test "a plaintext edited after its archived copy survives decrypt" {
  archive_identity
  decrypt
  echo edited >>"$identity"
  decrypt 2>/dev/null
  assert_grep '^edited$' "$identity"
}

@test "decrypt leaves a link into the repo alone, and encrypt refuses links" {
  # The archive only adds files. A link at an archived path points into
  # the repo, as setup/link's links do, so decrypt must not write private
  # content into a tracked file.
  local_fish="$tmp/home/.config/fish/local.fish"
  archive_file "$local_fish"
  echo tracked >"$tmp/tracked"
  touch -t 200001010000 "$tmp/tracked"
  ln -s "$tmp/tracked" "$local_fish"
  decrypt 2>/dev/null
  assert_eq "$(cat "$tmp/tracked")" tracked
  run ! encrypt "$local_fish"
}

@test "decrypt refuses an unsigned archive" {
  archive_file "$tmp/home/.config/fish/local.fish"
  rm "$archive.sig"
  run ! decrypt
  [ ! -e "$tmp/home/.config/fish/local.fish" ]
}

@test "decrypt refuses a signature from a key that private/allowed_signers lacks" {
  archive_file "$tmp/home/.config/fish/local.fish"
  ssh-keygen -Y sign -n dotfiles-archive -f "$tmp/stranger" <"$archive" >"$archive.sig" 2>/dev/null
  run ! decrypt
  [ ! -e "$tmp/home/.config/fish/local.fish" ]
}

@test "decrypt and encrypt refuse a signature for other content" {
  archive_file "$tmp/home/.config/fish/local.fish"
  ssh-keygen -Y sign -n dotfiles-archive -f "$tmp/signer" <"$repo/private/recipients" >"$archive.sig" 2>/dev/null
  run ! decrypt
  run ! encrypt
  [ ! -e "$tmp/home/.config/fish/local.fish" ]
}
