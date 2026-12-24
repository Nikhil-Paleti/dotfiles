#!/usr/bin/env bash
# dot install (or dot update, the same command): update this repo, install what packages.txt
# lists that is missing here, upgrade what is there, and apply the repo Neovim, Atuin and shell
# configs. Safe to rerun.
# Usage: dot install [tool...] [--verbose]
#   tool...         only these tools and the tools they need (needs: in packages.txt)
#   -v, --verbose   show every command's output (or DOTFILES_VERBOSE=1)
# Run as a normal user; system setup may request sudo. On a terminal it offers, y/N, to make zsh
# your login shell (chsh); nothing else changes it. It also offers, y/N, to install Docker
# (scripts/install/docker.sh).
# install.sh only links the dot command; this file does the rest.
set -euo pipefail
DOTFILES_ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
readonly DOTFILES_ROOT
usage() { echo 'Usage: dot install [tool...] [--verbose]  (dot install --help)' >&2; exit 2; }
dotfiles_args=() dotfiles_tools=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    -v|--verbose) DOTFILES_VERBOSE=1; dotfiles_args+=("$1") ;;
    -*) usage ;;
    *) dotfiles_tools+=("$1"); dotfiles_args+=("$1") ;;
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
# dot install TOOL: that tool and what it needs. Checked after the pull, which may add it.
if [[ ${#dotfiles_tools[@]} -gt 0 ]]; then
  for tool in "${dotfiles_tools[@]}"; do
    pkg_find "$tool" ||
      die "$tool is not in packages.txt; dot list shows what is." "To install a new tool and add it to the list: dot add $tool"
    if [[ "$(pkg_route "$pkg_i")" == - ]]; then
      die "packages.txt has no way to install $tool on $( [[ "$os" == Darwin ]] && echo macOS || echo Linux)."
    elif ! pkg_here "$pkg_i"; then
      die "$tool is for ${pkg_shell[pkg_i]} only, and your shell is $login_shell."
    fi
  done
  pkg_select "${dotfiles_tools[@]}"
fi
source "$DOTFILES_ROOT/scripts/lib/temp.sh"
source "$DOTFILES_ROOT/scripts/install/prerequisites.sh"
source "$DOTFILES_ROOT/scripts/install/homebrew.sh"
export HOMEBREW_NO_AUTO_UPDATE=1 HOMEBREW_NO_INSTALL_UPGRADE=1
source "$DOTFILES_ROOT/scripts/update.sh"
# Each install_group installs the missing tools in one [group] of packages.txt, only those
# this run picked; a group with none of them prints nothing.
install_group 'Core tools'
! pkg_wants neovim || source "$DOTFILES_ROOT/scripts/install/neovim.sh"
install_group 'Search tools'
install_group 'Python and Node'
! pkg_wants rust || source "$DOTFILES_ROOT/scripts/install/rust.sh"
! pkg_wants scout || source "$DOTFILES_ROOT/scripts/install/scout.sh"
! pkg_wants rift || source "$DOTFILES_ROOT/scripts/install/rift.sh"
install_group 'Formatters and linters'
# Every other group, such as [Added tools] from dot add, in file order, skipping empty ones.
for group in "${pkg_groups[@]}"; do
  case "$group" in
    'Core tools'|Neovim|'Search tools'|'Python and Node'|Rust|scout|rift|'Formatters and linters'|'Shell tools'|'zsh plugins'|Containers) ;;
    *) ! pkg_group_here "$group" || install_group "$group" ;;
  esac
done
source "$DOTFILES_ROOT/scripts/install/shell.sh"
source "$DOTFILES_ROOT/scripts/install/dot.sh"
source "$DOTFILES_ROOT/scripts/install/startup.sh"
! pkg_wants zsh || source "$DOTFILES_ROOT/scripts/install/login-shell.sh"
if pkg_wants docker && pkg_here "$pkg_i"; then source "$DOTFILES_ROOT/scripts/install/docker.sh"; fi
# Commands no longer pinned go back to the other copy here, before Neovim runs below.
pins_tidy
! pkg_wants neovim || source "$DOTFILES_ROOT/scripts/install/lazyvim.sh"

dotfiles_record_install "$(pkg_selected)"
if [[ "$pkg_all" == true ]]; then
  printf '\nDone in %ss (dotfiles %s).\n' "$SECONDS" "$(dotfiles_version)"
else
  printf '\nDone in %ss: %s (dotfiles %s).\n' "$SECONDS" "$(pkg_selected)" "$(dotfiles_version)"
fi
if [[ ${#dotfiles_rc_changes[@]} -gt 0 ]]; then
  changed=$(printf '%s\n' "${dotfiles_rc_changes[@]}" | sort -u | while read -r f; do short_path "$f"; printf ' '; done)
  echo "Updated ${changed% } to load config/shell from this repo. Open a new terminal to load it."
fi
# shellcheck disable=SC2016 # prints the command for the user to run
[[ "$brew_new" != true ]] || printf 'Or load Homebrew in this one: eval "$("%s" shellenv)"\n' "$(command -v brew)"
