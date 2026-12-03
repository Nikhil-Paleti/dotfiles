# `dot jj init`: turn the git checkout you're in into a jj repo colocated with git.
# `dot jj trim`: drop this repo's copies of origin's branches except trunk and yours, and
# (in a colocated jj repo) its copies of origin's tags.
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
  local gitdir op
  gitdir=$(git rev-parse --absolute-git-dir) || return 1
  for op in MERGE_HEAD CHERRY_PICK_HEAD REVERT_HEAD rebase-merge rebase-apply BISECT_LOG; do
    if [[ -e "$gitdir/$op" ]]; then
      echo "A git merge, rebase, cherry-pick, revert or bisect is in progress here ($op), so nothing changed." >&2
      echo 'Finish or abort it, then run dot jj trim again.' >&2
      return 1
    fi
  done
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

  local want="+refs/heads/$trunk:refs/remotes/$remote/$trunk" have branches=1
  have=$(git config --get-all "remote.$remote.fetch" || true)
  ((n == 0)) && [[ "$have" == "$want" ]] && branches=0

  # Tags, in a colocated jj repo: jj 0.44+ keeps origin's tags as name@origin, so the local
  # copies that match them can go. ntags local copies go, nuntrack of origin's tags stop
  # being tracked (so no jj git push can delete them on the server), and jj git fetch
  # (jjcfg) and git fetch (gitcfg) stop bringing tags where they still would.
  # When jj has no record of origin's tags (a git clone that jj has never fetched into), the
  # list comes from the server instead, read with git ls-remote, which changes nothing there.
  local tags=0 ntags=0 nuntrack=0 nkeep=0 jjcfg=0 gitcfg=0 tagnote='' tagsrc=jj
  # (No head -n 1 below: under pipefail, the jj it cuts off would fail the check.)
  if ((jj)) && [[ -n "$(git for-each-ref --count=1 --format=x refs/tags)$(jj tag list --all-remotes -T '"x"' 2>/dev/null || true)" ]]; then
    if ! jj_at_least 44; then
      tagnote="Tags: left alone, since jj before 0.44 doesn't keep $remote's tags apart ($(jj --version))."
    elif ! jj_colocated "$gitdir"; then
      tagnote='Tags: left alone, since this jj repo is not colocated with git.'
    else
      jj_trim_tag_plan "$remote" "$tmp" jj || return 1
      if [[ ! -s "$tmp/rtags" && -s "$tmp/ltags" ]]; then
        echo "Asking $remote for its tags..."
        if jj_trim_tag_server "$remote" "$tmp"; then
          tagsrc=server
          jj_trim_tag_plan "$remote" "$tmp" server || return 1
        else
          tagnote="Tags: couldn't read $remote's tags, so no tag copies are deleted."
        fi
      fi
      ntags=$(wc -l < "$tmp/tagdrop" | tr -d ' ')
      nuntrack=$(wc -l < "$tmp/untrack" | tr -d ' ')
      nkeep=$(wc -l < "$tmp/tagkeep" | tr -d ' ')
      # Any tag here at all: fetches stop bringing tags, so the first fetch can't pull them all.
      [[ "$(jj config get "remotes.$remote.fetch-tags" 2>/dev/null || true)" == '~*' ]] || jjcfg=1
      [[ "$(git config --get "remote.$remote.tagOpt" || true)" == '--no-tags' ]] || gitcfg=1
      ((ntags + nuntrack + jjcfg + gitcfg > 0)) && tags=1
    fi
  fi

  if ((branches == 0 && tags == 0)); then
    echo "Nothing to trim: this repo keeps only $trunk and your branches from $remote."
    [[ -z "$tagnote" ]] || echo "$tagnote"
    return 0
  fi

  if ((branches)); then
    echo "Trunk is $trunk ($remote's default branch)."
    if ((n > 0)); then
      echo "This deletes this repo's copies of $n of $remote's $total branches. It keeps $trunk"
      echo "and your branches ($((total - n)) in all). The server keeps every branch."
    fi
    echo "Fetches will then bring only $trunk (and your branches when you fetch them)."
  fi
  if ((tags)); then
    ((branches == 0)) || echo
    [[ -z "$tagnote" ]] || echo "$tagnote"
    jj_trim_tag_prompt "$remote" "$tmp" "$ntags" "$nuntrack" "$nkeep" $((jjcfg + gitcfg)) "$tagsrc"
  elif [[ -n "$tagnote" ]]; then
    echo "$tagnote"
  fi
  printf 'Go ahead? [y/N] '
  local reply=''
  read -r reply || true
  [[ "$reply" == [yY] || "$reply" == [yY][eE][sS] ]] || { echo 'Nothing changed.'; return 1; }

  # Before anything is deleted: a backup of every tag copy that goes, to restore from.
  local backup=''
  if ((tags)); then
    backup=$(jj_trim_tag_backup "$remote" "$tmp") || return 1
  fi

  if ((branches)); then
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
  fi
  if ((tags)); then
    jj_trim_tags "$remote" "$tmp" "$jjcfg" "$gitcfg" "$backup" "$tagsrc" || return 1
  fi
  # Fetches leave each ref git and jj write as its own file, and reading tens of thousands
  # of those is slow. Packing them into .git/packed-refs changes no ref; git and jj read
  # both forms the same.
  if git pack-refs --all; then
    echo "✓ Packed git's refs into one file"
  else
    echo "Packing git's refs failed; nothing depends on it, so the rest stands." >&2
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
  if ((tags)); then
    echo
    jj_trim_tag_undo "$remote" "$backup" "$jjcfg" "$gitcfg"
  fi
}

# True if this jj repo is colocated: jj's git store is this checkout's .git ($1).
jj_colocated() {
  local store
  store=$(jj git root 2>/dev/null) || return 1
  [[ "$(cd "$store" 2>/dev/null && pwd -P)" == "$(cd "$1" && pwd -P)" ]]
}

# Works out the tag step, into files in $2. $3 is jj to read origin's tags from jj, or server
# to use the list jj_trim_tag_server already wrote to rtags.
#   rtags    origin's tags: name, t or u (tracked or not), commit
#   tagdrop  name and git object of each local tag on the same commit as origin's copy
#   tagkeep  local tags that are only here or differ from origin's: never touched
#   untrack  origin's tags jj tracks whose local tag goes or is already deleted here
# Refuses, saying why, if jj has a conflicted tag.
jj_trim_tag_plan() {
  local remote=$1 dir=$2 from=$3 conflicted
  conflicted=$(jj tag list --conflicted -T 'name ++ "\n"') ||
    { echo 'jj tag list failed, so nothing changed.' >&2; return 1; }
  if [[ -n "$conflicted" ]]; then
    echo 'These tags are conflicted in jj, so nothing changed:' >&2
    printf '%s\n' "$conflicted" | sed -n '1,10s/^/  /p' >&2
    echo 'Settle them with jj tag set or jj tag delete, then run dot jj trim again.' >&2
    return 1
  fi
  if [[ "$from" == jj ]]; then
    jj tag list --all-remotes -T "if(remote == \"$remote\", name ++ \"\\t\" ++ if(tracked, \"t\", \"u\") ++ \"\\t\" ++ if(normal_target, normal_target.commit_id(), \"-\") ++ \"\\n\")" \
      > "$dir/rtags" || { echo 'jj tag list failed, so nothing changed.' >&2; return 1; }
  fi
  git for-each-ref --format='%(refname:lstrip=2)%09%(objectname)%09%(objecttype)%09%(*objectname)%09%(*objecttype)' \
    refs/tags > "$dir/ltags" || return 1
  : > "$dir/tagdrop" && : > "$dir/tagkeep" && : > "$dir/untrack" || return 1
  # A local tag goes only if it names the very commit origin's copy does (a lightweight tag,
  # or an annotated tag of a commit); anything else is kept as it is.
  awk -F '\t' -v OFS='\t' -v drop="$dir/tagdrop" -v keep="$dir/tagkeep" -v untrack="$dir/untrack" '
    FNR == NR { if ($3 != "-") at[$1] = $3; if ($2 == "t") tracked[$1] = 1; next }
    {
      here[$1] = 1
      peeled = ""
      if ($3 == "commit") peeled = $2
      else if ($3 == "tag" && $5 == "commit") peeled = $4
      if (peeled != "" && ($1 in at) && at[$1] == peeled) { print $1, $2 > drop; gone[$1] = 1 }
      else print $1 > keep
    }
    END { for (t in tracked) if (!(t in here) || (t in gone)) print t > untrack }
  ' "$dir/rtags" "$dir/ltags" || return 1
  LC_ALL=C sort -o "$dir/tagdrop" "$dir/tagdrop"
  LC_ALL=C sort -o "$dir/untrack" "$dir/untrack"
}

# origin's tags as the server has them, read with git ls-remote (which only reads), into
# $2/rtags in jj_trim_tag_plan's form: name, u, and the commit each tag names (or the object,
# if it is not a commit). Fails if the server can't be read.
jj_trim_tag_server() {
  local remote=$1 dir=$2
  git ls-remote --tags "$remote" > "$dir/lsremote" || return 1
  awk -F '\t' -v OFS='\t' '
    { name = $2; sub(/^refs\/tags\//, "", name)
      if (name ~ /\^\{\}$/) { sub(/\^\{\}$/, "", name); peeled[name] = $1 } else direct[name] = $1 }
    END { for (n in direct) print n, "u", ((n in peeled) ? peeled[n] : direct[n]) }
  ' "$dir/lsremote" > "$dir/rtags"
}

# The tag part of the y/N question.
jj_trim_tag_prompt() {
  local remote=$1 dir=$2 ntags=$3 nuntrack=$4 nkeep=$5 tagcfg=$6 tagsrc=$7
  if ((ntags > 0)); then
    if [[ "$tagsrc" == server ]]; then
      echo "Tags: this deletes this repo's copies of $ntags of $remote's tags (checked against $remote just now):"
    else
      echo "Tags: this deletes this repo's copies of $ntags of $remote's tags:"
    fi
    cut -f 1 "$dir/tagdrop" | sed -n '1,10p' | paste -sd ' ' - | sed 's/^/  /'
    ((ntags <= 10)) || echo "  and $((ntags - 10)) more (all listed in the backup)"
    ((nkeep == 0)) || echo "It keeps tags of your own that $remote doesn't have, or has on another commit ($nkeep)."
    echo "jj then hides commits that only those tags reach, like old release history. They stay"
    echo "in git, and the undo printed at the end brings the tags and those commits back."
  fi
  if ((nuntrack > 0)); then
    echo "jj stops tracking $nuntrack of $remote's tags, so no jj git push can delete them on $remote."
  fi
  ((tagcfg == 0)) || echo "jj git fetch and git fetch will then bring no tags; jj git fetch --tag NAME gets one."
  echo "The server keeps every tag. Your working copy and bookmarks are not touched."
}

# Writes the backup before anything changes, and prints its path: a git update-ref --stdin
# file that recreates every tag copy that goes, the list of tags jj stops tracking, and
# jj's fetch-tags and git's tagOpt as this repo set them before (empty if unset). Checks the
# counts match.
jj_trim_tag_backup() {
  local remote=$1 dir=$2 common stamp backup
  common=$(cd "$(git rev-parse --git-common-dir)" && pwd -P) || return 1
  stamp=$(date +%Y%m%d-%H%M%S)
  backup="$common/dot-jj-trim/tags-$stamp"
  mkdir -p "$common/dot-jj-trim" || return 1
  if ! awk -F '\t' '{ print "create refs/tags/" $1 " " $2 }' "$dir/tagdrop" > "$backup.refs" ||
    ! cp "$dir/untrack" "$backup.tracked" ||
    ! { jj config list --repo -T 'value' "remotes.$remote.fetch-tags" 2>/dev/null || true; } > "$backup.fetch-tags" ||
    ! { git config --local --get "remote.$remote.tagOpt" || true; } > "$backup.tagopt"; then
    echo 'Writing the tag backup failed, so nothing changed.' >&2
    return 1
  fi
  if [[ "$(wc -l < "$backup.refs")" != "$(wc -l < "$dir/tagdrop")" ||
    "$(wc -l < "$backup.tracked")" != "$(wc -l < "$dir/untrack")" ]]; then
    echo "The tag backup in $backup.* is incomplete, so nothing changed." >&2
    return 1
  fi
  printf '%s\n' "$backup"
}

# The tag step itself. Fetches stop bringing tags first. Then the local copies go in one
# transaction (each only if it still points where it did) and jj takes that in, which hides
# commits only those tags reached. jj then still tracks origin's copies, and would push their
# deletion on jj git push --deleted, so straight away it stops tracking them. (Untracking
# first would leave every release commit showing as a head.) If this stops between the two,
# a rerun of dot jj trim finishes the untracking.
jj_trim_tags() {
  local remote=$1 dir=$2 jjcfg=$3 gitcfg=$4 backup=$5 tagsrc=$6 ntags nuntrack
  ntags=$(wc -l < "$dir/tagdrop" | tr -d ' ')
  nuntrack=$(wc -l < "$dir/untrack" | tr -d ' ')
  if ((jjcfg)); then
    jj config set --repo "remotes.$remote.fetch-tags" '"~*"' ||
      { echo "Setting remotes.$remote.fetch-tags failed, so no tags were deleted." >&2; return 1; }
  fi
  if ((gitcfg)); then
    git config --local "remote.$remote.tagOpt" --no-tags ||
      { echo "Setting remote.$remote.tagOpt failed, so no tags were deleted." >&2; return 1; }
  fi
  if ((ntags > 0)); then
    awk -F '\t' '{ print "delete refs/tags/" $1 " " $2 }' "$dir/tagdrop" | git update-ref --stdin ||
      { echo 'Deleting the tag copies failed, so none were deleted.' >&2; return 1; }
    if ! jj git import --quiet; then
      echo "jj git import failed after the tag copies were deleted. Run dot jj trim again before" >&2
      echo "any jj git push. The backup is $backup.*" >&2
      return 1
    fi
  fi
  if ((nuntrack > 0)); then
    if ! sed 's/^/exact:/' "$dir/untrack" | tr '\n' '\0' |
      xargs -0 -n 5000 jj tag untrack --quiet --ignore-working-copy --remote "$remote"; then
      echo "Untracking $remote's tags failed. Run dot jj trim again before any jj git push," >&2
      echo "since jj git push --deleted would delete them on $remote. The backup is $backup.*" >&2
      return 1
    fi
  fi

  # Check: a second plan, against the same list of origin's tags, has nothing left to do.
  jj_trim_tag_plan "$remote" "$dir" "$tagsrc" || return 1
  if [[ -s "$dir/tagdrop" || -s "$dir/untrack" ]]; then
    echo "Some tags were not trimmed. Run dot jj trim again before any jj git push. The backup is $backup.*" >&2
    return 1
  fi
  ((ntags == 0)) || echo "✓ Deleted $ntags copies of $remote's tags (backup: $backup.refs)"
  ((nuntrack == 0)) || echo "✓ jj no longer tracks $nuntrack of $remote's tags"
  ((jjcfg == 0)) || echo '✓ jj git fetch no longer brings tags'
  ((gitcfg == 0)) || echo '✓ git fetch no longer brings tags'
}

# The exact commands that put the tag step back.
jj_trim_tag_undo() {
  local remote=$1 backup=$2 jjcfg=$3 gitcfg=$4 old
  echo 'To undo the tag step, run these here:'
  if ((jjcfg)); then
    old=$(cat "$backup.fetch-tags")
    if [[ -n "$old" ]]; then
      echo "  jj config set --repo remotes.$remote.fetch-tags '$old'"
    else
      echo "  jj config unset --repo remotes.$remote.fetch-tags"
    fi
  fi
  if ((gitcfg)); then
    old=$(cat "$backup.tagopt")
    if [[ -n "$old" ]]; then
      echo "  git config --local remote.$remote.tagOpt '$old'"
    else
      echo "  git config --local --unset remote.$remote.tagOpt"
    fi
  fi
  [[ ! -s "$backup.refs" ]] || echo "  git update-ref --stdin < '$backup.refs' && jj git import"
  [[ ! -s "$backup.tracked" ]] ||
    printf '%s\n' "  sed 's/^/exact:/' '$backup.tracked' | tr '\\n' '\\0' | xargs -0 -n 5000 jj tag track --remote $remote"
  echo "For one tag only: jj git fetch --tag NAME"
}

# True if jj here is 0.<minor> or newer.
jj_at_least() {
  local v
  v=$(jj --version 2>/dev/null) || return 1
  v=${v#jj }
  [[ "$v" =~ ^([0-9]+)\.([0-9]+) ]] || return 1
  ((BASH_REMATCH[1] > 0 || BASH_REMATCH[2] >= $1))
}
