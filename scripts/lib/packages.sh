# packages.txt: every tool the installer manages (see the comment at its top). Source after
# scripts/lib/common.sh and scripts/platform.sh (os, login_shell), and scripts/discover.sh, which loads
# scripts/lib/pins.sh, before the functions here run.
#
#   pkg_load            read packages.txt into the pkg_* arrays below (dies on a bad line)
#   pkg_find NAME       set pkg_i to NAME's index; fails if NAME is not listed
#   pkg_route I         how tool I installs on this system (brew:jq, rustup, -, ...)
#   pkg_here I          tool I is installed on this system (has a route, and is for a shell dot
#                       sets up here: see shell_here in scripts/platform.sh)
#   pkg_optional I      tool I is installed only if you say yes when dot install asks (docker)
#   pkg_managed I       tool I is installed by its route (by Homebrew for brew:..., and so on)
#   pkg_version I       its installed version, from its package manager
#   pkg_install I       install tool I with its route
#   pkg_uninstall I     uninstall it with its route
#   pkg_group_here NAME [NAME] has a tool for this system
#   pkg_select NAME...  dot install NAME: only these tools and what they need (needs:)
#   pkg_wants NAME      tool NAME is part of this run (every tool, or the ones pkg_select chose)
#   install_group NAME  one dot install step: install every missing tool in [NAME]
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
pkg_file="$DOTFILES_ROOT/packages.txt"
# shellcheck disable=SC2034 # the group dot add and dot remove edit (scripts/dot/packages.sh)
pkg_added_group='Added tools'
pkg_count=0
pkg_group=() pkg_name=() pkg_cmd=() pkg_mac=() pkg_linux=() pkg_shell=() pkg_needs=() pkg_line=()
pkg_groups=()
# Every tool is part of the run unless pkg_select picks some; pkg_want marks those.
pkg_all=true
pkg_want=()

# ROUTE is a valid install route on OS (mac or linux).
pkg_check_route() {
  local name_re='^[A-Za-z0-9@+._/-]+$' name
  case "$1" in
    -|rustup|script) return 0 ;;
    brew:?*|cargo:?*|mise:?*) ;;
    cask:?*) [[ "$2" == mac ]] || return 1 ;;
    apt:?*) [[ "$2" == linux ]] || return 1 ;;
    *) return 1 ;;
  esac
  name=${1#*:}
  [[ "$name" =~ $name_re ]]
}

pkg_load() {
  local raw line name cmd mac linux shell needs rest word n=0 group='' header_re='^\[(.+)\]$' at i
  local needs_re='^needs:[A-Za-z0-9@+._-]+(,[A-Za-z0-9@+._-]+)*$'
  pkg_count=0 pkg_group=() pkg_name=() pkg_cmd=() pkg_mac=() pkg_linux=() pkg_shell=() pkg_needs=() pkg_line=()
  pkg_groups=()
  [[ -r "$pkg_file" ]] || die "Cannot read $pkg_file."
  while IFS= read -r raw || [[ -n "$raw" ]]; do
    n=$((n + 1))
    line=${raw%%#*}
    line="${line#"${line%%[![:space:]]*}"}"
    line="${line%"${line##*[![:space:]]}"}"
    [[ -n "$line" ]] || continue
    at="packages.txt line $n"
    if [[ "$line" =~ $header_re ]]; then
      group=${BASH_REMATCH[1]}
      pkg_groups+=("$group")
      continue
    fi
    shell='' needs='' rest=''
    read -r name cmd mac linux rest <<<"$line"
    [[ -n "$group" ]] || die "$at: put each tool under a [group] line."
    [[ -n "$linux" ]] ||
      die "$at: expected a tool, its command, how it installs on macOS and on Linux, then optionally bash or zsh and needs:a,b."
    for word in $rest; do
      case "$word" in
        bash|zsh) [[ -z "$shell" ]] || die "$at: give bash or zsh once."; shell=$word ;;
        needs:*)
          [[ -z "$needs" && "$word" =~ $needs_re ]] || die "$at: write what it needs once, as needs:a,b."
          needs=${word#needs:} ;;
        *) die "$at: after how it installs on Linux, only bash, zsh or needs:a,b can follow, not $word." ;;
      esac
    done
    pkg_check_route "$mac" mac || die "$at: $mac is not a way to install on macOS (see the top of packages.txt)."
    pkg_check_route "$linux" linux || die "$at: $linux is not a way to install on Linux (see the top of packages.txt)."
    ! pkg_find "$name" || die "$at: $name is listed twice."
    pkg_group+=("$group") pkg_name+=("$name") pkg_cmd+=("$cmd") pkg_mac+=("$mac") pkg_linux+=("$linux")
    pkg_shell+=("${shell:-any}") pkg_needs+=("$needs") pkg_line+=("$n")
    pkg_count=$((pkg_count + 1))
  done <"$pkg_file"
  for ((i = 0; i < pkg_count; i++)); do pkg_check_needs "$i"; done
}
# Each tool that tool I needs is listed too.
pkg_check_needs() {
  local need IFS=,
  for need in ${pkg_needs[$1]}; do
    [[ "$need" != "${pkg_name[$1]}" ]] || die "packages.txt line ${pkg_line[$1]}: ${pkg_name[$1]} needs itself."
    pkg_find "$need" || die "packages.txt line ${pkg_line[$1]}: ${pkg_name[$1]} needs $need, which is not listed."
  done
}

# shellcheck disable=SC2034 # pkg_i is read by the caller
pkg_find() {
  local i
  for ((i = 0; i < pkg_count; i++)); do
    if [[ "${pkg_name[i]}" == "$1" ]]; then pkg_i=$i; return 0; fi
  done
  return 1
}

# Pick tools for this run: each NAME and, in turn, every tool it needs.
pkg_select() {
  pkg_all=false
  local name
  for name in "$@"; do pkg_mark "$name"; done
}
pkg_mark() {
  local i need IFS=,
  pkg_find "$1" || die "$1 is not in packages.txt."
  i=$pkg_i
  [[ "${pkg_want[i]:-}" != true ]] || return 0
  pkg_want[i]=true
  for need in ${pkg_needs[i]}; do pkg_mark "$need"; done
  # cargo install needs Rust.
  [[ "$(pkg_route "$i")" != cargo:* ]] || pkg_mark rust
}
pkg_wanted() { [[ "$pkg_all" == true || "${pkg_want[$1]:-}" == true ]]; }
pkg_wants() { pkg_find "$1" && pkg_wanted "$pkg_i"; }
# The tools this run picked, in packages.txt order (empty when it is every tool).
pkg_selected() {
  local i out=()
  [[ "$pkg_all" != true ]] || return 0
  for ((i = 0; i < pkg_count; i++)); do [[ "${pkg_want[i]:-}" != true ]] || out+=("${pkg_name[i]}"); done
  printf '%s' "${out[*]-}"
}

pkg_route() { if [[ "$os" == Darwin ]]; then printf '%s' "${pkg_mac[$1]}"; else printf '%s' "${pkg_linux[$1]}"; fi; }
pkg_here() { [[ "$(pkg_route "$1")" != - ]] && shell_here "${pkg_shell[$1]}"; }
pkg_optional() { [[ "${pkg_name[$1]}" == docker ]]; }

# What each package manager has installed, read once per run (pkg_forget rereads it).
pkg_cache_ready=false
pkg_forget() { pkg_cache_ready=false; }
pkg_cache() {
  [[ "$pkg_cache_ready" != true ]] || return 0
  pkg_brew_formulas='' pkg_brew_casks='' pkg_cargo_list=''
  if have brew; then
    pkg_brew_formulas=$(brew list --formula --versions 2>/dev/null || true)
    [[ "$os" != Darwin ]] || pkg_brew_casks=$(brew list --cask --versions 2>/dev/null || true)
  fi
  if have cargo; then pkg_cargo_list=$(cargo install --list 2>/dev/null || true); fi
  pkg_cache_ready=true
}

# The "name version" line Homebrew lists for formula or cask NAME. An alias such as python is
# listed under its versioned name (python@3.13), so that counts when NAME itself isn't there.
pkg_brew_line() {
  awk -v f="${1##*/}" '$1 == f { print; found = 1; exit }
    index($1, f "@") == 1 && alt == "" { alt = $0 }
    END { if (!found && alt != "") print alt }' <<<"$2"
}
# The name Homebrew installed formula NAME under (see pkg_brew_line), or nothing.
pkg_brew_name() { pkg_cache; pkg_brew_line "$1" "$pkg_brew_formulas" | awk '{ print $1 }'; }

# The installed version of tool I from its package manager, or nothing.
pkg_version() {
  local route name
  route=$(pkg_route "$1") name=${route#*:}
  pkg_cache
  case "$route" in
    brew:*) pkg_brew_line "$name" "$pkg_brew_formulas" | awk '{ print $NF }' ;;
    cask:*) pkg_brew_line "$name" "$pkg_brew_casks" | awk '{ print $NF }' ;;
    apt:*) dpkg-query -W -f='${db:Status-Status} ${Version}\n' "$name" 2>/dev/null | awk '$1 == "installed" { print $2 }' ;;
    cargo:*) awk -v c="$name" '$1 == c { v = $2; sub(/^v/, "", v); sub(/:$/, "", v); print v; exit }' <<<"$pkg_cargo_list" ;;
    mise:*) pin_have "$name" "${pkg_cmd[$1]}" ;;
    rustup) if have cargo; then cargo --version | awk '{ print $2 }'; fi ;;
  esac
}
pkg_managed() { [[ -n "$(pkg_version "$1")" ]]; }

pkg_install() {
  local route name
  route=$(pkg_route "$1") name=${route#*:}
  pkg_forget
  case "$route" in
    brew:*) run brew install "$name" ;;
    cask:*) run brew install --cask "$name" ;;
    apt:*)
      have sudo || die "sudo is required to install $name with apt."
      note "Installing $name with apt; sudo may ask for your password."
      # A fresh system may have no package lists yet.
      apt-cache show "$name" >/dev/null 2>&1 || run sudo apt-get update
      run sudo apt-get install -y "$name" ;;
    cargo:*)
      have cargo || die "cargo is required to install $name; run dot install to install Rust first."
      run cargo install --locked "$name" ;;
    *) die "${pkg_name[$1]} installs with $route, which only dot install does." ;;
  esac
}

pkg_uninstall() {
  local route name
  route=$(pkg_route "$1") name=${route#*:}
  pkg_forget
  case "$route" in
    brew:*) run brew uninstall "$name" ;;
    cask:*) run brew uninstall --cask "$name" ;;
    apt:*) note "Removing $name with apt; sudo may ask for your password."; run sudo apt-get remove -y "$name" ;;
    cargo:*) run cargo uninstall "$name" ;;
    *) return 1 ;;
  esac
}

# The command a freshly installed tool I put on PATH, for a dot add without --cmd: the tool's own
# name if that runs, else the first program its package installed, else -.
pkg_guess_cmd() {
  local route name found=''
  route=$(pkg_route "$1") name=${route#*:}
  if have "${pkg_name[$1]}"; then printf '%s' "${pkg_name[$1]}"; return; fi
  case "$route" in
    brew:*) found=$(brew list --formula "$name" 2>/dev/null | grep -E '/bin/[^/]+$' | head -n 1 || true) ;;
    apt:*) found=$(dpkg -L "$name" 2>/dev/null | grep -E '/s?bin/[^/]+$' | head -n 1 || true) ;;
    cargo:*)
      found=$(awk -v c="$name" '$1 == c { take = 1; next } /^[^ ]/ { take = 0 } take && NF { print $1; exit }' \
        <<<"$(cargo install --list 2>/dev/null)") ;;
  esac
  if [[ -n "$found" ]]; then printf '%s' "${found##*/}"; else printf -- '-'; fi
}

# [GROUP] has a tool for this system.
pkg_group_here() {
  local i
  for ((i = 0; i < pkg_count; i++)); do
    [[ "${pkg_group[i]}" != "$1" ]] || ! pkg_here "$i" || return 0
  done
  return 1
}

# Bring pinned tool I to its version. If that fails, the copy already here stays in use, whatever it
# is; with none, Homebrew's formula of the same name is installed. pin_done says what changed.
pkg_install_pin() {
  local route name=${pkg_name[$1]} cmd=${pkg_cmd[$1]} before want
  route=$(pkg_route "$1")
  before=$(pin_have "${route#mise:}" "$cmd") want=$(pin_want "${route#mise:}") pin_done=''
  if pin_install "${route#mise:}" "$cmd"; then
    [[ "$before" == "$want" ]] || pin_done="$name $want"
    return 0
  fi
  if have "$cmd"; then
    warn "Could not install $name $want; still using $(short_path "$(command -v "$cmd")")."
  else
    warn "Could not install $name $want; installing Homebrew's instead."
    run brew install "$name"
    have "$cmd" || die "$cmd is not on PATH after installing $name with Homebrew."
    pin_done="$name from Homebrew"
  fi
}

# Install every tool in [GROUP] that is missing here and part of this run (none: no step). A command already on PATH is reused, as
# is anything its package manager already has. cargo install also upgrades a crate it has. A pinned
# tool (mise:NAME) is moved to its version whatever else is there.
install_group() {
  local group=$1 i cmd route installed=() any=false
  for ((i = 0; i < pkg_count; i++)); do
    if [[ "${pkg_group[i]}" != "$group" ]] || ! pkg_here "$i" || ! pkg_wanted "$i"; then continue; fi
    # rustup and script tools have their own steps.
    case "$(pkg_route "$i")" in rustup|script) ;; *) any=true ;; esac
  done
  [[ "$any" == true ]] || return 0
  step "$group"
  for ((i = 0; i < pkg_count; i++)); do
    if [[ "${pkg_group[i]}" != "$group" ]] || ! pkg_here "$i" || ! pkg_wanted "$i"; then continue; fi
    route=$(pkg_route "$i") cmd=${pkg_cmd[i]}
    case "$route" in rustup|script) continue ;; esac
    if [[ "$route" == mise:* ]]; then
      pkg_install_pin "$i"
      [[ -z "$pin_done" ]] || installed+=("$pin_done")
      continue
    fi
    if pkg_managed "$i"; then
      [[ "$route" != cargo:* ]] || run cargo install --locked "${route#cargo:}"
      continue
    fi
    # Our own link to a tool that is no longer pinned doesn't count; pins_tidy drops it after this.
    if [[ "$cmd" != - ]] && have "$cmd" && ! pin_owns "$cmd"; then detail "$cmd: already installed"; continue; fi
    pkg_install "$i"
    [[ "$cmd" == - ]] || have "$cmd" ||
      die "$cmd is not on PATH after installing ${pkg_name[i]} ($route); resolve package-manager conflicts and retry."
    installed+=("${pkg_name[i]}")
  done
  ok "${installed[*]:+installed ${installed[*]}}"
}
