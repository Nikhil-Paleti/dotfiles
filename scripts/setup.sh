#!/usr/bin/env bash
# dot update: update this repo, install and upgrade the tools in packages.txt, and apply the
# repo Neovim, Atuin, shell and keyboard configs. Rerun it to update everything.
# Usage: dot update [--verbose]   show every command's output (or DOTFILES_VERBOSE=1)
# Run as a normal user; system setup may request sudo. Your default shell is unchanged.
# install.sh only links the dot command; this file does the rest.
set -euo pipefail
DOTFILES_ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly DOTFILES_ROOT
usage() { echo 'Usage: dot update [--verbose]  (dot update --help)' >&2; exit 2; }
dotfiles_args=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -v|--verbose) DOTFILES_VERBOSE=1; dotfiles_args+=("$1") ;;
    *) usage ;;
  esac
  shift
done
# Modules share this process (PATH changes, temp cleanup); run this file, not them.
source "$DOTFILES_ROOT/scripts/lib/common.sh"
source "$DOTFILES_ROOT/scripts/platform.sh"
source "$DOTFILES_ROOT/scripts/version.sh"
source "$DOTFILES_ROOT/scripts/pull.sh"
source "$DOTFILES_ROOT/scripts/discover.sh"
source "$DOTFILES_ROOT/scripts/lib/packages.sh"
pkg_load
source "$DOTFILES_ROOT/scripts/lib/temp.sh"
source "$DOTFILES_ROOT/scripts/install/prerequisites.sh"
source "$DOTFILES_ROOT/scripts/install/homebrew.sh"
source "$DOTFILES_ROOT/scripts/install/mason-path.sh"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_UPGRADE=1
source "$DOTFILES_ROOT/scripts/update.sh"
# Each install_group installs the missing tools in one [group] of packages.txt.
install_group 'Core tools'
source "$DOTFILES_ROOT/scripts/install/neovim.sh"
install_group 'Search tools'
install_group 'Python and Node'
source "$DOTFILES_ROOT/scripts/install/rust.sh"
source "$DOTFILES_ROOT/scripts/install/scout.sh"
install_group 'Formatters and linters'
# Every other group, such as [Added tools] from dot add, in file order, skipping empty ones.
for group in "${pkg_groups[@]}"; do
  case "$group" in
    'Core tools'|Neovim|'Search tools'|'Python and Node'|Rust|scout|'Formatters and linters'|'Shell tools'|'zsh plugins') ;;
    *) ! pkg_group_here "$group" || install_group "$group" ;;
  esac
done
source "$DOTFILES_ROOT/scripts/install/shell.sh"
source "$DOTFILES_ROOT/scripts/install/dot.sh"
source "$DOTFILES_ROOT/scripts/install/keyboard.sh"
source "$DOTFILES_ROOT/scripts/install/lazyvim.sh"

dotfiles_record_install
printf '\nDone in %ss (dotfiles %s).\n' "$SECONDS" "$(dotfiles_version)"
if [[ ${#dotfiles_rc_changes[@]} -gt 0 ]]; then
  changed=$(printf '%s\n' "${dotfiles_rc_changes[@]}" | sort -u | while read -r f; do short_path "$f"; printf ' '; done)
  echo "Added startup lines to ${changed% }. Open a new terminal to load them."
fi
# shellcheck disable=SC2016 # prints the command for the user to run
[[ "$brew_new" != true ]] || printf 'Or load Homebrew in this one: eval "$("%s" shellenv)"\n' "$(command -v brew)"
