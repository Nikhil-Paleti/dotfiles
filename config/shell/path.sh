# PATH for new shells, after Homebrew (profile.sh): Mason's tools at the end, so ones Homebrew
# also has come from Homebrew; then cargo's bin (cargo install, scout) and ~/.local/bin (the dot
# command) at the front. A folder already on PATH stays where it is. Sourced by init.bash and
# init.zsh; plain sh.
case ":$PATH:" in *":${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin:"*) ;; *) export PATH="$PATH:${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin" ;; esac
case ":$PATH:" in *":${CARGO_HOME:-$HOME/.cargo}/bin:"*) ;; *) export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH" ;; esac
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac
