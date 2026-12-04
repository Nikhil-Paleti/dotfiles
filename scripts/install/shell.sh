# Shell extras: Atuin (history), Starship (prompt), zoxide (z and zi), suggestions plus syntax
# highlighting for zsh (zsh plugins; bash keeps its own readline), and the repo's Atuin and
# Starship configs. They load in new shells from config/shell/init.bash or init.zsh, each only if
# it is installed; the startup files only source that (scripts/install/startup.sh).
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

# zsh only: suggestions and syntax highlighting, [zsh plugins] in packages.txt.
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
