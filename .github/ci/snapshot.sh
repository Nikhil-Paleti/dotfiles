#!/usr/bin/env bash
# Copy the files install.sh and dot install write (shell startup files and tool configs) into $1,
# so CI can compare the first and second runs.
set -euo pipefail
dest="$1"
mkdir -p "$dest"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
for file in .bashrc .profile .bash_profile .bash_login .zshrc .zprofile .zshenv; do
  [[ ! -f "$HOME/$file" ]] || cp "$HOME/$file" "$dest/${file#.}"
done
cp "${ATUIN_CONFIG_DIR:-$HOME/.atuin}/config.toml" "$dest/atuin.toml"
cp "${STARSHIP_CONFIG:-$config_home/starship.toml}" "$dest/starship.toml"
cp -R "$config_home/nvim" "$dest/nvim"
# A rerun that changes nothing backs nothing up.
ls -A "${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/backups" >"$dest/backups.txt" 2>/dev/null || true
ls -A "$dest"
