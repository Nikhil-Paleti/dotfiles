# Read by every zsh, first (dot install adds one line to ~/.zshenv that sources this file). Keep
# it to settings that must come before the system's own zsh files; the rest is in init.zsh.

# Ubuntu's /etc/zsh/zshrc runs compinit before ~/.zshrc, so in a shell that isn't a login shell it
# would miss Homebrew's completions (profile.sh adds them to fpath) and init.zsh would not run it
# again. This skips Ubuntu's, and init.zsh runs compinit once, with them. Other systems ignore it.
skip_global_compinit=1
