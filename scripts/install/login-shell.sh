# Login shell: offer to make zsh the shell new terminals open. Only on a terminal, only with your
# y, and only by chsh (which may ask for your password). If no /etc/shells line allows that zsh,
# it is added there first, with sudo; the question says so. A no is remembered on this machine
# and not asked again; chsh -s ZSH switches by hand any time.
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step 'Login shell'
login_shell_declined="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/login-shell-declined"
# Your account's login shell now (SHELL keeps the old one until you log in again).
login_shell_now() {
  if [[ "$os" == Darwin ]]; then dscl . -read "/Users/$(id -un)" UserShell 2>/dev/null | awk '{ print $2 }'
  else getent passwd "$(id -un)" 2>/dev/null | cut -d: -f7; fi
}
# A zsh /etc/shells allows: the one on PATH if listed, else another listed zsh that runs.
login_shell_allowed_zsh() {
  local listed
  grep -qxF -- "$1" /etc/shells 2>/dev/null && { printf '%s' "$1"; return; }
  while IFS= read -r listed; do
    if [[ "${listed##*/}" == zsh && -x "$listed" ]]; then printf '%s' "$listed"; return; fi
  done < <(grep -v '^[[:space:]]*#' /etc/shells 2>/dev/null || true)
}
login_shell_current=$(login_shell_now || true)
login_shell_current=${login_shell_current:-$SHELL}
login_shell_zsh=$(command -v zsh || true)
login_shell_add=''
if [[ -n "$login_shell_zsh" ]]; then
  login_shell_allowed=$(login_shell_allowed_zsh "$login_shell_zsh")
  if [[ -n "$login_shell_allowed" ]]; then login_shell_zsh=$login_shell_allowed; else login_shell_add=$login_shell_zsh; fi
fi
if [[ "${login_shell_current##*/}" == zsh ]]; then
  ok "$login_shell_current"
elif [[ -z "$login_shell_zsh" ]]; then
  skip 'zsh is not installed'
elif [[ ! -t 0 || ! -t 1 ]]; then
  skip "not a terminal; to switch: chsh -s $login_shell_zsh"
elif [[ -e "$login_shell_declined" ]]; then
  skip "you said no before; to switch: chsh -s $login_shell_zsh"
else
  _dotfiles_clear
  printf 'Your login shell is %s. Switch it to %s?\n' "$login_shell_current" "$login_shell_zsh"
  [[ -z "$login_shell_add" ]] ||
    printf '%s is not in /etc/shells, the list of allowed login shells, so this adds it there with sudo first.\n' "$login_shell_zsh"
  printf 'chsh may ask for your password. [y/N] '
  login_shell_reply=''
  read -r login_shell_reply || true
  case "$login_shell_reply" in
    y|Y|yes|Yes|YES)
      if [[ -n "$login_shell_add" ]] && ! printf '%s\n' "$login_shell_add" | run_live sudo tee -a /etc/shells >/dev/null; then
        fail "couldn't add $login_shell_add to /etc/shells, so your login shell is still $login_shell_current"
      elif run_live chsh -s "$login_shell_zsh"; then
        ok "now $login_shell_zsh; open a new terminal or log in again to use it"
      else
        fail "chsh failed, so your login shell is still $login_shell_current"
        note "To try again: chsh -s $login_shell_zsh"
      fi ;;
    *)
      mkdir -p "$(dirname "$login_shell_declined")"
      : >"$login_shell_declined"
      skip "kept $login_shell_current; to switch later: chsh -s $login_shell_zsh" ;;
  esac
fi
