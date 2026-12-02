-- rift: diff viewer, status view, commit graph and branches for git and jj
-- (github.com/Nikhil-Paleti/rift). It replaces diffview. :Rift opens the status view; `?` in
-- any rift view lists its keys. The `rift` shell command opens Neovim straight into a view.
--
-- Like scout, dot install keeps a checkout of rift's main branch in the dotfiles folder's
-- modules/rift (git-ignored) and pulls it on every run; the plugin loads from that folder and
-- ~/.local/bin/rift links into it, so both come from one commit. lazy.nvim doesn't
-- clone or update it (lazy-lock.json has no entry): run dot install to update rift.
local ok, dotfiles_root = pcall(require, "dotfiles_root")
local rift_dir = (ok and type(dotfiles_root) == "string" and dotfiles_root or "") .. "/modules/rift"

-- What Space g S opens here, by rift's rule: a jj repo (with jj installed) gets the op log,
-- a git repo the stash. Starts from the current file, like rift, else the working directory.
local function shelf_name()
  local name = vim.api.nvim_buf_get_name(0)
  local start = (name ~= "" and not name:match("^%a+://")) and vim.fs.dirname(name) or vim.fn.getcwd()
  local root = vim.fs.root(start, { ".jj", ".git" }) or vim.fs.root(vim.fn.getcwd(), { ".jj", ".git" })
  if root and (vim.uv or vim.loop).fs_stat(root .. "/.jj") and vim.fn.executable("jj") == 1 then
    return "Op log"
  end
  return "Stash"
end

return {
  {
    dir = rift_dir,
    name = "rift",
    cond = (vim.uv or vim.loop).fs_stat(rift_dir .. "/plugin/rift.lua") ~= nil,
    cmd = { "Rift", "RiftPick", "RiftHistory", "RiftLog", "RiftBranches", "RiftStash", "RiftPR", "RiftIssues", "RiftClose" },
    -- These take over LazyVim's git keys on the same letters (status, diff, file history, log,
    -- blame line, stash, open PRs, issues), one key per job. Space g h stays the gitsigns hunk group.
    keys = {
      { "<leader>gs", "<cmd>Rift<cr>", desc = "Status (rift)" },
      { "<leader>gd", "<cmd>RiftPick<cr>", desc = "Diff: pick what to compare (rift)" },
      { "<leader>gf", "<cmd>RiftHistory<cr>", desc = "File history (rift)" },
      { "<leader>gl", "<cmd>RiftLog<cr>", desc = "Commit graph (rift)" },
      { "<leader>gb", "<cmd>RiftBranches<cr>", desc = "Branches, push and fetch (rift)" },
      { "<leader>gS", "<cmd>RiftStash<cr>", desc = "Stash (rift)" },
      { "<leader>gp", "<cmd>RiftPR<cr>", desc = "Pull requests: review (rift)" },
      { "<leader>gi", "<cmd>RiftIssues<cr>", desc = "Issues (rift)" },
    },
    opts = {},
  },
  -- LazyVim's Snacks picker claims Space g s, d, S and p too. lazy.nvim keeps whichever spec
  -- it reads first, and that order changes from one Neovim start to the next, so turn
  -- LazyVim's off here and rift owns them every time. Its GitHub issue pickers (i, I) and
  -- all-PRs picker (P) go too, and rift's issues take Space g i. Its diff-against-origin
  -- picker (D) goes as well: it reads git diff, so it misses work in jj, and rift's Space g d
  -- compares against any revision.
  {
    "folke/snacks.nvim",
    keys = {
      { "<leader>gs", false },
      { "<leader>gD", false },
      { "<leader>gS", false },
      { "<leader>gp", false },
      { "<leader>gi", false },
      { "<leader>gI", false },
      { "<leader>gP", false },
      { "<leader>gd", false },
    },
  },
  -- Space g S opens git's stash or jj's op log, so which-key names the one this repo gets.
  {
    "folke/which-key.nvim",
    opts = {
      spec = {
        { "<leader>gS", desc = function() return shelf_name() .. " (rift)" end },
      },
    },
  },
}
