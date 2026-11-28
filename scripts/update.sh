# Upgrade what packages.txt lists for this system and this run picked (nothing else): Homebrew formulas and casks in
# one brew call each, then apt packages. Only tools their package manager installed are touched;
# later steps install what is missing. cargo crates upgrade in their install step (cargo install).
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step 'Homebrew update'
run brew update
# A broken package database is an error, not a list of missing tools.
brew list --formula -1 >/dev/null || die 'brew list failed; run brew doctor, then rerun.'
pkg_forget
formulas=() casks=() apt_packages=()
for ((i = 0; i < pkg_count; i++)); do
  if ! pkg_here "$i" || ! pkg_wanted "$i" || ! pkg_managed "$i"; then continue; fi
  route=$(pkg_route "$i")
  case "$route" in
    # Under the name Homebrew installed it as (python is python@3.13), once each.
    brew:*) formula=$(pkg_brew_name "${route#brew:}")
      case " ${formulas[*]-} " in *" $formula "*) ;; *) formulas+=("$formula") ;; esac ;;
    cask:*) casks+=("${route#cask:}") ;;
    apt:*) apt_packages+=("${route#apt:}") ;;
  esac
done
outdated=()
# brew outdated exits 1 when a named formula is outdated; only its list matters here.
if [[ ${#formulas[@]} -gt 0 ]]; then
  while IFS= read -r formula; do
    [[ -z "$formula" ]] || outdated+=("$formula")
  done < <(brew outdated --formula --quiet "${formulas[@]}")
fi
[[ ${#outdated[@]} -eq 0 ]] || run brew upgrade --formula "${outdated[@]}"
outdated_casks=()
if [[ ${#casks[@]} -gt 0 ]]; then
  while IFS= read -r cask; do
    [[ -z "$cask" ]] || outdated_casks+=("$cask")
  done < <(brew outdated --cask --quiet "${casks[@]}")
fi
[[ ${#outdated_casks[@]} -eq 0 ]] || run brew upgrade --cask "${outdated_casks[@]}"
upgraded="${outdated[*]-}${outdated_casks[*]:+ ${outdated_casks[*]}}"
upgraded=${upgraded# }
ok "${upgraded:+upgraded $upgraded}"
pkg_forget

if [[ ${#apt_packages[@]} -gt 0 ]]; then
  step 'apt update'
  note "Upgrading ${apt_packages[*]} with apt; sudo may ask for your password."
  run sudo apt-get update
  run sudo apt-get install -y --only-upgrade "${apt_packages[@]}"
  ok
fi
