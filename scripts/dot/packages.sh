# `dot list`, `dot add` and `dot remove`: the tools in packages.txt. add and remove change the
# [Added tools] group there and install or uninstall on this machine; dot install does the rest
# on every machine that pulls the change.
# shellcheck disable=SC2154 # globals come from the files sourced below
dot_pkg_setup() {
  source "$DOTFILES_ROOT/scripts/lib/common.sh"
  source "$DOTFILES_ROOT/scripts/platform.sh"
  # Tools that are installed but not loaded in this shell (Homebrew, Mason, cargo).
  source "$DOTFILES_ROOT/scripts/discover.sh"
  local cargo_bin="${CARGO_HOME:-$HOME/.cargo}/bin"
  [[ ! -d "$cargo_bin" ]] || case ":$PATH:" in *":$cargo_bin:"*) ;; *) PATH="$cargo_bin:$PATH" ;; esac
  source "$DOTFILES_ROOT/scripts/lib/packages.sh"
  pkg_load
}

# The package manager behind ROUTE, by name.
dot_pkg_manager() {
  case "$1" in brew:*|cask:*) echo Homebrew ;; mise:*) echo dot ;; rustup) echo rustup ;; *) echo "${1%%:*}" ;; esac
}

# A pinned tool's version, and the one the repo names if that differs.
dot_pin_status() {
  local want
  want=$(pin_want "$1")
  if [[ "$2" == "$want" ]]; then printf '%s, pinned' "$2"; else printf '%s, not the pinned %s; run dot install' "$2" "$want"; fi
}

dot_list() {
  [[ $# -eq 0 ]] || { echo 'Usage: dot list  (dot list --help)' >&2; return 2; }
  dot_pkg_setup
  local group i route version where status mark
  for group in ${pkg_groups[@]+"${pkg_groups[@]}"}; do
    printf '%s\n' "$group"
    for ((i = 0; i < pkg_count; i++)); do
      [[ "${pkg_group[i]}" == "$group" ]] || continue
      route=$(pkg_route "$i") version='' where=''
      [[ "${pkg_cmd[i]}" == - ]] || where=$(command -v "${pkg_cmd[i]}" 2>/dev/null || true)
      if [[ "$route" == - ]]; then
        mark='–' status="not on $( [[ "$os" == Darwin ]] && echo macOS || echo Linux)"
      elif ! pkg_here "$i"; then
        mark='–' status="${pkg_shell[i]} only"
      elif version=$(pkg_version "$i") && [[ -n "$version" ]]; then
        mark='✓' status=$version
        [[ "$route" != mise:* ]] || status=$(dot_pin_status "${route#mise:}" "$version")
      elif [[ -n "$where" ]]; then
        mark='✓' status="$(short_path "$where")"
        case "$route" in
          script) ;;
          mise:*) status+=", not the pinned $(pin_want "${route#mise:}"); run dot install" ;;
          *) status+=", not from $(dot_pkg_manager "$route")" ;;
        esac
      elif [[ "$route" == script && "${pkg_cmd[i]}" == - ]]; then
        mark='✓' status='set up by dot install'
      elif pkg_optional "$i"; then
        mark='–' status="not installed; dot install ${pkg_name[i]} asks"
      else
        mark='✗' status='missing; run dot install'
      fi
      printf '  %s %-24s %-28s %s\n' "$mark" "${pkg_name[i]}" "$route" "$status"
    done
  done
}

dot_add() {
  local name='' cmd='' mac='' linux='' name_re='^[A-Za-z0-9@+._-]+$'
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --cmd) [[ $# -ge 2 ]] || { echo 'dot add: --cmd needs a command name' >&2; return 2; }; cmd=$2; shift ;;
      --brew|--cargo)
        [[ $# -ge 2 ]] || { echo "dot add: $1 needs a name" >&2; return 2; }
        mac="${1#--}:$2" linux="${1#--}:$2"; shift ;;
      --mac|--linux)
        [[ $# -ge 2 ]] || { echo "dot add: $1 needs a way to install, like brew:jq or -" >&2; return 2; }
        if [[ "$1" == --mac ]]; then mac=$2; else linux=$2; fi; shift ;;
      -*) echo "dot add: unknown option $1  (dot add --help)" >&2; return 2 ;;
      *) [[ -z "$name" ]] || { echo 'dot add: one tool at a time  (dot add --help)' >&2; return 2; }; name=$1 ;;
    esac
    shift
  done
  [[ -n "$name" ]] || { echo 'Usage: dot add <tool> [options]  (dot add --help)' >&2; return 2; }
  [[ "$name" =~ $name_re ]] || { echo "dot add: $name is not a tool name" >&2; return 2; }
  [[ -z "$cmd" || "$cmd" == - || "$cmd" =~ $name_re ]] || { echo "dot add: $cmd is not a command name" >&2; return 2; }
  dot_pkg_setup
  if pkg_find "$name"; then
    echo "$name is already in packages.txt, under [${pkg_group[pkg_i]}]. dot list shows how it installs."
    return 0
  fi
  mac=${mac:-brew:$name} linux=${linux:-brew:$name}
  pkg_check_route "$mac" mac || die "dot add: $mac is not a way to install on macOS (dot add --help lists them)."
  pkg_check_route "$linux" linux || die "dot add: $linux is not a way to install on Linux (dot add --help lists them)."
  [[ "$mac" != - || "$linux" != - ]] || die 'dot add: give a way to install on macOS or Linux.'
  case "$mac $linux" in rustup*|script*|mise:*|*' rustup'|*' script'|*' mise:'*) die 'dot add: rustup, script and mise are for the installer'"'"'s own steps.' ;; esac

  # Install it here first, so a typo in a package name never reaches packages.txt.
  source "$DOTFILES_ROOT/scripts/lib/temp.sh"
  pkg_group+=("$pkg_added_group") pkg_name+=("$name") pkg_cmd+=("${cmd:--}") pkg_mac+=("$mac") pkg_linux+=("$linux")
  pkg_shell+=(any) pkg_needs+=("") pkg_line+=(0)
  local i=$pkg_count route
  pkg_count=$((pkg_count + 1))
  route=$(pkg_route "$i")
  if [[ "$route" == - ]]; then
    note "$name has no way to install on this system, so it is only added to the list here."
    [[ -n "$cmd" ]] || case "$mac$linux" in *cask:*) cmd=- ;; *) cmd=$name ;; esac
  else
    step "Install $name"
    if pkg_managed "$i"; then
      ok "already installed with $(dot_pkg_manager "$route")"
    elif [[ -n "$cmd" && "$cmd" != - ]] && have "$cmd"; then
      ok "$cmd is already on PATH at $(short_path "$(command -v "$cmd")")"
    else
      pkg_install "$i" || die "Could not install $name with $(dot_pkg_manager "$route"), so packages.txt is unchanged."
      ok "with $(dot_pkg_manager "$route")"
    fi
    [[ -n "$cmd" ]] || cmd=$(pkg_guess_cmd "$i")
    [[ "$cmd" == - ]] || have "$cmd" ||
      die "$cmd is not on PATH after installing $name. Give its command with --cmd; packages.txt is unchanged."
  fi

  local entry staged="$_dotfiles_download_dir/packages.txt"
  entry=$(printf '%-25s %-13s %-25s %s' "$name" "$cmd" "$mac" "$linux")
  # Below the last line of [Added tools], or in a new [Added tools] group at the end.
  SECTION="[$pkg_added_group]" ENTRY="$entry" awk '
    function trim(s) { gsub(/^[[:space:]]+|[[:space:]]+$/, "", s); return s }
    { lines[NR] = $0 }
    END {
      for (start = 1; start <= NR; start++) if (trim(lines[start]) == ENVIRON["SECTION"]) break
      if (start > NR) {
        for (i = 1; i <= NR; i++) print lines[i]
        if (NR > 0 && trim(lines[NR]) != "") print ""
        print ENVIRON["SECTION"]; print ENVIRON["ENTRY"]; exit
      }
      last = start
      for (i = start + 1; i <= NR && trim(lines[i]) !~ /^\[.*\]$/; i++) if (trim(lines[i]) != "") last = i
      for (i = 1; i <= NR; i++) { print lines[i]; if (i == last) print ENVIRON["ENTRY"] }
    }' "$pkg_file" >"$staged"
  # Write through the file so its permissions and any symlink stay.
  cat "$staged" >"$pkg_file"
  pkg_load
  echo "Added $name to packages.txt. Commit and push it, then run dot install on your other machines."
}

dot_remove() {
  local name='' keep=false
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --keep) keep=true ;;
      -*) echo "dot remove: unknown option $1  (dot remove --help)" >&2; return 2 ;;
      *) [[ -z "$name" ]] || { echo 'dot remove: one tool at a time  (dot remove --help)' >&2; return 2; }; name=$1 ;;
    esac
    shift
  done
  [[ -n "$name" ]] || { echo 'Usage: dot remove <tool> [--keep]  (dot remove --help)' >&2; return 2; }
  dot_pkg_setup
  pkg_find "$name" || die "$name is not in packages.txt; dot list shows what is."
  local i=$pkg_i route
  [[ "${pkg_group[i]}" == "$pkg_added_group" ]] ||
    die "$name is part of the setup, under [${pkg_group[i]}], and the configs here rely on it." \
      'dot remove only takes out tools from [Added tools]. To drop this one anyway, delete its line in packages.txt.'
  local j need users=()
  for ((j = 0; j < pkg_count; j++)); do
    for need in ${pkg_needs[j]//,/ }; do [[ "$need" != "$name" ]] || users+=("${pkg_name[j]}"); done
  done
  [[ ${#users[@]} -eq 0 ]] ||
    die "${users[*]} needs $name (needs: in packages.txt). Take $name out of that line first."
  route=$(pkg_route "$i")
  if [[ "$keep" == true ]]; then
    :
  elif pkg_here "$i" && pkg_managed "$i"; then
    source "$DOTFILES_ROOT/scripts/lib/temp.sh"
    step "Uninstall $name"
    pkg_uninstall "$i" || die "Could not uninstall $name with $(dot_pkg_manager "$route"), so packages.txt is unchanged."
    ok "with $(dot_pkg_manager "$route")"
  elif pkg_here "$i" && [[ "${pkg_cmd[i]}" != - ]] && have "${pkg_cmd[i]}"; then
    note "$(short_path "$(command -v "${pkg_cmd[i]}")") was not installed with $(dot_pkg_manager "$route"), so it stays."
  fi
  local staged
  staged=$(mktemp)
  awk -v n="${pkg_line[i]}" 'NR != n' "$pkg_file" >"$staged"
  cat "$staged" >"$pkg_file"
  rm -f "$staged"
  echo "Removed $name from packages.txt. Commit and push it; other machines keep their copy."
}
