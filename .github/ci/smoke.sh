#!/usr/bin/env bash
# CI smoke checks after install.sh and dot install: the key tools run, the repo configs landed, scout searches
# from the shell and through its Neovim plugin, and new interactive shells (the login shell from
# SHELL, and zsh) find the tools on PATH.
set -euo pipefail
repo="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
config_home="${XDG_CONFIG_HOME:-$HOME/.config}"
atuin_config="${ATUIN_CONFIG_DIR:-$HOME/.atuin}/config.toml"

# Each CI step is a fresh shell, so load Homebrew the way dot install finds it.
for prefix in /opt/homebrew /usr/local /home/linuxbrew/.linuxbrew; do
  if [[ -x "$prefix/bin/brew" ]]; then eval "$("$prefix/bin/brew" shellenv)"; break; fi
done
. "$repo/config/shell/profile.sh"
command -v brew >/dev/null || { echo 'brew not found after install.' >&2; exit 1; }

echo '--- Tools'
nvim --version | head -n 1
# Neovim is the pinned one (config/mise/config.toml), and a new shell finds it before any other.
pinned=$(sed -n 's/^neovim = "\([0-9].*\)"$/\1/p' "$repo/config/mise/config.toml")
[[ "$(command -v nvim)" == "${XDG_DATA_HOME:-$HOME/.local/share}/dotfiles/bin/nvim" && "$(nvim --version | head -n 1)" == "NVIM v$pinned" ]] ||
  { echo "nvim is $(command -v nvim), $(nvim --version | head -n 1), not the pinned $pinned." >&2; exit 1; }
"$repo/bin/dot" list | grep -E "neovim .* $pinned, pinned$" || { echo 'dot list does not show the pinned Neovim.' >&2; exit 1; }
atuin --version
starship --version | head -n 1
zoxide --version
scout version
rift --help | head -n 1

echo '--- Configs'
cmp "$repo/config/nvim/init.lua" "$config_home/nvim/init.lua"
cmp "$repo/config/atuin/config.toml" "$atuin_config"
cmp "$repo/config/starship/starship.toml" "${STARSHIP_CONFIG:-$config_home/starship.toml}"
# CI has no sync server or credentials; the repo config must keep sync off.
grep -Eq '^auto_sync[[:space:]]*=[[:space:]]*false' "$atuin_config"
echo 'Neovim, Atuin and Starship configs match the repo; Atuin sync is off.'

echo '--- scout'
# Throwaway repos and index cache. The cache path stays short: the indexer's socket lives in
# it, and socket paths are capped near 104 characters (macOS's mktemp folders are long).
scout_tmp=$(mktemp -d)
export SCOUT_CACHE_DIR
SCOUT_CACHE_DIR=$(mktemp -d /tmp/scout.XXXXXX)
new_repo() {
  mkdir -p "$1/src"
  printf '%s\n' 'int hello_world(void) { return 1; }' 'int main() { return hello_world(); }' \
    > "$1/src/a.c"
  git init -q "$1"
}
# The CLI indexes a repo and finds both hits and the definition.
new_repo "$scout_tmp/repo"
scout build --quiet --root "$scout_tmp/repo"
hits=$(scout search --root "$scout_tmp/repo" -F hello_world)
printf '%s\n' "$hits"
[[ $(grep -c '^src/a.c:' <<<"$hits") -eq 2 ]] || { echo 'scout did not find both hits.' >&2; exit 1; }
scout search --root "$scout_tmp/repo" 'sym:hello_world' | grep -q '^src/a.c:1:.*\[function\]' ||
  { echo 'scout did not find the definition.' >&2; exit 1; }
# The Neovim plugin loads from dot install's scout checkout and uses the build in it.
scout_dir="$repo/modules/scout"
# The installed Neovim config knows where this repo is (written by scripts/install/lazyvim.sh).
grep -Fq "$repo" "$config_home/nvim/lua/dotfiles_root.lua" ||
  { echo 'The installed Neovim config does not point at this repo.' >&2; exit 1; }
git -C "$scout_dir" log -1 --format='scout checkout: %h %s'
# Opening Neovim in a repo with no index indexes it, with the same opts as the plugin spec. The
# check runs on VimEnter, as lazy.nvim's VeryLazy does: setup comes after startup.
new_repo "$scout_tmp/fresh"
cat > "$scout_tmp/check.lua" <<'LUA'
local plugin, repo = vim.env.SCOUT_PLUGIN, vim.env.SCOUT_REPO
vim.opt.rtp:prepend(plugin)
vim.cmd("runtime plugin/scout.lua")
vim.cmd("cd " .. vim.fn.fnameescape(repo))
require("scout").setup({ route_lazyvim_keys = false })
local util = require("scout.util")
local bin = util.bin()
if bin ~= plugin .. "/target/release/scout" then
  io.stderr:write("scout plugin: expected the checkout's build, got " .. tostring(bin) .. "\n")
  vim.cmd("cq!")
end
local root = util.git_root()
local function indexed()
  local ok, st = pcall(vim.json.decode, vim.fn.system({ bin, "status", "--json", "--root", root }))
  return ok and type(st) == "table" and st.indexed == true
end
local done = vim.wait(30000, indexed, 200)
io.stdout:write(("scout plugin: binary %s, indexed on open: %s\n"):format(bin, tostring(done)))
if done then
  vim.cmd("Scout hello_world")
  done = vim.wait(10000, function() return #vim.fn.getqflist() == 2 end, 50)
  io.stdout:write(("scout plugin: %d quickfix hits\n"):format(#vim.fn.getqflist()))
end
vim.fn.system({ bin, "stop", "--root", root })
vim.cmd(done and "qa!" or "cq!")
LUA
SCOUT_PLUGIN="$scout_dir" SCOUT_REPO="$scout_tmp/fresh" \
  nvim --headless -u NONE -i NONE -c "au VimEnter * ++once ++nested luafile $scout_tmp/check.lua" </dev/null ||
  { echo 'The scout Neovim plugin did not index on open or could not search.' >&2; exit 1; }
rm -rf "$scout_tmp" "$SCOUT_CACHE_DIR"
unset SCOUT_CACHE_DIR

echo '--- rift'
# The rift command is dot install's link into its checkout, and the plugin loads from there.
rift_dir="$repo/modules/rift"
git -C "$rift_dir" log -1 --format='rift checkout: %h %s'
[[ "$(readlink "$(command -v rift)")" == "$rift_dir/bin/rift" ]] ||
  { echo "rift on PATH is not the link into $rift_dir." >&2; exit 1; }
nvim --headless -u NONE -i NONE --cmd "set rtp^=$rift_dir" -c 'runtime plugin/rift.lua' \
  -c 'if exists(":Rift") != 2 | cquit | endif' -c 'qa!' </dev/null ||
  { echo 'The rift Neovim plugin did not load.' >&2; exit 1; }
echo 'rift plugin loads from the checkout.'

echo '--- Status bar branch'
# lua/repo_head.lua (the status bar's branch) in a git repo on a branch, a jj repo with a
# bookmark, and a folder outside any repo. It loads alone, without the plugins.
head_tmp=$(mktemp -d)
mkdir -p "$head_tmp/git" "$head_tmp/jj" "$head_tmp/plain"
git init -q -b trunk "$head_tmp/git"
git -C "$head_tmp/git" -c user.name=ci -c user.email=ci@example.invalid commit -q --allow-empty -m init
(cd "$head_tmp/jj" && jj git init --colocate >/dev/null 2>&1 && jj bookmark create topic -r @ >/dev/null 2>&1)
cat > "$head_tmp/check.lua" <<'LUA'
vim.opt.rtp:prepend(vim.env.NVIM_CONFIG)
local head = require("repo_head")
local function text_in(dir, want_empty)
  vim.cmd("cd " .. vim.fn.fnameescape(dir))
  vim.wait(5000, function() return want_empty or head.get() ~= "" end, 50)
  return head.get()
end
local commit = vim.trim(vim.fn.system({ "git", "-C", vim.env.HEAD_TMP .. "/git", "rev-parse", "--short=6", "HEAD" }))
local change = vim.trim(vim.fn.system({ "jj", "-R", vim.env.HEAD_TMP .. "/jj", "log", "--no-graph", "--ignore-working-copy", "-r", "@", "-T", "change_id.shortest(8)" }))
local cases = {
  { "git", head.git_icon .. "trunk " .. commit },
  { "jj", head.jj_icon .. "topic " .. change },
  { "plain", "" },
}
local ok = true
for _, case in ipairs(cases) do
  local got = text_in(vim.env.HEAD_TMP .. "/" .. case[1], case[2] == "")
  io.stdout:write(("status bar branch, %s: [%s]\n"):format(case[1], got))
  ok = ok and got == case[2]
end
vim.cmd(ok and "qa!" or "cq!")
LUA
HEAD_TMP="$head_tmp" NVIM_CONFIG="$config_home/nvim" \
  nvim --headless -u NONE -i NONE -c "luafile $head_tmp/check.lua" </dev/null ||
  { echo 'The status bar branch is wrong in a git repo, a jj repo or outside a repo.' >&2; exit 1; }
rm -rf "$head_tmp"

# The explorer's pinned folder rows: on a fake explorer list (root, a/ with 40 files, then
# a/b/c/d/ with 40 files), the header holds the folders of the first row under it, at most 3,
# and shrinks one row at a time where a folder ends. Loads alone, without Snacks.
ctx_tmp=$(mktemp -d)
cat > "$ctx_tmp/check.lua" <<'LUA'
vim.opt.rtp:prepend(vim.env.NVIM_CONFIG)
local ctx = require("explorer_context")
local root = { file = "root" }
local items = { root }
local function add(item) items[#items + 1] = item return item end
local a = add({ file = "a", dir = true, parent = root })
for i = 1, 40 do add({ file = "a/f" .. i, parent = a }) end
local b = add({ file = "b", dir = true, parent = root })
local c = add({ file = "c", dir = true, parent = b })
local d = add({ file = "d", dir = true, parent = c })
local e = add({ file = "e", dir = true, parent = d })
for i = 1, 40 do add({ file = "e/f" .. i, parent = e }) end
local function header(top)
  local list = { top = top, count = function() return #items end, get = function(_, i) return items[i] end }
  return table.concat(vim.tbl_map(function(it) return it.file end, ctx._context_for(list, 3)), "/")
end
local cases = { [1] = "", [2] = "", [10] = "a", [41] = "a", [42] = "", [43] = "", [44] = "c/d/e", [60] = "c/d/e" }
local ok = true
for top, want in pairs(cases) do
  local got = header(top)
  if got ~= want then
    io.stdout:write(("explorer pinned folders at row %d: [%s], want [%s]\n"):format(top, got, want))
    ok = false
  end
end
io.stdout:write("explorer pinned folders: " .. (ok and "ok" or "wrong") .. "\n")
vim.cmd(ok and "qa!" or "cq!")
LUA
NVIM_CONFIG="$config_home/nvim" \
  nvim --headless -u NONE -i NONE -c "luafile $ctx_tmp/check.lua" </dev/null ||
  { echo 'The explorer pins the wrong folders while scrolling.' >&2; exit 1; }
rm -rf "$ctx_tmp"

echo '--- Plugin versions'
# lazy.nvim reads and writes the repo's lazy-lock.json, not a copy in the installed config, and
# dot install's restore left the committed lock as it is.
lockfile=$(nvim --headless -c 'lua io.stdout:write(require("lazy.core.config").options.lockfile)' +qa </dev/null)
echo "lazy.nvim lockfile: $lockfile"
[[ "$lockfile" == "$repo/config/nvim/lazy-lock.json" ]] ||
  { echo 'lazy.nvim does not use the repo lazy-lock.json.' >&2; exit 1; }
[[ ! -e "$config_home/nvim/lazy-lock.json" ]] ||
  { echo 'The installed Neovim config still has its own lazy-lock.json.' >&2; exit 1; }
git -C "$repo" diff --exit-code -- config/nvim/lazy-lock.json ||
  { echo 'dot install changed lazy-lock.json; commit the new plugin versions.' >&2; exit 1; }

echo '--- Rust language server'
# rustup's rust-analyzer component runs (without it, rustup's shim on PATH only errors), and
# opening a .rs file in a cargo project with the full repo Neovim config (plugins restored by
# dot install) starts rust-analyzer through rustaceanvim (LazyVim's Rust extra).
rust-analyzer --version
rust_tmp=$(mktemp -d)
cargo new --quiet --vcs none --name ra_check "$rust_tmp/proj"
[[ -d "${XDG_DATA_HOME:-$HOME/.local/share}/nvim/lazy/rustaceanvim" ]] ||
  { echo 'rustaceanvim was not installed by lazy.nvim.' >&2; exit 1; }
cat > "$rust_tmp/check.lua" <<'LUA'
local function client()
  return vim.lsp.get_clients({ bufnr = 0, name = "rust-analyzer" })[1]
end
local ok = vim.wait(180000, function()
  local c = client()
  return c ~= nil and c.initialized == true
end, 200)
local c = client()
io.stdout:write(("rust-analyzer in Neovim: filetype %s, attached %s, cmd %s\n"):format(
  vim.bo.filetype, tostring(ok), c and table.concat(c.config.cmd, " ") or "none"))
vim.cmd(ok and "qa!" or "cq!")
LUA
(cd "$rust_tmp/proj" &&
  nvim --headless -i NONE -c "au VimEnter * ++once ++nested luafile $rust_tmp/check.lua" src/main.rs </dev/null) ||
  { echo 'Opening a Rust file in Neovim did not start rust-analyzer.' >&2; exit 1; }
rm -rf "$rust_tmp"

echo '--- Python language server'
# Mason installs ty (and Ruff) here, as it would on first use, then opening a .py file in a
# Bazel-style repo starts ty at the folder with pyrightconfig.json, not the subfolder's
# requirements.txt, and ty resolves an import through pyrightconfig.json's extraPaths.
mason_log="${XDG_STATE_HOME:-$HOME/.local/state}/nvim/mason.log"
py_failed() {
  echo "$1" >&2
  echo '--- mason.log (end)'
  tail -n 40 "$mason_log" 2>/dev/null || true
  echo '--- lsp.log (end)'
  tail -n 40 "${XDG_STATE_HOME:-$HOME/.local/state}/nvim/lsp.log" 2>/dev/null || true
  exit 1
}
# :MasonInstall waits for the install when Neovim runs headless.
nvim --headless -c 'Lazy! load mason.nvim' -c 'MasonInstall ty ruff' -c 'qa' </dev/null || true
mason_bin="${XDG_DATA_HOME:-$HOME/.local/share}/nvim/mason/bin"
[[ -x "$mason_bin/ty" && -x "$mason_bin/ruff" ]] || py_failed 'Mason could not install ty and Ruff.'
py_tmp=$(mktemp -d)
mkdir -p "$py_tmp/repo/third_party/libs/fancylib" "$py_tmp/repo/svc/app"
printf '{\n  // import roots\n  "extraPaths": ["third_party/libs"]\n}\n' >"$py_tmp/repo/pyrightconfig.json"
printf 'def fancy() -> int:\n    return 1\n' >"$py_tmp/repo/third_party/libs/fancylib/__init__.py"
printf 'requests\n' >"$py_tmp/repo/svc/app/requirements.txt"
printf 'from fancylib import fancy\n\nx: str = fancy()\n' >"$py_tmp/repo/svc/app/main.py"
cat > "$py_tmp/check.lua" <<'LUA'
local function client()
  return vim.lsp.get_clients({ bufnr = 0, name = "ty" })[1]
end
local up = vim.wait(120000, function()
  local c = client()
  return c ~= nil and c.initialized == true
end, 200)
local c = client()
local codes = {}
vim.wait(60000, function()
  codes = {}
  for _, d in ipairs(vim.diagnostic.get(0)) do
    if d.source == "ty" then
      codes[#codes + 1] = tostring(d.code)
    end
  end
  return vim.tbl_contains(codes, "invalid-assignment")
end, 200)
local names = vim.tbl_map(function(x)
  return x.name
end, vim.lsp.get_clients({ bufnr = 0 }))
local root = c and c.config.root_dir or "none"
io.stdout:write(("Python in Neovim: servers %s, ty root %s, ty diagnostics %s\n"):format(
  table.concat(names, ","), root, table.concat(codes, ",")))
local ok = up
  and root == vim.fs.normalize(vim.uv.fs_realpath(vim.env.PY_REPO))
  and vim.tbl_contains(codes, "invalid-assignment")
  and not vim.tbl_contains(codes, "unresolved-import")
  and not vim.tbl_contains(codes, "import-not-found")
  and not vim.tbl_contains(names, "pyright")
vim.cmd(ok and "qa!" or "cq!")
LUA
(cd "$py_tmp/repo/svc/app" && PY_REPO="$py_tmp/repo" \
  nvim --headless -i NONE -c "au VimEnter * ++once ++nested luafile $py_tmp/check.lua" main.py </dev/null) ||
  py_failed 'Opening a Python file in Neovim did not start ty at the repo root with its import paths.'
rm -rf "$py_tmp"

# The login shell, and zsh, which dot sets up whatever the login shell is.
smoke_shells=("${SHELL##*/}")
[[ "${SHELL##*/}" == zsh ]] || smoke_shells+=(zsh)
for sh in "${smoke_shells[@]}"; do
  echo "--- New $sh shell"
  # stdin is not a terminal here, so a shell may print warnings;
  # only the PATH lookups below decide the result.
  # shellcheck disable=SC2016 # $tool expands in the new shell
  found=$("$sh" -ic 'for tool in nvim atuin starship zoxide scout rift dot; do command -v "$tool"; done
    type z zi >/dev/null 2>&1 && echo zoxide-commands' </dev/null 2>/dev/null || true)
  printf '%s\n' "$found"
  for tool in nvim atuin starship zoxide scout rift dot; do
    grep -q "/$tool\$" <<<"$found" || { echo "$tool is not on PATH in a new $sh shell." >&2; exit 1; }
  done
  # zoxide's init line ran: z and zi exist. Plain cd is left as the builtin.
  grep -qx zoxide-commands <<<"$found" || { echo "z and zi are not defined in a new $sh shell." >&2; exit 1; }
done
# Homebrew's completions (gh's, here) load in a zsh that isn't a login shell, started from a shell
# that already has Homebrew on PATH. On Ubuntu that also needs the system's compinit skipped.
# shellcheck disable=SC2016 # expands in zsh
comps=$(zsh -ic 'print -r -- "gh-completion=${+_comps[gh]}"' </dev/null 2>&1 || true)
grep -qx 'gh-completion=1' <<<"$comps" || {
  printf '%s\n' "$comps"
  echo '--- compaudit (directories zsh calls insecure)'
  zsh -ic 'print -rl -- $fpath; compaudit' </dev/null 2>&1 || true
  echo "gh's completion is not loaded in a new zsh." >&2
  exit 1
}
echo '--- Versions'
# The dot install runs left lines in the install history, and dot version shows it.
installs="${XDG_STATE_HOME:-$HOME/.local/state}/dotfiles/installs.log"
[[ $(wc -l <"$installs") -ge 2 ]] || { echo "Expected two installs in $installs." >&2; exit 1; }
version_out=$(bash "$repo/bin/dot" version)
printf '%s\n' "$version_out"
{ grep -q '^dotfiles ' <<<"$version_out" && grep -q 'Last installs on this machine' <<<"$version_out"; } ||
  { echo 'dot version did not show the version and history.' >&2; exit 1; }

echo '--- dot'
# The dot command from a new shell, in a folder outside the repo: version, then doctor, which
# fails if any check does.
dot_out=$(cd / && "$SHELL" -ic 'dot version && dot doctor' </dev/null 2>&1) ||
  { printf '%s\n' "$dot_out"; echo 'dot version or dot doctor failed in a new shell.' >&2; exit 1; }
printf '%s\n' "$dot_out"
grep -q '^dotfiles ' <<<"$dot_out" || { echo 'dot version printed no version.' >&2; exit 1; }
grep -qx 'All good.' <<<"$dot_out" || { echo 'dot doctor did not say All good.' >&2; exit 1; }
help_out=$(bash "$repo/bin/dot" --help)
for word in install update upgrade list add remove doctor version; do
  grep -qE "^  $word " <<<"$help_out" || { printf '%s\n' "$help_out"; echo "dot --help does not list $word." >&2; exit 1; }
done

echo '--- dot list, add, remove'
dot() { bash "$repo/bin/dot" "$@"; }
# After dot install every tool in packages.txt for this system is there.
list_out=$(dot list)
printf '%s\n' "$list_out"
! grep -q '✗' <<<"$list_out" || { echo 'dot list shows a missing tool after dot install.' >&2; exit 1; }
grep -qE '^  ✓ neovim ' <<<"$list_out" || { echo 'dot list does not show neovim as installed.' >&2; exit 1; }
for cmd in list add remove install upgrade; do
  [[ "$(dot "$cmd" --help)" == "Usage: dot $cmd"* ]] || { echo "dot $cmd --help printed no usage." >&2; exit 1; }
done
[[ "$(dot update --help)" == 'Usage: dot install'* ]] || { echo 'dot update --help is not dot install.' >&2; exit 1; }
# dot install of a tool that isn't listed stops before installing.
if install_out=$(dot install no-such-tool-dotfiles-ci 2>&1); then echo 'dot install of an unlisted tool succeeded.' >&2; exit 1; fi
[[ "$install_out" == *'not in packages.txt'* ]] || { printf '%s\n' "$install_out"; echo 'dot install of an unlisted tool gave no reason.' >&2; exit 1; }
# zsh and its plugins are set up whatever the login shell is.
grep -qE '^  ✓ zsh ' <<<"$list_out" || { echo 'dot list does not show zsh as installed.' >&2; exit 1; }
grep -qE '^  ✓ zsh-autosuggestions ' <<<"$list_out" ||
  { echo "dot list does not show zsh-autosuggestions as installed with a ${SHELL##*/} login shell." >&2; exit 1; }
export HOMEBREW_NO_AUTO_UPDATE=1
cp "$repo/packages.txt" "$RUNNER_TEMP/packages.before"
# A name Homebrew doesn't have fails and leaves packages.txt alone.
if dot add no-such-formula-dotfiles-ci 2>/dev/null; then echo 'dot add of a missing formula succeeded.' >&2; exit 1; fi
cmp "$repo/packages.txt" "$RUNNER_TEMP/packages.before" || { echo 'A failed dot add changed packages.txt.' >&2; exit 1; }
# GNU hello: small, in Homebrew on both systems, and not on the runners already.
dot add hello
hello --version | head -n 1
grep -Eq '^hello +hello +brew:hello +brew:hello$' "$repo/packages.txt" ||
  { echo 'dot add did not write hello to packages.txt.' >&2; exit 1; }
awk '/^\[Added tools\]$/ { on = 1; next } /^\[/ { on = 0 } on && $1 == "hello" { found = 1 } END { exit !found }' \
  "$repo/packages.txt" || { echo 'dot add did not put hello under [Added tools].' >&2; exit 1; }
list_out=$(dot list)
grep -qE '^  ✓ hello ' <<<"$list_out" || { echo 'dot list does not show hello installed.' >&2; exit 1; }
[[ "$(dot add hello)" == *'already in packages.txt'* ]] || { echo 'A second dot add hello did not say it is listed.' >&2; exit 1; }
# doctor reads the new line too, and finds hello.
doctor_out=$(dot doctor) || { printf '%s\n' "$doctor_out"; echo 'dot doctor failed with hello added.' >&2; exit 1; }
# Tools the setup relies on stay; an added one goes, from the list and from Homebrew.
if dot remove git 2>/dev/null; then echo 'dot remove git succeeded.' >&2; exit 1; fi
dot remove hello
! brew list --formula hello >/dev/null 2>&1 || { echo 'dot remove left hello installed.' >&2; exit 1; }
cmp "$repo/packages.txt" "$RUNNER_TEMP/packages.before" ||
  { echo 'packages.txt differs after dot add and dot remove.' >&2; exit 1; }
git -C "$repo" diff --exit-code -- packages.txt
echo 'dot add and dot remove round-trip cleanly.'

echo 'Smoke checks passed.'
