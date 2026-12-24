# Dotfiles

LazyVim and shell tools, set up by the `dot` command.
Works on macOS and Debian/Ubuntu Linux, including WSL2 (ARM64 and x86_64).

## Install

On macOS, run `xcode-select --install` and let it finish first.

```sh
git clone https://github.com/Nikhil-Paleti/dotfiles.git ~/dotfiles
bash ~/dotfiles/install.sh     # links the dot command, nothing else
~/.local/bin/dot install       # installs every tool and config
```

Then open a new terminal. On a new machine, run `atuin import auto` to bring
in your shell history.

## The dot command

`install.sh` links `dot` into `~/.local/bin`, so it works from any folder.

```sh
dot install                 # pull this repo, install and upgrade every tool and config
dot install neovim          # just Neovim and the tools it needs
dot upgrade                 # move the pinned tools to their newest versions
dot list                    # every tool and whether it's installed here
dot add jq                  # install a new tool and add it to packages.txt
dot remove jq               # uninstall it and take it off the list
dot jj init                 # turn this git checkout into a colocated jj repo
dot jj trim                 # keep only trunk and your branches (and no tags) from origin
dot doctor                  # check every piece and say what's broken
dot version                 # version here and the last installs
dot --help                  # every command; dot jj --help for one
```

`dot update` is another name for `dot install`.

`dot jj init` runs `jj git init --colocate`. jj can't handle Git LFS, so in a
repo with LFS files it first turns them back into pointers, after asking y/N.
It refuses if an LFS file has uncommitted changes. `git lfs pull` brings the
files back, but jj would then see them as edits, so do asset work and pushes
in a normal git checkout.

`dot jj trim` speeds up jj in a repo whose server has tens of thousands of
branches. It deletes this repo's copies of origin's branches except trunk
(origin's default branch, like `develop` or `main`) and every branch or
bookmark you have here, after asking y/N. The server keeps them all. Fetches
then bring only trunk; `jj git fetch --tracked`, or `F` in rift, brings your
branches too, and `W` in rift still finds any branch by name.

In a colocated jj repo (jj 0.44+) it also deletes this repo's copies of
origin's tags, which slow every jj command the same way. It writes a backup
first (in `.git/dot-jj-trim`), keeps tags of your own, stops jj tracking
origin's tags so no `jj git push` can delete them on the server, and sets
fetches to bring no tags. In a fresh git clone that jj has never fetched
into, it reads origin's tags with `git ls-remote` (which only reads) and
deletes only copies whose name and commit match. Nothing is ever pushed or
written to the server. jj then hides commits only those tags reach, like
old release history. It prints the exact undo; `jj git fetch --tag NAME` gets
one tag back.

## Packages

Every tool is one line in [packages.txt](packages.txt): its command, how it
installs on macOS and on Linux (Homebrew, a cask, apt, cargo, pinned, or its
own step like rustup), and what it needs, like `needs:git,rust` for scout.
`dot install <tool>` installs those first.

- `dot add <tool>` installs the Homebrew formula of that name and adds it
  under `[Added tools]`. Other routes: `dot add --help`.
- Commit and push `packages.txt`. `dot install` on another machine installs
  the new tool and keeps it upgraded.
- `dot remove` only takes out tools you added. Other machines keep their copy.
- `mise:NAME` pins a tool to the version in
  [config/mise/config.toml](config/mise/config.toml) on every machine.

## Update

```sh
dot install
```

The install command also updates. It moves this repo and the scout and rift
checkouts to `origin/main`, even after a history rewrite (this repo is left
as it is, with a note, if it has uncommitted edits or commits not on main),
upgrades the tools, and moves Neovim to the version in
`config/mise/config.toml` and every Neovim plugin to the one in
`config/nvim/lazy-lock.json`. After `dot upgrade` or `:Lazy update`, commit the
files it changed so your other machines get the same versions. Add `--verbose`
to see every command.

> [!WARNING]
> Each run replaces `~/.config/nvim`. Edit the config in this repo, not the
> installed copy.

## Versions

Every commit on main that passes CI gets a dated version, like
`v2026.11.27.1`, and a [release](https://github.com/Nikhil-Paleti/dotfiles/releases)
that lists what changed.

```sh
dot version
```

If a change breaks something, revert it on main and run `dot install` again.

## What gets installed

| Part           | macOS             | Linux          | WSL2              |
| -------------- | ----------------- | -------------- | ----------------- |
| Packages       | Homebrew          | Homebrew       | Homebrew          |
| Neovim         | pinned version    | pinned version | pinned version    |
| System deps    | Xcode CLT, by you | apt, with sudo | apt, with sudo    |

| Group      | Tools                                                  |
| ---------- | ------------------------------------------------------ |
| Core       | git, jj, gh, curl, bazelisk                            |
| Editor     | Neovim (LazyVim), tree-sitter CLI                      |
| Search     | ripgrep, fd, fzf, [scout][scout]                       |
| Git        | [rift][rift] (diffs, status, history; git and jj)      |
| Shell      | zsh, Atuin, Starship, zoxide                           |
| zsh        | zsh-autosuggestions, zsh-syntax-highlighting           |
| Languages  | Python, uv, Node.js, npm, Rust via [rustup][rustup]    |
| Formatters | StyLua, shfmt, ShellCheck, Ruff                        |
| Containers | Docker (OrbStack on macOS), only if you say yes        |

The list is [packages.txt](packages.txt). A tool already installed another
way is reused, not upgraded. zsh comes from apt on Linux; macOS has it.
Your login shell changes only if you say yes when `dot install` asks.
Pinned Neovim needs Ubuntu 22.04 or newer; an older one keeps Homebrew's.

**Docker:** on Ubuntu and Debian (WSL too), `dot install` asks once (y/N) to
install Docker Engine and `docker compose` from Docker's own apt repo. It
needs sudo and adds you to the `docker` group, which can act as root; log out
and back in after. A `docker` already on PATH, Docker Desktop on Windows, or
apt's own `docker.io` or `runc` means it changes nothing. On macOS it asks the same way to install
[OrbStack][orbstack] from its own download (free for personal use), which
gives the same `docker` and `docker compose`; open it once to finish setup.
An OrbStack or Docker Desktop already there means it changes nothing. A no is
remembered; `dot install docker` asks again.

## Neovim

- **Theme:** Carbonfox on pure black. Accent colors are `pop` in
  `lua/plugins/carbonfox.lua`.
- **Start screen:** a random pixel-art scene from [scenery][scenery], the
  folder's recent files and the repo status. Set `vim.g.dashboard_scene` to always show one.
- **Languages:** Python ([ty][ty]; `NVIM_PYTHON_LSP=pyright` for Pyright),
  Rust ([rustaceanvim][rustaceanvim] with rustup's `rust-analyzer`), markdown
  and Bazel.
- **Formatting:** nothing on save. Use `Space c f`.
- **Status bar:** the jj bookmark and change, or the git branch and commit.
- **Clipboard:** yanks reach your terminal's clipboard over OSC 52, also over
  SSH. Paste with the terminal's paste key.
- **Code search:** [scout][scout] indexes a git repo when you open it, then
  LazyVim's search and find-file keys use it. Queries follow Google Code
  Search syntax (`scout --help`). Each install builds scout's `main`.
- **Git and jj:** [rift][rift] replaces diffview. `Space g s` is its status
  view (stage files, hunks or lines, then commit; in jj, squash or split),
  `Space g d` picks what to compare, `Space g g` the commit
  graph, `Space g b` branches with push and fetch, `Space g S` stashes (in jj,
  `Space g o` opens the op log instead) and `Space g f` the file's history.
  `Space g p` lists pull requests to review: `o` your open ones, `c` your
  closed ones, `r` review requests, `a` all open (GitHub or your work's GitHub
  Enterprise, through `gh`; run `gh auth login --hostname <host>` once).
  `Space g i` lists issues to read, comment on or close: `o` yours, `c` your
  closed ones, `m` assigned to you, `a` all open, `A` all closed. `?` lists a
  view's keys. These replace LazyVim's git keys. Of LazyVim's, only
  `Space g h` (gitsigns' hunks) stays; Lazygit, browse and hunk-picker keys
  are gone.
  `rift`, `rift log` or `rift main` in the terminal opens Neovim straight into
  a view. Each install pulls rift's `main`.
- **A repo on another machine:** `:Ferry` ([ferry][ferry]) edits it from the
  Neovim on this one, so typing never waits for ssh.
- **GitHub:** run `gh auth login` once, then `:Octo pr list`.

## Shell

- **History:** [Atuin][atuin], local only, no sync. Commands that Claude Code
  or Codex run are kept apart; `atuin search --author '$all-agent'` shows
  them.
- **zsh:** set up on every machine, Mac and Linux, whatever your login shell
  is. When it isn't your login shell yet, `dot install` asks once (y/N) to
  switch it with `chsh`, which may ask for your password. A no is remembered
  on that machine; `chsh -s "$(command -v zsh)"` switches any time.
- **Suggestions:** zsh-autosuggestions and zsh-syntax-highlighting on zsh.
  bash uses its own line editor, so typing stays fast.
- **Folders:** [zoxide][zoxide] adds `z` and `zi`. `cd` is unchanged.
- **Prompt:** [Starship][starship], showing the jj change and bookmark in jj
  repos.
- **Editor:** `jj`, `git` and `gh` open Neovim.

The shell setup lives in [config/shell](config/shell): `init.zsh` and
`init.bash`, plus `profile.sh` for Homebrew in login shells. Edit it there.
`dot` adds one line to `~/.zshrc`, and to `~/.bashrc` when bash is your login
shell, and one to each login profile, that sources it. `~/.zshenv` gets one
too, for `env.zsh`. Nothing else in those files is touched. Each tool loads
only if it's installed.

Lines an older `dot` wrote into those files are taken out on the next
`dot install`, and the file is backed up to
`~/.local/state/dotfiles/backups` first.

## Troubleshooting

- **A new command isn't found:** open a new terminal, or run the `eval` line
  `dot install` prints.
- **Icons show as boxes:** use a [Nerd Font][nerdfont] in your terminal. On
  Windows Terminal, set it for the WSL profile under
  [Appearance > Font face][wt-font].
- **Something stopped working:** run `dot doctor`; each ✗ line says what to do.
- **A step failed:** fix what it reports and rerun. `--verbose` shows the full
  output.

Ideas not set up yet are in [canexplore.md](canexplore.md).

[atuin]: https://atuin.sh/
[nerdfont]: https://www.nerdfonts.com/
[rustaceanvim]: https://github.com/mrcjkb/rustaceanvim
[ty]: https://docs.astral.sh/ty/
[rustup]: https://rustup.rs/
[scout]: https://github.com/Nikhil-Paleti/scout
[rift]: https://github.com/Nikhil-Paleti/rift
[ferry]: https://github.com/Nikhil-Paleti/ferry
[scenery]: https://github.com/Nikhil-Paleti/scenery
[orbstack]: https://orbstack.dev/
[starship]: https://starship.rs/
[wt-font]: https://learn.microsoft.com/en-us/windows/terminal/customize-settings/profile-appearance#font-face
[zoxide]: https://github.com/ajeetdsouza/zoxide
