#!/usr/bin/env bash
# Links the dot command into ~/.local/bin and adds one line to ~/.bashrc or ~/.zshrc (and the
# login profile) that loads config/shell from this repo, which puts that folder on PATH. Nothing
# else: no packages, no configs. Then run dot install, which installs every tool in packages.txt
# and applies the configs (scripts/setup.sh).
# Usage: bash install.sh
set -euo pipefail
DOTFILES_ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly DOTFILES_ROOT
# A dot update from before this split pulls this version and then runs this file: carry on
# with the full setup, as that dot update meant to.
[[ "${DOTFILES_PULLED:-0}" != 1 ]] || exec bash "$DOTFILES_ROOT/scripts/setup.sh" "$@"
case "${1:-}" in
  '') ;;
  -h|--help) sed -n '2,6p' "$DOTFILES_ROOT/install.sh"; exit 0 ;;
  *) echo 'Usage: bash install.sh  (then dot install)' >&2; exit 2 ;;
esac
source "$DOTFILES_ROOT/scripts/lib/common.sh"
source "$DOTFILES_ROOT/scripts/platform.sh"
source "$DOTFILES_ROOT/scripts/lib/temp.sh"
source "$DOTFILES_ROOT/scripts/install/dot.sh"
source "$DOTFILES_ROOT/scripts/install/startup.sh"

printf '\nNext, install the tools and configs: %s update\n' "$(short_path "$DOTFILES_ROOT/bin/dot")"
[[ ${#dotfiles_rc_changes[@]} -eq 0 ]] ||
  echo "Updated $(for f in "${dotfiles_rc_changes[@]}"; do printf '%s ' "$(short_path "$f")"; done)to load config/shell; in a new terminal, plain dot works."
