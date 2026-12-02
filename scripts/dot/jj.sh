# `dot jj init`: turn the git checkout you're in into a jj repo colocated with git.
# jj can't run Git LFS filters: it would read downloaded LFS files as edits to their pointers.
# So in a repo with LFS files, this first turns them back into pointers (after asking) and sets
# git-lfs to skip downloads in this checkout. The files stay on the LFS server and in
# .git/lfs; git lfs pull brings them back.

dot_jj() {
  local sub=${1:-}
  [[ $# -eq 0 ]] || shift
  case "$sub" in
    init) dot_jj_init "$@" ;;
    *) echo 'Usage: dot jj init  (dot jj --help)' >&2; return 2 ;;
  esac
}

dot_jj_init() {
  [[ $# -eq 0 ]] || { echo 'Usage: dot jj init  (dot jj --help)' >&2; return 2; }
  local top
  top=$(git rev-parse --show-toplevel 2>/dev/null) ||
    { echo 'Not in a git checkout. cd into one, then run dot jj init.' >&2; return 1; }
  cd "$top" || return 1
  if [[ -e .jj ]]; then
    echo "Already a jj repo: $top"
    return 0
  fi
  command -v jj >/dev/null 2>&1 ||
    { echo 'jj is not installed. Run dot install jj, then try again.' >&2; return 1; }

  # Files git-lfs handles, from .gitattributes (works without git-lfs installed).
  local -a lfs=()
  local path
  while IFS= read -r -d '' path; do lfs+=("$path"); done \
    < <(git ls-files -z -- ':(attr:filter=lfs)')

  if ((${#lfs[@]})); then
    git lfs version >/dev/null 2>&1 ||
      { echo "This repo has ${#lfs[@]} LFS files, but git-lfs is not installed. Install it, then try again." >&2; return 1; }
    jj_lfs_to_pointers "${lfs[@]}" || return 1
  fi

  jj git init --colocate || return 1
  if ((${#lfs[@]})); then
    echo
    echo 'LFS files here are pointers. git lfs pull brings them back, but jj would then'
    echo 'record them as edits, so do asset work and pushes in a normal git checkout.'
  fi
}

# Turn every LFS file in the working tree back into its pointer. Refuses if any has
# uncommitted changes, asks before changing anything, and checks the result.
jj_lfs_to_pointers() {
  local changed
  changed=$(git status --porcelain --untracked-files=no -- "$@")
  if [[ -n "$changed" ]]; then
    echo 'These LFS files have uncommitted changes, which turning them into pointers would lose:' >&2
    printf '%s\n' "$changed" | sed 's/^/  /' >&2
    echo 'Commit, stash or discard them, then run dot jj init again.' >&2
    return 1
  fi

  # git lfs ls-files marks a file * when the working tree has its content, - for a pointer.
  local -a full=()
  local line
  while IFS= read -r line; do
    [[ "$line" == *' * '* ]] && full+=("${line#* \* }")
  done < <(git lfs ls-files 2>/dev/null)

  if ((${#full[@]})); then
    local n=${#full[@]} files='files'
    ((n == 1)) && files='file'
    echo "$n LFS $files here will go back to pointers, since jj can't handle LFS."
    echo 'Their content stays on the LFS server and in .git/lfs; git lfs pull brings it back.'
    printf 'Turn them into pointers and set up jj? [y/N] '
    local reply=''
    read -r reply || true
    [[ "$reply" == [yY] || "$reply" == [yY][eE][sS] ]] || { echo 'Nothing changed.'; return 1; }
  fi

  # From now on git checkouts in this repo leave LFS files as pointers.
  git lfs install --local --skip-smudge >/dev/null || return 1
  if ((${#full[@]})); then
    printf '%s\0' "${full[@]}" | xargs -0 rm -f --
    printf '%s\0' "${full[@]}" | git checkout --pathspec-from-file=- --pathspec-file-nul -- || return 1
  fi

  # Check before jj sees anything: every LFS file a pointer, none showing as changed.
  if git lfs ls-files 2>/dev/null | grep -q ' \* ' ||
    [[ -n "$(git status --porcelain --untracked-files=no -- "$@")" ]]; then
    echo 'Some LFS files are still not pointers; stopped before setting up jj. git status shows which.' >&2
    return 1
  fi
  ((${#full[@]} == 0)) || echo "✓ LFS files are pointers now (${#full[@]})"
}
