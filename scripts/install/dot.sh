# The dot command (bin/dot): linked into ~/.local/bin so it works from any folder. That folder
# is on PATH in new shells through config/shell/path.sh.
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step 'dot command'
dot_bin_dir="$HOME/.local/bin"
dot_link="$dot_bin_dir/dot"
mkdir -p "$dot_bin_dir"
if [[ -e "$dot_link" && ! -L "$dot_link" ]]; then
  fail "$(short_path "$dot_link") is another program"
  warn "Move $(short_path "$dot_link") aside, then rerun to link dot there."
else
  # A link from an older checkout points here now.
  [[ "$(readlink "$dot_link" 2>/dev/null || true)" == "$DOTFILES_ROOT/bin/dot" ]] ||
    ln -sfn "$DOTFILES_ROOT/bin/dot" "$dot_link"
  ok "$(short_path "$dot_link")"
fi
