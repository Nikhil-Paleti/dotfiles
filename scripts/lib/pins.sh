# Pinned tools: the ones packages.txt installs with mise:NAME, at the exact version in
# config/mise/config.toml, from the download and checksum in config/mise/mise.lock. mise itself is
# one file at a fixed version, fetched only when a pinned tool needs it. It never runs in your
# shell: each command is a link in ~/.local/share/dotfiles/bin, which config/shell/profile.sh puts
# first on PATH. Everything stays under ~/.local/share/dotfiles; a mise of your own isn't touched.
#
#   pins_path           put the link folder first on PATH for this run
#   pin_want NAME       the version config.toml names
#   pin_have NAME CMD   the version CMD's link points at, or nothing
#   pin_install NAME CMD  install it, check that it starts, then switch the link. If any part
#                       fails, says why, returns 1 and leaves the link as it was.
#   pins_tidy           drop links to tools packages.txt no longer pins, once another copy is there
# shellcheck disable=SC2154 # globals come from files the caller sources earlier
pins_home="${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles"
pins_bin="$pins_home/bin"
pins_config="$DOTFILES_ROOT/config/mise"
# mise's own release and the SHA-256 of each build, from SHASUMS256.txt in that release.
mise_version=2026.12.16
mise_builds='linux-x64    f3830b2dfbab0b7cf2c8272c7c3ab1ba0978e6fee0e23d34f674dd903b7fd4bf
linux-arm64  d0a22afb7d2be72cbdeb796dfe5de92c41a8d2515d37fcfeea45e7a85c6ed29a
macos-x64    0a8f74bf52edaf965f417638745ca232fc14485a468c7188810f0f0f3d7daed2
macos-arm64  0c1d488f8868b22feb41f5e246402d6c6286ed660af0eb9b3d09903016027980'
mise_url="https://github.com/jdx/mise/releases/download/v$mise_version"
mise_bin="$pins_home/mise-$mise_version"

pins_path() {
  local rest=":$PATH:"
  rest=${rest//":$pins_bin:"/:}
  rest=${rest#:}
  PATH="$pins_bin:${rest%:}"
}
pins_sha256() {
  if have sha256sum; then sha256sum "$1"; else shasum -a 256 "$1"; fi | awk '{ print $1 }'
}
# Fetch mise if this version isn't here yet; it lands under its final name only after the checksum.
pins_mise() {
  [[ ! -x "$mise_bin" ]] || return 0
  local platform arch want file dir
  case "$(uname -m)" in arm64|aarch64) arch=arm64 ;; *) arch=x64 ;; esac
  if [[ "$os" == Darwin ]]; then platform=macos-$arch; else platform=linux-$arch; fi
  want=$(awk -v p="$platform" '$1 == p { print $2 }' <<<"$mise_builds")
  file="mise-v$mise_version-$platform.tar.xz"
  dir="$_dotfiles_download_dir/mise"
  mkdir -p "$dir" "$pins_home" || return 1
  run curl --proto '=https' -fsSL --retry 2 --connect-timeout 20 "$mise_url/$file" -o "$dir/$file" || return 1
  if [[ "$(pins_sha256 "$dir/$file")" != "$want" ]]; then
    warn "The download of mise $mise_version has the wrong checksum, so it was not used."
    return 1
  fi
  run tar -xJf "$dir/$file" -C "$dir" mise/bin/mise || return 1
  # Copy to the target's own folder, then rename: a stopped run never leaves half a file there.
  cp "$dir/mise/bin/mise" "$mise_bin.new" && chmod 755 "$mise_bin.new" && mv -f "$mise_bin.new" "$mise_bin"
}
# mise with this repo's config (or the folder in pins_config) and nothing else of yours.
pins_run() {
  (
    cd "$pins_config" &&
      MISE_CONFIG_DIR=$pins_config MISE_GLOBAL_CONFIG_FILE=$pins_config/config.toml \
        MISE_SYSTEM_CONFIG_DIR=$pins_home/none MISE_CEILING_PATHS=$pins_config \
        MISE_DATA_DIR=$pins_home/tools MISE_CACHE_DIR=${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles/mise \
        MISE_STATE_DIR=$pins_home/state MISE_USE_VERSIONS_HOST_TRACK=false MISE_YES=1 \
        "$mise_bin" "$@"
  )
}
pin_want() {
  awk -v name="$1" -F'"' '{ key = $1; gsub(/[ \t=]/, "", key) } key == name { print $2; exit }' "$pins_config/config.toml"
}
# The version is the folder after the tool's name in the link: …/installs/neovim/0.13.0/….
pin_have() {
  local target
  [[ -x "$pins_bin/$2" ]] || return 0
  target=$(readlink "$pins_bin/$2" 2>/dev/null || true)
  case "$target" in "$pins_home/tools/installs/$1/"*) target=${target#"$pins_home/tools/installs/$1/"}; printf '%s' "${target%%/*}" ;; esac
}
# FILE starts on this system. An old Linux can lack the C library a build needs. A tool can bring
# its own check as pin_check_NAME.
pin_starts() {
  if declare -F "pin_check_$1" >/dev/null; then "pin_check_$1" "$2"; else "$2" --version; fi </dev/null >/dev/null 2>&1
}
# LazyVim needs Neovim 0.11.2+ with LuaJIT. Probe without user config, plugins, swap or ShaDa.
pin_check_neovim() {
  "$1" --headless -u NONE -i NONE --noplugin -n \
    -c 'lua if vim.fn.has("nvim-0.11.2") ~= 1 or type(jit) ~= "table" then os.exit(1) end' \
    -c 'qa!'
}
pin_install() {
  local name=$1 cmd=$2 want dir file found=''
  want=$(pin_want "$name")
  [[ -n "$want" ]] || { warn "$name has no version in config/mise/config.toml."; return 1; }
  if [[ "$(pin_have "$name" "$cmd")" == "$want" ]] && pin_starts "$name" "$pins_bin/$cmd"; then return 0; fi
  pins_mise || return 1
  run pins_run install --locked "$name" || return 1
  while IFS= read -r dir; do
    if [[ -x "$dir/$cmd" ]]; then found="$dir/$cmd"; break; fi
  done < <(pins_run bin-paths "$name" 2>/dev/null)
  [[ -n "$found" ]] || { warn "$name $want has no $cmd command."; return 1; }
  pin_starts "$name" "$found" || { warn "$name $want does not start on this system."; return 1; }
  mkdir -p "$pins_bin" || return 1
  # Every command it brings, the main one last. Each new link replaces the old one in one step.
  for file in "${found%/*}"/* "$found"; do
    if [[ -f "$file" && -x "$file" ]]; then
      ln -sf "$file" "$pins_bin/.${file##*/}.new" && mv -f "$pins_bin/.${file##*/}.new" "$pins_bin/${file##*/}" || return 1
    fi
  done
  hash -r
}
# CMD on PATH is one of our links.
pin_owns() { [[ "$(command -v "$1" 2>/dev/null)" == "$pins_bin/$1" ]]; }
pins_tidy() {
  local link target name i pinned other
  for link in "$pins_bin"/*; do
    [[ -L "$link" ]] || continue
    target=$(readlink "$link")
    case "$target" in "$pins_home/tools/installs/"*) ;; *) continue ;; esac
    name=${target#"$pins_home/tools/installs/"} name=${name%%/*} pinned=false
    for ((i = 0; i < pkg_count; i++)); do [[ "$(pkg_route "$i")" != "mise:$name" ]] || pinned=true; done
    [[ "$pinned" == false ]] || continue
    other=$(type -aP "${link##*/}" | grep -Fvx "$link" | head -n 1 || true)
    if [[ -n "$other" ]]; then
      rm -f "$link"
      detail "$name is no longer pinned; ${link##*/} is now $(short_path "$other")."
    fi
  done
  hash -r
}
