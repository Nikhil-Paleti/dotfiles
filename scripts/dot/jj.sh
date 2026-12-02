# `dot jj init`: turn the git checkout you're in into a jj repo colocated with git.
# `dot jj trim`: drop this repo's copies of origin's branches except trunk and yours.
# jj can't run Git LFS filters: it would read downloaded LFS files as edits to their pointers.
# So in a repo with LFS files, this first turns them back into pointers (after asking) and sets
# git-lfs to skip downloads in this checkout. The files stay on the LFS server and in
# .git/lfs; git lfs pull brings them back.

dot_jj() {
  local sub=${1:-}
  [[ $# -eq 0 ]] || shift
  case "$sub" in
    init) dot_jj_init "$@" ;;
    trim) dot_jj_trim "$@" ;;
    *) echo 'Usage: dot jj init|trim  (dot jj --help)' >&2; return 2 ;;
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

# A big remote has tens of thousands of branches, and each one jj or git keeps a copy of slows
# every jj command and the prompt. This deletes the local copies of origin's branches except
# trunk (origin's default branch, so develop at work and main elsewhere) and every branch with
# a local branch, jj bookmark or tracked remote bookmark here. The server is not touched. It
# then sets origin's fetch refspec to trunk alone, so git fetch and jj git fetch (which reads
# that refspec since jj 0.33) don't bring them back. Run it again whenever they pile up.
dot_jj_trim() {
  [[ $# -eq 0 ]] || { echo 'Usage: dot jj trim  (dot jj --help)' >&2; return 2; }
  local top remote=origin
  top=$(git rev-parse --show-toplevel 2>/dev/null) ||
    { echo 'Not in a git checkout. cd into one, then run dot jj trim.' >&2; return 1; }
  cd "$top" || return 1
  git remote get-url "$remote" >/dev/null 2>&1 ||
    { echo "This repo has no remote called $remote, so there's nothing to trim." >&2; return 1; }
  local jj=0
  if [[ -e .jj ]]; then
    command -v jj >/dev/null 2>&1 ||
      { echo 'jj is not installed. Run dot install jj, then try again.' >&2; return 1; }
    # jj 0.39 is the first to update a tracked branch's remote copy on push when the fetch
    # refspec doesn't cover it.
    jj_at_least 39 ||
      { echo "This needs jj 0.39 or newer ($(jj --version)). Run dot install jj, then try again." >&2; return 1; }
    jj=1
  fi

  # Trunk: the server's default branch, which git remote set-head records as origin/HEAD.
  local head trunk
  if ! head=$(git symbolic-ref --quiet --short "refs/remotes/$remote/HEAD"); then
    echo "Asking $remote for its default branch..."
    if ! git remote set-head "$remote" --auto >/dev/null ||
      ! head=$(git symbolic-ref --quiet --short "refs/remotes/$remote/HEAD"); then
      echo "Couldn't get $remote's default branch, so nothing changed. Check that git fetch works here." >&2
      return 1
    fi
  fi
  trunk=${head#"$remote"/}

  local tmp
  tmp=$(mktemp -d) || return 1
  # shellcheck disable=SC2064 # expand $tmp now: it is local to this function
  trap "rm -rf -- '$tmp'" EXIT

  # Branches to keep: trunk, every local branch and its upstream, and (in jj) every bookmark,
  # which lists tracked remote bookmarks too, even ones deleted here but not yet on the server.
  {
    printf '%s\n' "$trunk"
    git for-each-ref --format='%(refname:lstrip=2)' refs/heads
    git for-each-ref --format='%(upstream:lstrip=3)' refs/heads
    if ((jj)); then
      jj bookmark list -T 'name ++ "\n"' || { echo 'jj bookmark list failed, so nothing changed.' >&2; return 1; }
    fi
  } | sed '/^$/d' | sort -u > "$tmp/keep" || return 1

  # Copies to delete: every other origin/<branch>, with the commit it points at.
  git for-each-ref --format='%(objectname) %(refname:lstrip=3)' "refs/remotes/$remote" > "$tmp/all" || return 1
  awk 'NR == FNR { keep[$0] = 1; next } $2 != "HEAD" && !($2 in keep)' "$tmp/keep" "$tmp/all" > "$tmp/drop"
  local n total
  n=$(wc -l < "$tmp/drop" | tr -d ' ')
  total=$(awk '$2 != "HEAD"' "$tmp/all" | wc -l | tr -d ' ')

  local want="+refs/heads/$trunk:refs/remotes/$remote/$trunk" have
  have=$(git config --get-all "remote.$remote.fetch" || true)
  if ((n == 0)) && [[ "$have" == "$want" ]]; then
    echo "Nothing to trim: this repo keeps only $trunk and your branches from $remote."
    return 0
  fi

  echo "Trunk is $trunk ($remote's default branch)."
  if ((n > 0)); then
    echo "This deletes this repo's copies of $n of $remote's $total branches. It keeps $trunk"
    echo "and your branches ($((total - n)) in all). The server keeps every branch."
  fi
  echo "Fetches will then bring only $trunk (and your branches when you fetch them)."
  printf 'Go ahead? [y/N] '
  local reply=''
  read -r reply || true
  [[ "$reply" == [yY] || "$reply" == [yY][eE][sS] ]] || { echo 'Nothing changed.'; return 1; }

  # One transaction; each copy is deleted only if it still points where it did above.
  if ((n > 0)); then
    awk -v r="refs/remotes/$remote/" '{ print "delete " r $2 " " $1 }' "$tmp/drop" | git update-ref --stdin ||
      { echo 'Deleting the copies failed, so none were deleted.' >&2; return 1; }
  fi
  git remote set-branches "$remote" "$trunk" || return 1
  if ((jj)); then
    # jj would drop them on its next command anyway; doing it now keeps that wait here.
    jj git import --quiet || return 1
  fi

  ((n == 0)) || echo "✓ Deleted $n copies of $remote's branches"
  if ((jj)); then
    echo "✓ git fetch and jj git fetch now bring only $trunk"
  else
    echo "✓ git fetch now brings only $trunk"
  fi
  echo
  if ((jj)); then
    echo "Your branches: jj git fetch --tracked. F in rift fetches $trunk and them in one go."
    echo 'Any other branch: W in rift lists every name on the server and f fetches one,'
    echo 'or jj git fetch -b NAME. Run dot jj trim again to drop the ones you fetched.'
  else
    echo "Any other branch: git fetch $remote NAME:refs/remotes/$remote/NAME, or W then f in rift."
  fi
  echo "To fetch every branch again: git remote set-branches $remote '*' then git fetch."
}

# True if jj here is 0.<minor> or newer.
jj_at_least() {
  local v
  v=$(jj --version 2>/dev/null) || return 1
  v=${v#jj }
  [[ "$v" =~ ^([0-9]+)\.([0-9]+) ]] || return 1
  ((BASH_REMATCH[1] > 0 || BASH_REMATCH[2] >= $1))
}
