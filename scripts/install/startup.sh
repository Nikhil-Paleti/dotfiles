# Shell startup, for zsh and, when it is your login shell, bash: one line in the rc file
# (~/.zshrc, ~/.bashrc) that sources config/shell's init file, and one in the login profile
# that sources config/shell/profile.sh (Homebrew).
# Lines an older dot wrote into those files are taken out (scripts/lib/startup.sh).
# shellcheck disable=SC2154 # globals come from files the caller sources earlier
source "$DOTFILES_ROOT/scripts/lib/startup.sh"
step 'Shell startup'
for shell in "${dot_shells[@]}"; do
  startup_files "$shell"
  startup_apply "$startup_rc" "$startup_rc_target"
  startup_apply "$startup_profile" profile.sh
done
if [[ ${#dotfiles_rc_changes[@]} -eq 0 ]]; then
  ok
elif [[ ${#startup_backups[@]} -gt 0 ]]; then
  ok "updated, backups in $(short_path "$(dirname "${startup_backups[0]}")")"
else
  ok updated
fi
