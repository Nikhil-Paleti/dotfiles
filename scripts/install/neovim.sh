# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
install_group Neovim
# The same check the pinned version passed, for the copy in use if that one could not be installed.
pin_check_neovim nvim ||
  die "Neovim at $(command -v nvim) is not 0.11.2+ with LuaJIT, or cannot start headless." \
    'Upgrade it with the package manager that installed it (Homebrew: brew upgrade neovim), then rerun.' \
    'The Neovim config was not replaced.'
