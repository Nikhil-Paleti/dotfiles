#!/usr/bin/env bash
# CI checks for shell startup files (scripts/lib/startup.sh).
#   startup.sh migrate     old rc files lose exactly the lines older dot wrote, keep the rest,
#                          get one source line, are backed up, and a rerun changes nothing.
#                          startup-fixtures/*.old are rc files the dot of v2026.11.28.2 wrote
#                          (its own code run on a file with lines of "mine" around them).
#   startup.sh save DIR    copy the runner's rc and profile files before any install
#   startup.sh check DIR   after the installs, those files differ from DIR only by dot's one
#                          source line (and its comment and a blank line), nothing else
#   startup.sh shell       a new interactive shell (bash or zsh, from SHELL) starts with no output
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
fixtures="$repo/.github/ci/startup-fixtures"
files=(.bashrc .profile .bash_profile .bash_login .zshrc .zprofile)
ci_fail() { echo "$@" >&2; exit 1; }

# A fake home with the repo at ~/dotfiles, and dot's startup code loaded for SHELL_NAME.
fake_home() {
  HOME=$(mktemp -d) XDG_STATE_HOME="$HOME/.local/state"
  unset ZDOTDIR
  DOTFILES_ROOT="$HOME/dotfiles"
  ln -s "$repo" "$DOTFILES_ROOT"
  login_shell=$1
  source "$repo/scripts/lib/common.sh"
  _dotfiles_download_dir=$(mktemp -d)
  source "$repo/scripts/lib/startup.sh"
  startup_files
}

case "${1:-}" in
  migrate)
    (
      fake_home zsh
      cp "$fixtures/zshrc.old" "$startup_rc"
      cp "$fixtures/zprofile.old" "$startup_profile"
      startup_apply "$startup_rc" init.zsh
      startup_apply "$startup_profile" profile.sh
      diff "$fixtures/zshrc.new" "$startup_rc"
      diff "$fixtures/zprofile.new" "$startup_profile"
      cmp "$fixtures/zshrc.old" "$XDG_STATE_HOME"/dotfiles/backups/zshrc.*
      cmp "$fixtures/zprofile.old" "$XDG_STATE_HOME"/dotfiles/backups/zprofile.*
      zsh -n "$repo/config/shell/init.zsh" 2>/dev/null || ! command -v zsh >/dev/null || ci_fail 'init.zsh does not parse.'
      dotfiles_rc_changes=()
      startup_apply "$startup_rc" init.zsh
      startup_apply "$startup_profile" profile.sh
      [[ ${#dotfiles_rc_changes[@]} -eq 0 ]] || ci_fail 'A second run changed the zsh startup files.'
      echo 'zsh: old dot lines out, own lines kept, one source line each, backed up, rerun unchanged.'
    )
    (
      fake_home bash
      cp "$fixtures/bashrc.old" "$startup_rc"
      startup_apply "$startup_rc" init.bash
      startup_apply "$startup_profile" profile.sh
      diff "$fixtures/bashrc.new" "$startup_rc"
      diff "$fixtures/profile.new" "$startup_profile"
      cmp "$fixtures/bashrc.old" "$XDG_STATE_HOME"/dotfiles/backups/bashrc.*
      # A new profile is created, not backed up.
      [[ ! -e "$(echo "$XDG_STATE_HOME"/dotfiles/backups/profile.*)" ]] || ci_fail 'An empty profile was backed up.'
      # An edited old line and its comment stay (with a warning), Homebrew's own line stays, and a
      # source line for a checkout somewhere else is moved to this one.
      cp "$fixtures/edge.bashrc.old" "$startup_rc"
      startup_apply "$startup_rc" init.bash 2>"$HOME/warn"
      diff "$fixtures/edge.bashrc.new" "$startup_rc"
      grep -q 'atuin init bash --disable-up-arrow' "$HOME/warn" || ci_fail 'No warning about the edited line.'
      dotfiles_rc_changes=()
      startup_apply "$startup_rc" init.bash 2>/dev/null
      startup_apply "$startup_profile" profile.sh
      [[ ${#dotfiles_rc_changes[@]} -eq 0 ]] || ci_fail 'A second run changed the bash startup files.'
      echo 'bash: old dot lines out, own lines kept, one source line each, backed up, rerun unchanged.'
    )
    ;;
  save)
    mkdir -p "$2"
    for file in "${files[@]}"; do [[ ! -f "$HOME/$file" ]] || cp "$HOME/$file" "$2/$file"; done
    ls -A "$2"
    ;;
  check)
    source "$repo/scripts/lib/common.sh"
    DOTFILES_ROOT=$repo login_shell=${SHELL##*/}
    source "$repo/scripts/lib/startup.sh"
    startup_files
    for file in "${files[@]}"; do
      before="$2/$file" after="$HOME/$file"
      [[ -f "$before" ]] || before=/dev/null
      [[ -f "$after" ]] || { [[ "$before" == /dev/null ]] && continue; ci_fail "dot removed $(short_path "$HOME/$file")."; }
      case "$HOME/$file" in
        "$startup_rc") want=$(startup_line "$startup_rc_target") ;;
        "$startup_profile") want=$(startup_line profile.sh) ;;
        *) cmp "$before" "$after" || ci_fail "dot changed $(short_path "$HOME/$file"), which it should not touch."; continue ;;
      esac
      # Only added lines, and only these: a blank line, the comment, the source line.
      changes=$(diff "$before" "$after" | grep -E '^[<>]' || true)
      expected=$(printf '> %s\n' "$startup_marker" "$want")
      [[ "$(grep -v '^> $' <<<"$changes" || true)" == "$expected" ]] || {
        printf '%s\n' "$changes"
        ci_fail "$(short_path "$HOME/$file") has changes from dot other than its one source line."
      }
      echo "$(short_path "$HOME/$file"): only dot's source line was added."
    done
    ;;
  shell)
    # A terminal for the shell, as a real one has: script(1) differs on macOS and Linux. The
    # first start may build caches (ble.sh does); the second must print only what it was asked.
    # macOS script echoes the end of input as ^D and two backspaces; those are dropped.
    start() {
      if [[ "$(uname -s)" == Darwin ]]; then script -q /dev/null "$SHELL" -ic 'echo started' </dev/null
      else script -qec "$SHELL -ic 'echo started'" /dev/null </dev/null; fi
    }
    start >/dev/null 2>&1 || true
    out=$(start 2>&1 | tr -d '\r\b' | sed -e 's/\^D//g' -e $'s/\x1b\\[[0-9;?]*[a-zA-Z]//g' | grep -v '^[[:space:]]*$' || true)
    printf '%s\n' "$out"
    [[ "$(grep -vx 'exit' <<<"$out")" == started ]] || ci_fail "A new ${SHELL##*/} shell printed more than it was asked to."
    echo "A new ${SHELL##*/} shell starts cleanly."
    ;;
  *) ci_fail 'Usage: startup.sh migrate | save DIR | check DIR | shell' ;;
esac
