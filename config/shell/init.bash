# bash setup from the dotfiles repo. dot install adds one line to ~/.bashrc that sources this
# file; edit it here, not in ~/.bashrc. Each tool loads only if it is installed, and is skipped
# if your own ~/.bashrc lines already loaded it.
# shellcheck shell=bash disable=SC1091 # the sourced files are next to this one
_dotfiles_shell=${BASH_SOURCE[0]%/*}
. "$_dotfiles_shell/profile.sh"
. "$_dotfiles_shell/path.sh"
unset _dotfiles_shell

if command -v nvim >/dev/null 2>&1 && [[ -z ${EDITOR-} ]]; then export EDITOR=nvim VISUAL=nvim; fi

# ble.sh first (suggestions, highlighting); it attaches at the very end, as its docs ask.
_dotfiles_blesh="${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh"
if [[ $- == *i* && ! ${BLE_VERSION-} && -f "$_dotfiles_blesh" ]]; then
  # shellcheck source=/dev/null
  source -- "$_dotfiles_blesh" --attach=none && _dotfiles_ble_attach=1
fi
unset _dotfiles_blesh

# Atuin (which hooks into ble.sh), then Starship, then zoxide (its docs want it near the end).
if command -v atuin >/dev/null 2>&1 && ! declare -F __atuin_precmd >/dev/null; then
  eval "$(atuin init bash)"
fi
if command -v starship >/dev/null 2>&1 && ! declare -F starship_precmd >/dev/null; then
  eval "$(starship init bash)"
fi
if command -v zoxide >/dev/null 2>&1 && ! declare -F __zoxide_z >/dev/null; then
  eval "$(zoxide init bash)"
fi

if [[ ${_dotfiles_ble_attach-} ]]; then
  unset _dotfiles_ble_attach
  ble-attach
fi
