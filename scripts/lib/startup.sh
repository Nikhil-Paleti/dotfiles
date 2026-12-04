# Shell startup files. dot's only change to ~/.bashrc or ~/.zshrc, to the login profile, and to
# ~/.zshenv, is one line that sources a file in config/shell (init.bash, init.zsh, profile.sh,
# env.zsh), under the
# comment in startup_marker. Your own lines there are never changed.
#
# Older versions of dot wrote their lines straight into those files. startup_apply takes out
# exactly those: a line older dot wrote under one of its own comments (startup_old_markers),
# that comment, and the blank line older dot put before it; and the Homebrew line older dot
# wrote with no comment (eval "$("…/bin/brew" shellenv)", quoted as only dot wrote it). A
# comment of dot's over a line it doesn't know (you edited it) stays, with a warning. The
# source line goes where the first old line was, so it loads at the same point as before, or at
# the end. A file it changes is backed up first, to ~/.local/state/dotfiles/backups.
# shellcheck disable=SC2016 # the lines below are written literally; they expand in the shell
# shellcheck disable=SC2034,SC2154 # dot_shells comes from scripts/platform.sh; the startup_*
# globals are read by scripts/install/startup.sh and dot doctor
startup_marker='# Shell setup from the dotfiles repo (added by dot install)'
startup_old_markers=(
  '# Added by dotfiles install.sh'
  '# Mason tools on PATH (added by dotfiles install.sh)'
  '# Cargo tools on PATH (added by dotfiles install.sh)'
)
# Every line older dot wrote under those comments, exactly (from the repo's history).
startup_old_lines=(
  'export EDITOR=nvim VISUAL=nvim'
  '[[ $- == *i* && -f "${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh" ]] && source -- "${XDG_DATA_HOME:-$HOME/.local/share}/blesh/ble.sh" --attach=none'
  'eval "$(atuin init bash)"'
  'eval "$(atuin init zsh)"'
  'eval "$(starship init bash)"'
  'eval "$(starship init zsh)"'
  'eval "$(zoxide init bash)"'
  'eval "$(zoxide init zsh)"'
  '[[ ! ${BLE_VERSION-} ]] || ble-attach'
  'autoload -Uz compinit && compinit'
  "zstyle ':completion:*' menu select"
  '[[ -r "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh" ]] && source "$HOMEBREW_PREFIX/share/zsh-autosuggestions/zsh-autosuggestions.zsh"'
  '[[ -r "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh" ]] && source "$HOMEBREW_PREFIX/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"'
  'case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) export PATH="$HOME/.local/bin:$PATH" ;; esac'
  'case ":$PATH:" in *":${CARGO_HOME:-$HOME/.cargo}/bin:"*) ;; *) export PATH="${CARGO_HOME:-$HOME/.cargo}/bin:$PATH" ;; esac'
  'case ":$PATH:" in *":${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin:"*) ;; *) export PATH="$PATH:${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin" ;; esac'
)
# The Homebrew lines older dot wrote with no comment: eval "$("/path/bin/brew" shellenv)", and
# an earlier eval "$(/path/bin/brew shellenv bash)" (or zsh). Homebrew's own suggested line,
# eval "$(/path/bin/brew shellenv)", matches neither, so one you added yourself stays.
startup_old_brew='^eval "\$\("[^"]*/bin/brew" shellenv\)"$|^eval "\$\([^" ]*/bin/brew shellenv (bash|zsh)\)"$'

# startup_files SHELL: that shell's rc file and login profile (as bash and zsh pick them), and
# startup_pairs, every FILE:TARGET dot writes for it (FILE sources config/shell/TARGET); zsh also
# gets ~/.zshenv (env.zsh). dot sets up each shell in dot_shells (scripts/platform.sh).
startup_files() {
  if [[ "$1" == zsh ]]; then
    startup_rc="${ZDOTDIR:-$HOME}/.zshrc" startup_rc_target=init.zsh
    startup_profile="${ZDOTDIR:-$HOME}/.zprofile"
    startup_pairs=("${ZDOTDIR:-$HOME}/.zshenv:env.zsh")
  else
    startup_rc="$HOME/.bashrc" startup_rc_target=init.bash
    startup_profile="$HOME/.profile"
    [[ ! -f "$HOME/.bash_login" ]] || startup_profile="$HOME/.bash_login"
    [[ ! -f "$HOME/.bash_profile" ]] || startup_profile="$HOME/.bash_profile"
    startup_pairs=()
  fi
  startup_pairs+=("$startup_rc:$startup_rc_target" "$startup_profile:profile.sh")
}

# The line that sources config/shell/FILE from this checkout, with $HOME kept as $HOME.
startup_line() {
  local path="$DOTFILES_ROOT/config/shell/$1" quoted
  case "$path" in
    "$HOME"/*)
      quoted=${path#"$HOME"}
      quoted=${quoted//\\/\\\\} quoted=${quoted//\"/\\\"} quoted=${quoted//\$/\\\$} quoted=${quoted//\`/\\\`}
      quoted="\"\$HOME$quoted\"" ;;
    *) quoted="'${path//\'/\'\\\'\'}'" ;;
  esac
  printf 'if [ -r %s ]; then . %s; fi' "$quoted" "$quoted"
}

# startup_apply FILE TARGET: FILE ends up sourcing config/shell/TARGET, with older dot's lines
# taken out. Prints nothing; adds FILE to dotfiles_rc_changes if it changed.
dotfiles_rc_changes=()
startup_apply() {
  local file=$1 line staged="${_dotfiles_download_dir:?}/startup" lists="${_dotfiles_download_dir:?}/startup-lists"
  line=$(startup_line "$2")
  { printf 'M\t%s\n' "${startup_old_markers[@]}"; printf 'L\t%s\n' "${startup_old_lines[@]}"; } >"$lists"
  mkdir -p "$(dirname "$file")"
  [[ -e "$file" ]] || : >"$file"
  MARKER="$startup_marker" LINE="$line" BREW="$startup_old_brew" WARN="$staged.warn" awk '
    FNR == NR { split($0, kv, "\t"); if (kv[1] == "M") marker[substr($0, 3)] = 1; else known[substr($0, 3)] = 1; next }
    { n++; l[n] = $0 }
    END {
      # Blocks to take out: [start, end] line ranges, in order.
      for (i = 1; i <= n; i++) {
        if (l[i] == ENVIRON["MARKER"] && i < n && l[i + 1] ~ /^if \[ -r .*config\/shell\/.*; fi$/) {
          if (l[i + 1] == ENVIRON["LINE"] && !kept) { kept = 1; i++; continue }
          b++; bs[b] = i; be[b] = i + 1; i++
        } else if (l[i] in marker) {
          if (i < n && (l[i + 1] in known)) { b++; bs[b] = i; be[b] = i + 1; i++ }
          else printf "%d\n", i > ENVIRON["WARN"]
        } else if (l[i] ~ ENVIRON["BREW"]) {
          b++; bs[b] = i; be[b] = i
        }
      }
      for (k = 1; k <= b; k++) {
        for (j = bs[k]; j <= be[k]; j++) del[j] = 1
        # The blank line older dot put before each line (or after one at the very top).
        if (bs[k] > 1 && l[bs[k] - 1] == "" && !del[bs[k] - 1]) del[bs[k] - 1] = 1
        else if (bs[k] == 1 && be[k] < n && l[be[k] + 1] == "") del[be[k] + 1] = 1
      }
      at = kept ? 0 : (b ? bs[1] : n + 1)
      out = 0
      for (i = 1; i <= n + 1; i++) {
        if (i == at) {
          if (out && last != "") print ""
          print ENVIRON["MARKER"]; print ENVIRON["LINE"]; out++; last = ENVIRON["LINE"]; gap = 1
        }
        if (i <= n && !del[i]) {
          if (gap && l[i] != "") print ""
          print l[i]; out++; last = l[i]; gap = 0
        }
      }
    }' "$lists" "$file" >"$staged"
  if [[ -s "$staged.warn" ]]; then
    warn "$(short_path "$file") has lines under an older dot's comment that dot didn't write, so they stay:" \
      "$(while read -r n; do printf 'line %s: %s\n' "$((n + 1))" "$(sed -n "$((n + 1))p" "$file")"; done <"$staged.warn")" \
      "If one is yours now, delete the comment over it."
    rm -f "$staged.warn"
  fi
  cmp -s "$staged" "$file" && return
  if [[ -s "$file" ]]; then
    local backups="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/backups" name
    name="$(basename "$file").$(date '+%Y-%m-%d-%H%M%S')"
    name=${name#.}
    mkdir -p "$backups"
    cp -p "$file" "$backups/$name"
    detail "Backed up $(short_path "$file") to $(short_path "$backups/$name")"
    startup_backups+=("$backups/$name")
  fi
  # Write through the file so its permissions and any symlink stay.
  cat "$staged" >"$file"
  dotfiles_rc_changes+=("$file")
}
startup_backups=()
