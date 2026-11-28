# Homebrew on PATH (and HOMEBREW_PREFIX set) for login shells. dot install adds one line that
# sources this file to the login profile (~/.zprofile for zsh, ~/.bash_profile or ~/.profile
# for bash); init.bash and init.zsh source it too. Plain sh: some Linux desktops read
# ~/.profile with /bin/sh.
for _dotfiles_brew in /opt/homebrew/bin/brew /usr/local/bin/brew /home/linuxbrew/.linuxbrew/bin/brew; do
  if [ -x "$_dotfiles_brew" ]; then
    eval "$("$_dotfiles_brew" shellenv)"
    break
  fi
done
unset _dotfiles_brew
