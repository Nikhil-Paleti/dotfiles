# Docker, to run containers. On Ubuntu and Debian (WSL too): Docker Engine with the compose and
# buildx plugins, from Docker's own apt repo, set up as docs.docker.com/engine/install says, with
# its signing key checked against Docker's published fingerprint. On macOS: OrbStack, which
# gives the same docker and docker compose commands, from orbstack.dev's own download, checked
# as signed by OrbStack's developer, copied to /Applications and opened once to set itself up.
# It asks first (y/N), only on a terminal. On Linux it uses sudo, and it adds you to the docker
# group, which can do anything root can. A docker already on PATH (a work machine's own, Docker
# Desktop's WSL integration, Podman's docker) is left as it is, and so is a machine with Docker
# Desktop, OrbStack, or another Docker or container package installed. A no is remembered on
# this machine; dot install docker asks again.
# shellcheck disable=SC2154 # globals come from files scripts/setup.sh sources earlier
step Docker
docker_declined="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/docker-declined"
# Docker's release key (docs.docker.com/engine/install/ubuntu, "Verify the key fingerprint").
docker_key_fpr=9DC858229FC7DD38854AE2D88D81803C0EBFCD88
# OrbStack's developer (Orbital Labs) Team ID, which signs OrbStack.app.
orbstack_team=HUAQ24HBR6
# "29.1.2" from docker --version, or where docker is when that says nothing.
docker_version() {
  local v
  v=$(docker --version 2>/dev/null || true) v=${v#Docker version } v=${v%%,*}
  printf '%s' "${v:-$(short_path "$(command -v docker)")}"
}
# docker_ask LINE... QUESTION: on a terminal, print the lines, then ask QUESTION [y/N]. A no is
# remembered; dot install docker asks even after one.
docker_ask() {
  if [[ ! -t 0 || ! -t 1 ]]; then skip 'not a terminal; to install: dot install docker'; return 1; fi
  if [[ "$pkg_all" == true && -e "$docker_declined" ]]; then skip 'you said no before; to install: dot install docker'; return 1; fi
  _dotfiles_clear
  [[ $# -lt 2 ]] || printf '%s\n' "${@:1:$#-1}"
  printf '%s [y/N] ' "${!#}"
  local reply=''
  read -r reply || true
  case "$reply" in
    y|Y|yes|Yes|YES) rm -f -- "$docker_declined"; return 0 ;;
  esac
  mkdir -p "$(dirname "$docker_declined")"
  : >"$docker_declined"
  skip 'you said no; to install later: dot install docker'
  return 1
}

docker_linux() {
  local distro='' suite='' arch key gnupg fpr pkg conflicts=() source_file listed
  # Docker's repo for this release: Ubuntu and its derivatives use Ubuntu's codename.
  # shellcheck disable=SC1091 # the system's own file
  read -r distro suite < <(. /etc/os-release
    if [[ "${ID:-}" == ubuntu || -n "${UBUNTU_CODENAME:-}" ]]; then echo "ubuntu ${UBUNTU_CODENAME:-${VERSION_CODENAME:-}}"
    elif [[ "${ID:-}" == debian ]]; then echo "debian ${VERSION_CODENAME:-}"; fi) || true
  if [[ -z "$distro" || -z "$suite" ]]; then
    skip "Docker's apt repo is for Ubuntu and Debian; see docs.docker.com/engine/install"; return
  fi
  # WSL with Docker Desktop on Windows: Docker says not to run a second engine inside WSL.
  if [[ "$kernel_release" == *[Mm]icrosoft* ]] &&
    { [[ -d /mnt/wsl/docker-desktop ]] || [[ -e '/mnt/c/Program Files/Docker/Docker/Docker Desktop.exe' ]]; }; then
    skip 'Docker Desktop is on Windows; turn on WSL integration for this distro in its settings'; return
  fi
  # Packages that clash with Docker's own; apt would remove them to install it, so stop instead.
  for pkg in docker.io docker-compose docker-compose-v2 docker-doc docker-buildx podman-docker containerd runc; do
    if dpkg-query -W -f='${db:Status-Status}\n' "$pkg" 2>/dev/null | grep -qx installed; then conflicts+=("$pkg"); fi
  done
  if [[ ${#conflicts[@]} -gt 0 ]]; then
    skip "${conflicts[*]} installed, which Docker's packages replace"
    note "To use Docker's: sudo apt-get remove ${conflicts[*]}, then dot install docker."
    return
  fi
  have sudo || { fail 'sudo is required to install Docker'; return; }
  docker_ask 'This uses sudo, and adds you to the docker group, which can do anything root can.' \
    "Install Docker Engine (docker and docker compose) from Docker's apt repo, download.docker.com?" || return 0
  arch=$(dpkg --print-architecture)
  # Reuse a Docker repo set up before (by hand, say); two with different keys break apt.
  listed=$(grep -rlsF download.docker.com /etc/apt/sources.list /etc/apt/sources.list.d | head -n 1 || true)
  if [[ -z "$listed" ]]; then
    have gpg || { fail 'gpg is needed to check the key; sudo apt-get install gnupg, then dot install docker'; return; }
    key="$_dotfiles_download_dir/docker.asc" gnupg="$_dotfiles_download_dir/gnupg"
    run curl --proto '=https' --tlsv1.2 -fsSL "https://download.docker.com/linux/$distro/gpg" -o "$key" ||
      { fail "couldn't download Docker's key"; return; }
    mkdir -m 700 "$gnupg"
    fpr=$(GNUPGHOME=$gnupg gpg --batch --show-keys --with-colons "$key" 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
    if [[ "$fpr" != "$docker_key_fpr" ]]; then
      fail "Docker's key has fingerprint ${fpr:-none}, not $docker_key_fpr; nothing installed"; return
    fi
    note "Installing Docker with apt; sudo may ask for your password."
    source_file="Types: deb
URIs: https://download.docker.com/linux/$distro
Suites: $suite
Components: stable
Architectures: $arch
Signed-By: /etc/apt/keyrings/docker.asc"
    if ! run sudo install -m 0755 -d /etc/apt/keyrings ||
      ! run sudo install -m 0644 "$key" /etc/apt/keyrings/docker.asc ||
      ! printf '%s\n' "$source_file" | run sudo tee /etc/apt/sources.list.d/docker.sources >/dev/null; then
      fail "couldn't add Docker's apt repo"; return
    fi
  else
    note "Installing Docker with apt, from the Docker repo already in $listed; sudo may ask for your password."
  fi
  # --no-remove: stop rather than let apt remove anything to make room.
  if ! run sudo apt-get update || ! run sudo apt-get install -y --no-remove \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin; then
    fail "apt couldn't install Docker"; return
  fi
  local user group_note=''
  user=$(id -un)
  if ! id -nG "$user" | tr ' ' '\n' | grep -qx docker; then
    if run sudo usermod -aG docker "$user"; then
      group_note='; log out and back in (WSL: wsl --shutdown) to use docker without sudo'
    else
      warn "Couldn't add $user to the docker group; docker needs sudo until you do: sudo usermod -aG docker $user"
    fi
  fi
  ok "$(docker_version)$group_note"
  # Without systemd (WSL's default) nothing starts the engine at boot.
  [[ -d /run/systemd/system ]] ||
    note 'This system has no systemd, so start Docker after each boot: sudo service docker start' \
      'or turn systemd on for WSL: add [boot] systemd=true to /etc/wsl.conf, then wsl --shutdown.'
}

docker_mac() {
  local app arch dmg mnt team version installed=false
  for app in /Applications/OrbStack.app "$HOME/Applications/OrbStack.app"; do
    if [[ -d "$app" ]]; then ok "OrbStack is installed; open it once and docker works in a new terminal"; return; fi
  done
  for app in /Applications/Docker.app "$HOME/Applications/Docker.app"; do
    if [[ -d "$app" ]]; then skip 'Docker Desktop is installed; open it and docker works in a new terminal'; return; fi
  done
  if [[ ! -w /Applications ]]; then skip "can't write to /Applications; an admin account can run dot install docker"; return; fi
  docker_ask "OrbStack runs docker and docker compose, and it's free for personal use. It goes in" \
    '/Applications and opens once to set itself up, which may ask for your password.' \
    'Install OrbStack from orbstack.dev?' || return 0
  case "$(uname -m)" in arm64) arch=arm64 ;; *) arch=amd64 ;; esac
  dmg="$_dotfiles_download_dir/OrbStack.dmg" mnt="$_dotfiles_download_dir/orbstack-dmg"
  run curl --proto '=https' --tlsv1.2 -fsSL "https://orbstack.dev/download/stable/latest/$arch" -o "$dmg" ||
    { fail "couldn't download OrbStack"; return; }
  mkdir "$mnt"
  # stdin closed: a disk image that wants a license accepted fails here rather than agreeing.
  run hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$dmg" </dev/null ||
    { fail "couldn't open OrbStack's disk image"; return; }
  app="$mnt/OrbStack.app"
  team=$(codesign -dv "$app" 2>&1 | sed -n 's/^TeamIdentifier=//p' || true)
  if [[ ! -d "$app" ]]; then
    fail 'no OrbStack.app in the download; nothing installed'
  elif ! run codesign --verify --deep --strict "$app" || [[ "$team" != "$orbstack_team" ]]; then
    fail "OrbStack.app is not signed by OrbStack's developer (team ${team:-none}, not $orbstack_team); nothing installed"
  elif run ditto "$app" /Applications/OrbStack.app; then
    installed=true
  else
    fail "couldn't copy OrbStack to /Applications"
  fi
  run hdiutil detach -quiet "$mnt" || run hdiutil detach -quiet -force "$mnt" || warn "Couldn't eject $mnt."
  [[ "$installed" == true ]] || return 0
  version=$(defaults read /Applications/OrbStack.app/Contents/Info.plist CFBundleShortVersionString 2>/dev/null || true)
  open /Applications/OrbStack.app || true
  ok "OrbStack${version:+ $version}; finish its setup window, then docker works in a new terminal"
}

if have docker; then
  ok "$(docker_version)"
elif [[ "$os" == Darwin ]]; then
  docker_mac
else
  docker_linux
fi
