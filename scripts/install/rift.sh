# rift, the git and jj diff viewer and status view for Neovim (lua/plugins/rift.lua). One
# checkout of rift's main in modules/rift (git-ignored) serves both halves: each run
# fast-forwards it, Neovim loads the plugin from it, and its bin/rift script is linked into
# ~/.local/bin as the rift shell command. A rift there that this step didn't link stays.
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step rift
rift_repo='https://github.com/Nikhil-Paleti/rift'
rift_dir="$DOTFILES_ROOT/modules/rift"
if [[ -d "$rift_dir/.git" ]]; then
  rift_origin=$(git -C "$rift_dir" remote get-url origin 2>/dev/null || true)
  [[ "${rift_origin%.git}" == "$rift_repo" ]] ||
    die "$rift_dir is a git checkout of ${rift_origin:-an unknown repo}, not rift. Move it aside, then rerun."
  run git -C "$rift_dir" pull --ff-only --quiet ||
    warn "Could not fast-forward $rift_dir (local changes or another branch); using what is checked out."
elif [[ -e "$rift_dir" ]]; then
  die "$rift_dir exists but is not a git checkout. Move it aside, then run dot install."
else
  mkdir -p "$(dirname "$rift_dir")"
  run git clone --quiet "$rift_repo" "$rift_dir"
fi
rift_link="$HOME/.local/bin/rift"
rift_other=''
mkdir -p "$(dirname "$rift_link")"
if [[ -e "$rift_link" && ! -L "$rift_link" ]]; then
  rift_other=$(short_path "$rift_link")
  warn "$rift_other is another program; move it aside, then rerun to link rift there."
elif [[ "$(readlink "$rift_link" 2>/dev/null || true)" != "$rift_dir/bin/rift" ]]; then
  ln -sfn "$rift_dir/bin/rift" "$rift_link"
fi
ok "$(git -C "$rift_dir" log -1 --format='%h, %cs')${rift_other:+; terminal keeps $rift_other}"
