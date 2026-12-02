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

-- Space g S (git) or Space g o (jj) opens rift's stash / op log view, so each buffer gets the
-- key that fits its repo, by rift's rule: a jj repo (with jj installed) gets the op log, a git
-- repo the stash. Starts from the buffer's file, like rift, else the working directory.
local function is_jj()
  local name = vim.api.nvim_buf_get_name(0)
  local start = (name ~= "" and not name:match("^%a+://")) and vim.fs.dirname(name) or vim.fn.getcwd()
  local root = vim.fs.root(start, { ".jj", ".git" }) or vim.fs.root(vim.fn.getcwd(), { ".jj", ".git" })
  return root ~= nil and (vim.uv or vim.loop).fs_stat(root .. "/.jj") ~= nil and vim.fn.executable("jj") == 1
end

-- Buffer-local, so which-key lists only the one that works here.
local function set_shelf_key(buf)
  if not vim.api.nvim_buf_is_valid(buf) then
    return
  end
  vim.api.nvim_buf_call(buf, function()
    local jj = is_jj()
    local key, other = jj and "<leader>go" or "<leader>gS", jj and "<leader>gS" or "<leader>go"
    pcall(vim.keymap.del, "n", other, { buffer = buf })
    vim.keymap.set("n", key, "<cmd>RiftStash<cr>", { buffer = buf, desc = (jj and "Op log" or "Stash") .. " (rift)" })
  end)
end

return {
  {
    dir = rift_dir,
    name = "rift",
    cond = (vim.uv or vim.loop).fs_stat(rift_dir .. "/plugin/rift.lua") ~= nil,
    cmd = { "Rift", "RiftPick", "RiftHistory", "RiftLog", "RiftBranches", "RiftStash", "RiftPR", "RiftIssues", "RiftClose" },
    -- These take over LazyVim's git keys on the same letters (status, diff, file history,
    -- graph, blame line, stash, PRs, issues), one key per job. Space g p and Space g i are
    -- groups, one key per GitHub list, so each opens straight on its list. Space g S / o
    -- (stash or op log) is set per buffer in init below. Space g h stays the gitsigns hunks.
    keys = {
      { "<leader>gs", "<cmd>Rift<cr>", desc = "Status (rift)" },
      { "<leader>gd", "<cmd>RiftPick<cr>", desc = "Diff: pick what to compare (rift)" },
      { "<leader>gf", "<cmd>RiftHistory<cr>", desc = "File history (rift)" },
      { "<leader>gg", "<cmd>RiftLog<cr>", desc = "Commit graph (rift)" },
      { "<leader>gb", "<cmd>RiftBranches<cr>", desc = "Branches, push and fetch (rift)" },
      { "<leader>gpo", "<cmd>RiftPR mine<cr>", desc = "Mine open (rift)" },
      { "<leader>gpc", "<cmd>RiftPR closed<cr>", desc = "Mine closed (rift)" },
      { "<leader>gpr", "<cmd>RiftPR review<cr>", desc = "Review requests (rift)" },
      { "<leader>gpa", "<cmd>RiftPR all<cr>", desc = "All open (rift)" },
      { "<leader>gio", "<cmd>RiftIssues mine<cr>", desc = "Mine open (rift)" },
      { "<leader>gic", "<cmd>RiftIssues closed<cr>", desc = "Mine closed (rift)" },
      { "<leader>gim", "<cmd>RiftIssues assigned<cr>", desc = "Assigned to me (rift)" },
      { "<leader>gia", "<cmd>RiftIssues all<cr>", desc = "All open (rift)" },
      { "<leader>giA", "<cmd>RiftIssues all-closed<cr>", desc = "All closed (rift)" },
    },
    init = function()
      vim.api.nvim_create_autocmd({ "BufEnter", "DirChanged" }, {
        group = vim.api.nvim_create_augroup("dotfiles_rift_shelf_key", { clear = true }),
        callback = function(ev)
          set_shelf_key(ev.event == "DirChanged" and vim.api.nvim_get_current_buf() or ev.buf)
        end,
      })
    end,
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
  -- Names for the two groups in the which-key popup.
  {
    "folke/which-key.nvim",
    opts = {
      spec = {
        { "<leader>gp", group = "Pull requests (rift)" },
        { "<leader>gi", group = "Issues (rift)" },
      },
    },
  },
}
