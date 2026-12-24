#!/usr/bin/env bash
# CI checks of dot upgrade with the real Neovim releases, in a throwaway home and a copy of this
# repo: it moves an old pin to the newest version, writes a lock file every system can install
# from, and a failed upgrade changes nothing.
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp -R "$repo/scripts" "$repo/config" "$repo/bin" "$repo/packages.txt" "$work/"
export HOME="$work/home" SHELL=/bin/zsh
unset XDG_DATA_HOME XDG_STATE_HOME XDG_CONFIG_HOME XDG_CACHE_HOME ZDOTDIR
mkdir -p "$HOME"
failed() { echo "FAIL: $1" >&2; exit 1; }
config="$work/config/mise"
old=0.12.2
start() { cp "$repo/config/mise/mise.lock" "$config/"; sed "s/^neovim = \"[0-9].*/neovim = \"$old\"/" "$repo/config/mise/config.toml" >"$config/config.toml"; cp -R "$config" "$work/before"; }
unchanged() { diff -r "$work/before" "$config" || failed "$1 changed config/mise"; echo "ok: $1 changes nothing"; }
dot() { bash "$work/bin/dot" "$@"; }
start

if https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 dot upgrade; then failed 'dot upgrade worked with no network'; fi
unchanged 'no network'
if dot upgrade jj; then failed 'dot upgrade took a tool that is not pinned'; fi
if dot upgrade no-such-tool; then failed 'dot upgrade took a tool that is not listed'; fi
unchanged 'a tool that is not pinned'
# A new version that doesn't start here.
out=$(bash -c 'set -euo pipefail; DOTFILES_ROOT=$1; source "$1/scripts/dot/upgrade.sh"
  eval "$(declare -f dot_pkg_setup | sed "1s/dot_pkg_setup/real_setup/")"
  dot_pkg_setup() { real_setup; pin_check_neovim() { false; }; }
  dot_upgrade neovim' _ "$work" 2>&1) && failed 'dot upgrade took a version that does not start'
printf '%s\n' "$out"
[[ "$out" == *"does not work here; still $old"* ]] || failed 'dot upgrade did not reach the start check'
unchanged 'a version that does not start'
[[ ! -e "$HOME/.local/share/dotfiles/bin/nvim" ]] || failed 'the link was switched to a version that does not start'
# Again with no network, with mise there but nothing it fetched.
rm -rf "$HOME/.cache" "$HOME/.local/share/dotfiles/tools" "$HOME/.local/share/dotfiles/state"
if https_proxy=http://127.0.0.1:9 HTTPS_PROXY=http://127.0.0.1:9 dot upgrade; then failed 'dot upgrade worked with no network'; fi
unchanged 'no network, with mise installed'

dot upgrade neovim
new=$(sed -n 's/^neovim = "\([0-9].*\)"$/\1/p' "$config/config.toml")
[[ "$new" != "$old" ]] || failed 'dot upgrade did not change the version'
nvim="$HOME/.local/share/dotfiles/bin/nvim"
[[ "$("$nvim" --version | head -n 1)" == "NVIM v$new" ]] || failed "nvim is not $new"
cat "$config/config.toml" "$config/mise.lock"
diff <(sed "s/\"$old\"/\"$new\"/" "$work/before/config.toml") "$config/config.toml" || failed 'more than the version changed in config.toml'
for platform in linux-x64 linux-arm64 macos-x64 macos-arm64; do
  entry=$(grep -A4 "platforms.$platform\"" "$config/mise.lock")
  [[ "$entry" == *"/v$new/"* && "$entry" == *'checksum = "sha256:'* ]] || failed "mise.lock has no $new with a checksum for $platform"
done
! grep -q "$old" "$config/mise.lock" || failed "mise.lock still has $old"
echo "ok: neovim $old to $new, locked for every system"

rm -rf "$work/before"; cp -R "$config" "$work/before"
dot upgrade
unchanged 'a second dot upgrade'
