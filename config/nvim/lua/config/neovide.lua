-- Neovim in its own window (neovide.dev). Text keeps Neovide's own settings, which are crisp on
-- a high-resolution screen; :help vim.g and neovide.dev/configuration.html list what can change.
-- The keys below are the ones every Mac app has; elsewhere Ctrl+Shift takes the Command key's place.
local mac = vim.uv.os_uname().sysname == "Darwin"
local function key(k)
  return (mac and "<D-%s>" or "<C-S-%s>"):format(k)
end

vim.keymap.set("x", key("c"), '"+y', { desc = "Copy" })
vim.keymap.set({ "n", "x", "i", "c", "t" }, key("v"), function()
  vim.api.nvim_paste(vim.fn.getreg("+"), true, -1)
end, { desc = "Paste" })
vim.keymap.set({ "n", "x", "i" }, key("s"), "<Cmd>write<CR>", { desc = "Save" })

local function zoom(by)
  return function()
    vim.g.neovide_scale_factor = by and (vim.g.neovide_scale_factor or 1) * by or 1
  end
end
vim.keymap.set("n", key("="), zoom(1.1), { desc = "Bigger text" })
vim.keymap.set("n", key("-"), zoom(1 / 1.1), { desc = "Smaller text" })
vim.keymap.set("n", key("0"), zoom(), { desc = "Normal text size" })
