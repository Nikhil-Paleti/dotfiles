# Shell extras: Atuin (history), Starship (prompt), zoxide (z and zi), and suggestions plus
# syntax highlighting (ble.sh for bash, zsh plugins for zsh). Startup lines are added once, each
# only when its tool is part of this run (dot install TOOL sets up just that tool's lines).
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

# Startup lines in the order the tools need, whichever of them this run adds: each goes above
# the lines that must come after it, so a tool set up later still lands in the right place.
shell_any=false
for tool in neovim atuin starship zoxide ble.sh; do ! pkg_wants "$tool" || shell_any=true; done
[[ "$shell_zsh_plugins" != true ]] || shell_any=true
if [[ "$shell_any" == true ]]; then
  step 'Shell config'
  # The repo's Atuin and Starship configs replace the installed ones.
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
  editor_pattern='^[[:space:]]*(export[[:space:]]+)?EDITOR='
  # Single quotes: written literally, expanded when the shell starts.
  # shellcheck disable=SC2016
  case "$login_shell" in
    bash)
      # ble.sh, then Atuin (which hooks into it), Starship, zoxide (its docs want it near the
      # end), then ble-attach last.
      ! pkg_wants neovim || rc_add_before "$shell_rc" "$editor_pattern" 'export EDITOR=nvim VISUAL=nvim' 'ble-attach'
      ! pkg_wants ble.sh || rc_add_before "$shell_rc" 'blesh/ble\.sh' \
        '[[ $- == *i* && -f "${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh" ]] && source -- "${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh" --attach=none' \
        'atuin init bash|starship init bash|zoxide init|ble-attach'
      ! pkg_wants atuin || rc_add_before "$shell_rc" 'atuin init bash' 'eval "$(atuin init bash)"' 'starship init bash|zoxide init|ble-attach'
      ! pkg_wants starship || rc_add_before "$shell_rc" 'starship init bash' 'eval "$(starship init bash)"' 'zoxide init|ble-attach'
      ! pkg_wants zoxide || rc_add_before "$shell_rc" 'zoxide init' 'eval "$(zoxide init bash)"' 'ble-attach'
      ! pkg_wants ble.sh || rc_add "$shell_rc" 'ble-attach' '[[ ! ${BLE_VERSION-} ]] || ble-attach'
      ;;
    zsh)
      # Completion, suggestions, Atuin (which feeds them), Starship, zoxide (after compinit),
      # and syntax highlighting last, as its docs require.
      shell_last='zsh-syntax-highlighting\.zsh'
      ! pkg_wants neovim || rc_add_before "$shell_rc" "$editor_pattern" 'export EDITOR=nvim VISUAL=nvim' "$shell_last"
      if [[ "$shell_zsh_plugins" == true ]] || pkg_wants atuin || pkg_wants starship || pkg_wants zoxide; then
        rc_add_before "$shell_rc" 'compinit' 'autoload -Uz compinit && compinit' \
          "zsh-autosuggestions\\.zsh|atuin init zsh|starship init zsh|zoxide init|$shell_last"
        rc_add_before "$shell_rc" 'menu select' "zstyle ':completion:*' menu select" \
          "zsh-autosuggestions\\.zsh|atuin init zsh|starship init zsh|zoxide init|$shell_last"
      fi
      ! pkg_wants zsh-autosuggestions || rc_add_before "$shell_rc" 'zsh-autosuggestions\.zsh' \
        '[[ -r "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && source "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"' \
        "atuin init zsh|starship init zsh|zoxide init|$shell_last"
      ! pkg_wants atuin || rc_add_before "$shell_rc" 'atuin init zsh' 'eval "$(atuin init zsh)"' "starship init zsh|zoxide init|$shell_last"
      ! pkg_wants starship || rc_add_before "$shell_rc" 'starship init zsh' 'eval "$(starship init zsh)"' "zoxide init|$shell_last"
      ! pkg_wants zoxide || rc_add_before "$shell_rc" 'zoxide init' 'eval "$(zoxide init zsh)"' "$shell_last"
      ! pkg_wants zsh-syntax-highlighting || rc_add "$shell_rc" "$shell_last" \
        '[[ -r "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && source "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"'
      ;;
  esac
  ok
fi
