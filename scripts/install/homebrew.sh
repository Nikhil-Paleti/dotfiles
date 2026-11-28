# Homebrew as the current user (its installer may prompt). Future shells load it through
# config/shell/profile.sh (scripts/install/startup.sh adds the line that sources it).
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step Homebrew
brew_new=false
if ! have brew; then
  curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh -o "$_dotfiles_download_dir/homebrew.sh"
  run_live /bin/bash "$_dotfiles_download_dir/homebrew.sh"
  load_brew
  brew_new=true
fi
have brew || die 'Homebrew unavailable after installation.'
if [[ "$brew_new" == true ]]; then ok installed; else ok; fi
