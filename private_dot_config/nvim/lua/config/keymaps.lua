-- Keymaps are automatically loaded on the VeryLazy event
-- Default keymaps that are always set: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Add any additional keymaps here

-- Bufferline
vim.keymap.set("n", "<Tab>", "<cmd>BufferLineCycleNext<CR>", { desc = "Bufferline: Cycle to the next buffer" })
vim.keymap.set("n", "<s-Tab>", "<cmd>BufferLineCyclePrev<CR>", { desc = "Bufferline: Cycle to the previous buffer" })

-- Go up/down in insert mode
vim.keymap.set("i", "jj", "<Esc>", { desc = "Move to normal from insert mode" })
vim.keymap.set("i", "kk", "<Esc>", { desc = "Move to normal from insert mode" })

vim.keymap.set("n", "<C-I>", "<C-I>", { noremap = true, desc = "Jumplist forward" })

vim.keymap.set("n", "cq", function()
  vim.api.nvim_buf_clear_namespace(0, vim.api.nvim_create_namespace("nvim.multicursor"), 0, -1)
end, { desc = "Clear multicursors" })

vim.keymap.set("n", "<leader>jn", "<cmd>%!jq --sort-keys .<CR>", { desc = "Normalize JSON" })

local function to_minus_register(key)
  return function()
    local cb = vim.o.clipboard
    local default = cb:find("unnamedplus") and "+" or cb:find("unnamed") and "*" or '"'
    local reg = vim.v.register
    return ((reg == default or reg == '"') and '"-' or "") .. key
  end
end

for _, key in ipairs({ "d", "D", "c", "C", "x", "X" }) do
  vim.keymap.set({ "n", "x" }, key, to_minus_register(key), { expr = true, desc = "Delete/change into register -" })
end
vim.keymap.set("x", "p", "P")
