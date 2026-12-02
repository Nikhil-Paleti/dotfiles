-- Loaded on VeryLazy, on top of LazyVim's defaults (lazyvim/config/keymaps.lua).
-- Space h: back to the start screen (same scene as at startup; q closes it).
vim.keymap.set("n", "<leader>h", function()
  Snacks.dashboard()
end, { desc = "Home screen" })

-- Space g is rift's (lua/plugins/rift.lua) plus LazyVim's Space g d hunk picker. LazyVim's
-- other git keys from its keymaps file go: Lazygit (g, G), the cwd log (L) and GitHub browse
-- and copy link (B, Y). Its blame line (b), log (l) and file history (f) never get set,
-- because rift claims those letters first. These run right after LazyVim's keymaps file.
for _, key in ipairs({ "<leader>gg", "<leader>gG", "<leader>gL" }) do
  pcall(vim.keymap.del, "n", key)
end
for _, key in ipairs({ "<leader>gB", "<leader>gY" }) do
  pcall(vim.keymap.del, { "n", "x" }, key)
end
