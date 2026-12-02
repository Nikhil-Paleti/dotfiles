-- Loaded on VeryLazy, on top of LazyVim's defaults (lazyvim/config/keymaps.lua).
-- Space h: back to the start screen (same scene as at startup; q closes it).
vim.keymap.set("n", "<leader>h", function()
  Snacks.dashboard()
end, { desc = "Home screen" })

-- Space g is rift's (lua/plugins/rift.lua) plus the gitsigns hunk group (h). LazyVim's
-- other git keys from its keymaps file go: Lazygit (G), the logs (l, L; rift's graph is g)
-- and GitHub browse and copy link (B, Y). Its Lazygit (g), blame line (b) and file history (f)
-- never get set, because rift claims those letters first. These run right after LazyVim's
-- keymaps file.
for _, key in ipairs({ "<leader>gG", "<leader>gl", "<leader>gL" }) do
  pcall(vim.keymap.del, "n", key)
end
for _, key in ipairs({ "<leader>gB", "<leader>gY" }) do
  pcall(vim.keymap.del, { "n", "x" }, key)
end
