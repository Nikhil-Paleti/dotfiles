# `dot upgrade`: move pinned tools (mise:NAME in packages.txt) to their newest release. For each
# one it works on a copy of config/mise, installs the new version and checks that it starts, and
# only then writes the repo's files. So a failed upgrade changes neither the repo nor the tool.
# shellcheck disable=SC2154 # globals come from the files sourced below
source "$DOTFILES_ROOT/scripts/dot/packages.sh"
# The systems mise.lock covers, whichever one this runs on.
pin_platforms='linux-x64,linux-arm64,macos-x64,macos-arm64'

dot_upgrade() {
  local name i route picked=() failed=0 changed=false
  for name in "$@"; do
    [[ "$name" != -* ]] || { echo "dot upgrade: unknown option $name  (dot upgrade --help)" >&2; return 2; }
  done
  dot_pkg_setup
  source "$DOTFILES_ROOT/scripts/lib/temp.sh"
  for name in "$@"; do
    pkg_find "$name" || die "$name is not in packages.txt; dot list shows what is."
    [[ "$(pkg_route "$pkg_i")" == mise:* ]] || die "$name is not pinned. dot install keeps it up to date."
  done
  for ((i = 0; i < pkg_count; i++)); do
    route=$(pkg_route "$i")
    if [[ "$route" != mise:* ]] || ! pkg_here "$i"; then continue; fi
    if [[ $# -eq 0 || " $* " == *" ${pkg_name[i]} "* ]]; then picked+=("$i"); fi
  done
  [[ ${#picked[@]} -gt 0 ]] || { echo 'No tool is pinned on this system.'; return 0; }
  pins_mise || die 'Could not get mise, so nothing was changed.'
  for i in "${picked[@]}"; do dot_upgrade_one "$i" || failed=1; done
  if [[ "$changed" == true ]]; then
    echo 'Commit config/mise and push it; dot install then moves your other machines.'
  fi
  return "$failed"
}

# Upgrade tool I. Sets changed in dot_upgrade when the repo's files changed.
dot_upgrade_one() {
  local tool cmd=${pkg_cmd[$1]} repo_config="$DOTFILES_ROOT/config/mise" stage="$_dotfiles_download_dir/pins" from to
  tool=$(pkg_route "$1") tool=${tool#mise:}
  step "${pkg_name[$1]}"
  rm -rf "$stage"
  if ! mkdir "$stage" || ! cp "$repo_config/config.toml" "$repo_config/mise.lock" "$stage/"; then
    fail 'could not copy config/mise'
    return 1
  fi
  # Every pins function below reads and writes the copy.
  local pins_config=$stage
  from=$(pin_want "$tool")
  if ! run_to "$stage/latest" pins_run latest "$tool"; then fail "could not look up the newest version; still $from"; return 1; fi
  to=$(tail -n 1 "$stage/latest")
  if [[ ! "$to" =~ ^[0-9][0-9A-Za-z.+_-]*$ ]]; then
    fail "could not look up the newest version; still $from"
    grep -i 'warn\|error' "$_dotfiles_log" | head -n 2 | cut -c1-200 >&2 || true
    return 1
  fi
  if ! version_newer "$to" "$from"; then ok "$from is the newest"; return 0; fi
  TOOL=$tool TO=$to awk '
    { key = $0; sub(/[ \t]*=.*/, "", key) }
    key == ENVIRON["TOOL"] && !done { print key " = \"" ENVIRON["TO"] "\""; done = 1; next }
    { print }' "$repo_config/config.toml" >"$stage/config.toml"
  if [[ "$(pin_want "$tool")" != "$to" ]] || ! run pins_run lock --global --platform "$pin_platforms" "$tool"; then
    fail "could not write the lock file for $to; still $from"
    return 1
  fi
  if ! pin_install "$tool" "$cmd"; then fail "$to does not work here; still $from"; return 1; fi
  # Write through the files so their permissions and any symlink stay.
  cat "$stage/mise.lock" >"$repo_config/mise.lock"
  cat "$stage/config.toml" >"$repo_config/config.toml"
  changed=true
  ok "$from to $to"
}
# Like run, with the command's output in FILE.
run_to() {
  local file=$1 status=0
  shift
  "$@" >"$file" 2>"$_dotfiles_log" || status=$?
  if ((status)); then _dotfiles_clear; cat "$_dotfiles_log" >&2; fi
  return "$status"
}
# Version $1 is newer than $2, number by number.
version_newer() {
  awk -v a="$1" -v b="$2" 'BEGIN {
    n = split(a, x, /[^0-9]+/); m = split(b, y, /[^0-9]+/)
    for (i = 1; i <= n || i <= m; i++) if (x[i] + 0 != y[i] + 0) exit !(x[i] + 0 > y[i] + 0)
    exit 1
  }'
}
