-- ty, Astral's Python type checker and language server. It never reads pyrightconfig.json, so
-- where a project has one (work's Bazel monorepo), its import paths and excludes are handed to ty
-- here when ty starts, and nothing is written into the repo. A project with its own ty.toml or
-- [tool.ty] keeps it. Inactive until vim.g.lazyvim_python_lsp is "ty" (lua/config/options.lua).

local function read(path)
  local file = io.open(path, "r")
  if not file then
    return nil
  end
  local text = file:read("*a")
  file:close()
  return text
end

local function decode_json(text)
  -- pyrightconfig.json may have // and /* */ comments.
  local ok, value = pcall(vim.json.decode, text, { skip_comments = true })
  if not ok then
    ok, value = pcall(vim.json.decode, text)
  end
  return ok and type(value) == "table" and value or nil
end

local function strings(list)
  local out = {}
  if type(list) == "table" then
    for _, item in ipairs(list) do
      if type(item) == "string" and item ~= "" then
        out[#out + 1] = item
      end
    end
  end
  return out
end

-- ty.toml, or a pyproject.toml with a [tool.ty] table, from dir up to (and including) top.
local function has_ty_config(dir, top)
  local stop = vim.fs.dirname(top)
  for _, name in ipairs({ "ty.toml", "pyproject.toml" }) do
    for _, path in ipairs(vim.fs.find(name, { upward = true, path = dir, stop = stop, limit = math.huge })) do
      if name == "ty.toml" or (read(path) or ""):find("%[tool%.ty[%.%]]") then
        return true
      end
    end
  end
  return false
end

local function venv_site_packages(venv_dir, py_ver)
  if type(py_ver) == "string" and py_ver ~= "" then
    local candidate = vim.fs.joinpath(venv_dir, "lib", "python" .. py_ver, "site-packages")
    if vim.uv.fs_stat(candidate) then
      return candidate
    end
  end
  local lib = vim.fs.joinpath(venv_dir, "lib")
  if not vim.uv.fs_stat(lib) then
    return nil
  end
  for name, kind in vim.fs.dir(lib) do
    if kind == "directory" and name:match("^python") then
      local candidate = vim.fs.joinpath(lib, name, "site-packages")
      if vim.uv.fs_stat(candidate) then
        return candidate
      end
    end
  end
  return nil
end

-- ty's settings for a project at root, from the nearest pyrightconfig.json at or above it.
-- Paths and globs are absolute: ty resolves relative ones in editor settings from Neovim's
-- working folder, not the project's. Returns nil when there's nothing to hand over.
local function from_pyrightconfig(root)
  local file = vim.fs.find("pyrightconfig.json", { upward = true, path = root })[1]
  if not file then
    return nil
  end
  local dir = vim.fs.dirname(vim.fs.normalize(vim.fn.fnamemodify(file, ":p")))
  if has_ty_config(root, dir) then
    return nil
  end
  local pyright = decode_json(read(file) or "")
  if not pyright then
    return nil
  end

  local function absolute(path)
    path = vim.fs.normalize(path)
    if not path:match("^/") and not path:match("^%a:[/\\]") then
      path = vim.fs.normalize(vim.fs.joinpath(dir, path))
    end
    return path
  end

  local environment, seen = { ["extra-paths"] = {} }, {}
  local function add_path(path)
    path = absolute(path)
    if not seen[path] then
      seen[path] = true
      table.insert(environment["extra-paths"], path)
    end
  end
  for _, path in ipairs(strings(pyright.extraPaths)) do
    add_path(path)
  end
  -- ty has no per-folder environments: each one's root becomes a first-party root and its paths
  -- join the shared list.
  local envs = type(pyright.executionEnvironments) == "table" and pyright.executionEnvironments or {}
  for _, env in ipairs(envs) do
    if type(env) == "table" then
      if type(env.root) == "string" and env.root ~= "" then
        environment.root = environment.root or {}
        table.insert(environment.root, absolute(env.root))
      end
      for _, path in ipairs(strings(env.extraPaths)) do
        add_path(path)
      end
    end
  end
  if environment.root then
    table.insert(environment.root, dir)
  end
  if type(pyright.venv) == "string" and pyright.venv ~= "" then
    local venv_path = type(pyright.venvPath) == "string" and pyright.venvPath or "."
    local venv_dir = absolute(vim.fs.joinpath(venv_path, pyright.venv))
    local cfg = read(vim.fs.joinpath(venv_dir, "pyvenv.cfg"))
    if cfg and ("\n" .. cfg):find("\n%s*home%s*=") then
      environment.python = venv_dir
    else
      -- Bazel's rules_python creates an empty pyvenv.cfg without a home key,
      -- which ty rejects as a venv; fall back to its site-packages directory.
      local site = venv_site_packages(venv_dir, pyright.pythonVersion)
      if site then
        add_path(site)
      end
    end
  end
  if type(pyright.pythonVersion) == "string" then
    environment["python-version"] = pyright.pythonVersion
  end
  if #environment["extra-paths"] == 0 then
    environment["extra-paths"] = nil
  end

  -- Bazel's output symlinks (bazel-bin, bazel-out, ...) are huge; imports from them still
  -- resolve through the paths above. ty keeps its own default excludes alongside these.
  local exclude = { dir .. "/**/bazel-*" }
  for _, pattern in ipairs(strings(pyright.exclude)) do
    local negate, rest = pattern:match("^(!?)(.*)$")
    exclude[#exclude + 1] = negate .. (rest:match("^/") and rest or dir .. "/" .. rest:gsub("^%./", ""))
  end

  return { environment = environment, src = { exclude = exclude } }
end

return {
  {
    "neovim/nvim-lspconfig",
    opts = function(_, opts)
      opts.servers = opts.servers or {}
      opts.servers.ty = vim.tbl_deep_extend("force", opts.servers.ty or {}, {
        -- LazyVim's Python extra turns on whichever server vim.g.lazyvim_python_lsp names.
        enabled = vim.g.lazyvim_python_lsp == "ty",
        -- Pyright's order, so a monorepo's root is the folder with pyrightconfig.json even when a
        -- subfolder has its own pyproject.toml or requirements.txt.
        root_markers = {
          "pyrightconfig.json",
          "ty.toml",
          "pyproject.toml",
          "setup.py",
          "setup.cfg",
          "requirements.txt",
          "Pipfile",
          ".git",
        },
        settings = { ty = {} },
        before_init = function(_, config)
          local configuration = config.root_dir and from_pyrightconfig(config.root_dir)
          if configuration then
            -- Changed in place: the client already holds this settings table.
            config.settings.ty.configuration =
              vim.tbl_deep_extend("force", config.settings.ty.configuration or {}, configuration)
          end
        end,
      })
    end,
  },
}
