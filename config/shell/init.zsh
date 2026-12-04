# zsh setup from the dotfiles repo. dot install adds one line to ~/.zshrc that sources this
# file; edit it here, not in ~/.zshrc. Each tool loads only if it is installed, and is skipped
# if your own ~/.zshrc lines already loaded it.
_dotfiles_shell=${${(%):-%x}:A:h}
. "$_dotfiles_shell/profile.sh"
. "$_dotfiles_shell/path.sh"
unset _dotfiles_shell

if (( $+commands[nvim] )) && [[ -z ${EDITOR-} ]]; then export EDITOR=nvim VISUAL=nvim; fi

# Completion, suggestions, Atuin (which feeds them), Starship, zoxide (after compinit), and
# syntax highlighting last, as its docs require.
# Homebrew's completions first: brew shellenv (profile.sh) adds them only when it sets PATH itself,
# so a zsh started from a shell that already has Homebrew (a tmux pane, zsh typed in bash) misses
# them. On Ubuntu, env.zsh stops the system's compinit, which would run before this.
_dotfiles_fn=${HOMEBREW_PREFIX:+$HOMEBREW_PREFIX/share/zsh/site-functions}
if [[ -n $_dotfiles_fn && -d $_dotfiles_fn ]] && (( ! ${fpath[(Ie)$_dotfiles_fn]} )); then
  fpath=("$_dotfiles_fn" $fpath)
fi
unset _dotfiles_fn
if (( ! $+functions[compdef] )); then autoload -Uz compinit && compinit; fi
zstyle -s ':completion:*' menu _dotfiles_menu || zstyle ':completion:*' menu select
unset _dotfiles_menu
if (( ! $+functions[_zsh_autosuggest_start] )) &&
  [[ -r "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]]; then
  source "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"
fi
if (( $+commands[atuin] && ! $+functions[_atuin_precmd] )); then eval "$(atuin init zsh)"; fi
if (( $+commands[starship] && ! $+functions[prompt_starship_precmd] )); then eval "$(starship init zsh)"; fi
if (( $+commands[zoxide] && ! $+functions[__zoxide_z] )); then eval "$(zoxide init zsh)"; fi
if (( ! $+functions[_zsh_highlight] )) &&
  [[ -r "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]]; then
  source "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"
fi
