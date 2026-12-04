# bash setup from the dotfiles repo. dot install adds one line to ~/.bashrc that sources this
# file; edit it here, not in ~/.bashrc. Each tool loads only if it is installed, and is skipped
# if your own ~/.bashrc lines already loaded it.
# shellcheck shell=bash disable=SC1091 # the sourced files are next to this one
_dotfiles_shell=${BASH_SOURCE[0]%/*}
. "$_dotfiles_shell/profile.sh"
. "$_dotfiles_shell/path.sh"
unset _dotfiles_shell

if command -v nvim >/dev/null 2>&1 && [[ -z ${EDITOR-} ]]; then export EDITOR=nvim VISUAL=nvim; fi

# The command line is bash's own readline. ble.sh (suggestions and highlighting as you type) is
# no longer loaded: it ran in bash on every key and made typing lag.

# Atuin, then Starship, then zoxide (its docs want it near the end). Atuin loads its own copy of
# bash-preexec for its command hooks, and Starship then uses the same hooks.
if command -v atuin >/dev/null 2>&1 && ! declare -F __atuin_precmd >/dev/null; then
  eval "$(atuin init bash)"
fi
if command -v starship >/dev/null 2>&1 && ! declare -F starship_precmd >/dev/null; then
  eval "$(starship init bash)"
fi
if command -v zoxide >/dev/null 2>&1 && ! declare -F __zoxide_z >/dev/null; then
  eval "$(zoxide init bash)"
fi
