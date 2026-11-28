# Shell extras: Atuin (history), Starship (prompt), zoxide (z and zi), and suggestions plus
# syntax highlighting (ble.sh for bash, zsh plugins for zsh), and the repo's Atuin and Starship
# configs. They load in new shells from config/shell/init.bash or init.zsh, each only if it is
# installed; the startup files only source that (scripts/install/startup.sh).
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
install_group 'Shell tools'

# Record AI agents' shell commands, tagged and hidden from your own history search (see them with
# atuin search --author '$all-agent'). Needs Atuin 18.25+; an older non-Homebrew atuin is left alone.
if pkg_wants atuin; then
  step 'Atuin agent history'
  if [[ "$(atuin setup --help 2>/dev/null)" != *--agent-history* ]]; then
    skip "$(atuin --version) at $(command -v atuin) is older than 18.25"
  else
    agents=()
    for agent in claude:claude-code codex:codex; do
      have "${agent%%:*}" || continue
      run atuin setup --only --agent-history --agents "${agent#*:}" </dev/null
      agents+=("${agent#*:}")
    done
    if [[ ${#agents[@]} -gt 0 ]]; then ok "${agents[*]}"; else skip 'no Claude Code or Codex'; fi
  fi
fi

# bash only. Not in Homebrew; its author recommends the nightly build.
blesh_dir="${XDG_DATA_HOME:-$HOME/.local/share}/blesh"
if pkg_wants ble.sh; then
  step ble.sh
  if [[ "$login_shell" != bash ]]; then
    skip "shell is $login_shell"
  elif [[ -f "$blesh_dir/ble.sh" ]]; then
    run bash "$blesh_dir/ble.sh" --update </dev/null
    blesh_version=$(bash "$blesh_dir/ble.sh" --version | head -n 1)
    ok "${blesh_version##* }"
  else
    curl -fsSL https://github.com/akinomyoga/ble.sh/releases/download/nightly/ble-nightly.tar.xz \
      -o "$_dotfiles_download_dir/ble-nightly.tar.xz"
    tar -xJf "$_dotfiles_download_dir/ble-nightly.tar.xz" -C "$_dotfiles_download_dir"
    run bash "$_dotfiles_download_dir/ble-nightly/ble.sh" --install "$(dirname "$blesh_dir")"
    ok installed
  fi
fi

# zsh only: the zsh counterparts of ble.sh, [zsh plugins] in packages.txt.
shell_zsh_plugins=false
if pkg_wants zsh-autosuggestions || pkg_wants zsh-syntax-highlighting; then shell_zsh_plugins=true; fi
if [[ "$shell_zsh_plugins" != true ]]; then
  : # not part of this run
elif [[ "$login_shell" != zsh ]]; then
  step 'zsh plugins'
  skip "shell is $login_shell"
else
  install_group 'zsh plugins'
  # compinit asks "Ignore insecure directories?" in every new shell when other users can write
  # to a completion folder, and Homebrew's share folder often allows that.
  chmod -R go-w "$(brew --prefix)/share"
fi

# The repo's Atuin and Starship configs replace the installed ones.
if pkg_wants atuin || pkg_wants starship; then
  step 'Shell config'
  if pkg_wants atuin; then
    atuin_config_dir="${ATUIN_CONFIG_DIR:-$HOME/.atuin}"
    mkdir -p "$atuin_config_dir"
    cp "$DOTFILES_ROOT/config/atuin/config.toml" "$atuin_config_dir/config.toml"
  fi
  if pkg_wants starship; then
    starship_config="${STARSHIP_CONFIG:-${XDG_CONFIG_HOME:-$HOME/.config}/starship.toml}"
    mkdir -p "$(dirname "$starship_config")"
    cp "$DOTFILES_ROOT/config/starship/starship.toml" "$starship_config"
  fi
  ok
fi
