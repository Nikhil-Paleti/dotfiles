# Bring this dotfiles checkout to origin/main first, so one `dot install` updates everything,
# even after main's history is rewritten on GitHub. Local work is never dropped: with
# uncommitted edits, or commits that are not on main, the repo stays as it is and the run goes
# on. Works in a plain git checkout and in a jj repo colocated with git.
# shellcheck disable=SC2154 # dotfiles_args comes from scripts/setup.sh
[[ "${DOTFILES_PULLED:-0}" != 1 ]] || return 0
step 'Dotfiles repo'
dotfiles_head() { git -C "$DOTFILES_ROOT" rev-parse HEAD 2>/dev/null || true; }
dotfiles_git() { git -C "$DOTFILES_ROOT" "$@"; }
dotfiles_jj() { (cd "$DOTFILES_ROOT" && jj "$@") 2>/dev/null; }
dotfiles_is_jj() { [[ -d "$DOTFILES_ROOT/.jj" ]]; }
# Files with uncommitted edits: jj's working copy, or tracked files git sees changed.
dotfiles_edits() {
  if dotfiles_is_jj; then
    dotfiles_jj diff --name-only -r @
  else
    dotfiles_git status --porcelain --untracked-files=no 2>/dev/null | cut -c4-
  fi
}
# HEAD (jj's @-) holds work main doesn't when its tree is no state main ever had. A rewrite
# that only changed authors or messages keeps every tree, so an old main is not local work.
dotfiles_on_main() {
  dotfiles_git log --format=%T origin/main 2>/dev/null | grep -qx "$(dotfiles_git rev-parse 'HEAD^{tree}')"
}
# Commits not on main, by content, so ones main has under new ids are left out.
dotfiles_local_commits() {
  dotfiles_git log --format='%h %s' --right-only --cherry-pick --no-merges 'origin/main...HEAD' 2>/dev/null
}
dotfiles_keep() {
  skip "$1"
  shift
  warn 'Kept the dotfiles repo as it is, so this work is not lost:' "$@" \
    "Commit it to main and push, or drop it; the next run then moves the repo to origin/main."
}
# Run the checked-out scripts/setup.sh, so every later step is that version.
dotfiles_rerun() {
  exec env DOTFILES_PULLED=1 bash "$DOTFILES_ROOT/scripts/setup.sh" ${dotfiles_args[@]+"${dotfiles_args[@]}"}
}
dotfiles_before=$(dotfiles_head)
dotfiles_changed=''

if ! have git || [[ -z "$dotfiles_before" ]]; then
  skip 'not a git checkout'
elif dotfiles_is_jj && ! have jj; then
  skip 'jj repo, but jj is not installed yet'
elif dotfiles_changed=$(dotfiles_edits) && [[ -n "$dotfiles_changed" ]]; then
  dotfiles_files=()
  while IFS= read -r line; do dotfiles_files+=("edited: $line"); done <<<"$dotfiles_changed"
  dotfiles_keep 'local changes' "${dotfiles_files[@]}"
elif ! run dotfiles_git fetch --quiet origin '+refs/heads/main:refs/remotes/origin/main'; then
  skip 'could not fetch'
elif [[ "$dotfiles_before" == "$(dotfiles_git rev-parse origin/main)" ]] &&
  { dotfiles_is_jj || [[ "$(dotfiles_git symbolic-ref -q --short HEAD)" == main ]]; }; then
  ok 'up to date'
elif ! dotfiles_on_main; then
  dotfiles_commits=()
  while IFS= read -r line; do dotfiles_commits+=("commit: $line"); done < <(dotfiles_local_commits)
  [[ ${#dotfiles_commits[@]} -gt 0 ]] || dotfiles_commits=('the checked-out commit is not on main')
  dotfiles_keep 'commits not on main' "${dotfiles_commits[@]}"
elif dotfiles_is_jj; then
  # jj keeps git's HEAD at the working copy's parent. Start a new, empty change on trunk()
  # (main@origin, imported from the fetch); the old empty working copy is dropped.
  dotfiles_jj new --quiet 'trunk()' >/dev/null || die 'jj new trunk() failed in the dotfiles repo.'
  ok "now at $(dotfiles_version)"
else
  run dotfiles_git checkout --quiet -B main origin/main ||
    die 'git checkout -B main origin/main failed in the dotfiles repo.'
  ok "now at $(dotfiles_version)"
fi
# New commits: run the updated setup instead.
[[ "$(dotfiles_head)" == "$dotfiles_before" ]] || dotfiles_rerun
