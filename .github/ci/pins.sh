#!/usr/bin/env bash
# CI checks of pinned tools (scripts/lib/pins.sh) with shfmt, in a throwaway home and a copy of this
# repo: a version installs and switches, and every failure leaves the copy that was there in use.
# Needs the network and nothing else; the real config, Homebrew and your home aren't touched.
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$repo/scripts" "$repo/config" "$repo/bin" "$work/"
cp "$repo/.github/ci/pins-fixture/"* "$work/config/mise/"
printf '[Test]\nshfmt shfmt mise:shfmt mise:shfmt\n' >"$work/packages.txt"
export HOME="$work/home"
unset XDG_DATA_HOME XDG_STATE_HOME XDG_CONFIG_HOME XDG_CACHE_HOME ZDOTDIR
export SHELL=/bin/zsh
# Another copy, as Homebrew or apt would leave one, and a brew that only says what it was asked.
mkdir -p "$HOME" "$work/other" "$work/brewed"
other() { printf '#!/bin/sh\necho other-copy\n' >"$1"; chmod +x "$1"; }
other "$work/other/shfmt"
other "$work/formula"
# shellcheck disable=SC2016
printf '#!/bin/sh\nif [ "$1" = install ]; then echo "$@" >>"%s/brew.log"; cp "%s/formula" "%s/brewed/shfmt"; fi\n' "$work" "$work" "$work" >"$work/other/brew"
chmod +x "$work/other/brew"
base_path="$work/other:/usr/bin:/bin:/usr/sbin:/sbin"
failed() { echo "FAIL: $1" >&2; exit 1; }
config="$work/config/mise"
use() { sed "s/^shfmt = .*/shfmt = \"$1\"/" "$repo/.github/ci/pins-fixture/config.toml" >"$config/config.toml"; }

# One dot install of the [Test] group, in a new process. $1 runs just before it.
install() {
  # shellcheck disable=SC2016
  PATH="$base_path" bash -c '
    set -euo pipefail
    DOTFILES_ROOT=$1
    source "$DOTFILES_ROOT/scripts/lib/common.sh"; source "$DOTFILES_ROOT/scripts/platform.sh"
    source "$DOTFILES_ROOT/scripts/lib/temp.sh"; source "$DOTFILES_ROOT/scripts/discover.sh"
    source "$DOTFILES_ROOT/scripts/lib/packages.sh"; pkg_load
    eval "$2"
    install_group Test; pins_tidy
  ' _ "$work" "${1:-:}" >"$work/log" 2>&1 || { cat "$work/log"; failed "dot install stopped"; }
}
# What a new shell runs as shfmt.
# shellcheck disable=SC2016
now() { env -i HOME="$HOME" PATH="$base_path" "${1:-sh}" -c '. "$1/config/shell/profile.sh"; . "$1/config/shell/path.sh"; shfmt --version' _ "$work"; }
expect() {
  [[ "$(now)" == "$1" ]] || { cat "$work/log"; failed "$2: shfmt is $(now), not $1"; }
  echo "ok: $2"
}
said() { grep -Fq "$1" "$work/log" || { cat "$work/log"; failed "dot install did not say: $1"; }; }
offline='export https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9'
broken() { sed -E 's/^checksum = "sha256:..../checksum = "sha256:0000/' "$repo/.github/ci/pins-fixture/mise.lock" >"$config/mise.lock"; }
whole() { cp "$repo/.github/ci/pins-fixture/mise.lock" "$config/mise.lock"; }

install "$offline"
said 'Could not install shfmt 3.12.0; still using'
expect other-copy 'no network on a first run keeps the other copy'
install "mise_builds=\$(sed 's/ [0-9a-f]\\{4\\}/ 0000/' <<<\"\$mise_builds\")"
said 'wrong checksum'
expect other-copy 'a bad mise download is not used'
broken
install
expect other-copy 'a bad tool download is not used'
whole
install
said 'installed shfmt 3.12.0'
expect v3.12.0 'the pinned version is first on PATH'
for shell in bash zsh dash; do
  ! command -v "$shell" >/dev/null || [[ "$(now "$shell")" == v3.12.0 ]] || failed "$shell does not find the pinned shfmt"
done
list() { PATH="$base_path" bash "$work/bin/dot" list; }
list | grep -E 'shfmt .*3\.12\.0, pinned$' || { list; failed 'dot list does not show the pin'; }

install "$offline"
expect v3.12.0 'a second run needs no network'
use 3.15.0
install "$offline"
said 'Could not install shfmt 3.15.0; still using'
expect v3.12.0 'no network keeps the version that was there'
list | grep -E 'shfmt .*3\.12\.0, not the pinned 3\.15\.0; run dot install$' || { list; failed 'dot list does not show the difference'; }
broken
install
expect v3.12.0 'a bad download keeps the version that was there'
whole
install 'pin_check_shfmt() { false; }'
said 'does not start on this system'
expect v3.12.0 'a version that cannot start here keeps the one that was there'
install
expect v3.15.0 'a new version replaces the old one'
use 3.12.0
install
expect v3.12.0 'going back to an older version works'

# Taken off the list: the other copy is used again, and with no other copy the link stays.
printf '[Test]\n' >"$work/packages.txt"
rm "$work/other/shfmt"
install
expect v3.12.0 'the last copy is never dropped'
other "$work/other/shfmt"
install
expect other-copy 'taking the pin out brings the other copy back'

# No copy at all and a version that cannot run here: Homebrew's formula is installed.
printf '[Test]\nshfmt shfmt mise:shfmt mise:shfmt\n' >"$work/packages.txt"
rm "$work/other/shfmt"
base_path="$base_path:$work/brewed"
install 'pin_check_shfmt() { false; }'
said "installing Homebrew's instead"
[[ "$(cat "$work/brew.log")" == 'install shfmt' ]] || failed 'Homebrew was not asked for shfmt'
expect other-copy 'with no copy here, Homebrew installs one'
echo 'Pinned tools install, switch and fail safely.'
