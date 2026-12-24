# Find tools that are installed but not loaded in this shell, without touching startup files.
load_brew
# Pinned tools come first, as in a new shell (config/shell/profile.sh).
source "$DOTFILES_ROOT/scripts/lib/pins.sh"
pins_path
# Reuse tools Mason already installed instead of installing second copies.
mason_bin="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin"
[[ ! -d "$mason_bin" ]] || export PATH="$PATH:$mason_bin"
