# Homebrew on PATH (and HOMEBREW_PREFIX set) for login shells, with the pinned tools' folder
# (scripts/lib/pins.sh) ahead of it. dot install adds one line that sources this file to the login
# profile (~/.zprofile for zsh, ~/.bash_profile or ~/.profile for bash); init.bash and init.zsh
# source it too. Plain sh: some Linux desktops read ~/.profile with /bin/sh.

# brew shellenv puts Homebrew first again unless it already is, so the pinned folder comes off PATH
# before it runs and goes back in front after.
_dotfiles_pins="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/bin"
case ":$PATH:" in *":$_dotfiles_pins:"*)
  _dotfiles_rest=":$PATH:"
  _dotfiles_rest="${_dotfiles_rest%%":$_dotfiles_pins:"*}:${_dotfiles_rest#*":$_dotfiles_pins:"}"
  _dotfiles_rest="${_dotfiles_rest#:}"
  export PATH="${_dotfiles_rest%:}"
  unset _dotfiles_rest ;;
esac
for _dotfiles_brew in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
  if [ -x "$_dotfiles_brew" ]; then
    eval "$("$_dotfiles_brew" shellenv)"
    break
  fi
done
[ ! -d "$_dotfiles_pins" ] || export PATH="$_dotfiles_pins:$PATH"
unset _dotfiles_brew _dotfiles_pins
