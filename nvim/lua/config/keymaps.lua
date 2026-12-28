-- lua/config/keymaps.lua
-- Personal keymaps layered cleanly on top of LazyVim defaults.
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/keymaps.lua
-- Note: DAP keymaps are managed by official lazyvim.plugins.extras.dap.core (<leader>d*).
local map = vim.keymap.set

-- ─── Insert mode ergonomics ───────────────────────────────────────────────
-- Jump past closing delimiter under cursor
map("i", "<C-l>", function()
    local col = vim.fn.col(".")
    local line = vim.api.nvim_get_current_line()
    if line:sub(col, col):match("[%)%}%]%>\"';]") then
        return "<Right>"
    end
    return "<C-l>"
end, { expr = true, silent = true, desc = "Jump past closing pair" })

-- Reliable jk escape (works regardless of preceding character)
map("i", "jk", "<Esc>", { silent = true, desc = "Exit insert mode" })

-- Ctrl+Backspace deletes previous word
map("i", "<C-BS>", "<C-w>", { silent = true, desc = "Delete previous word" })

-- ─── Navigation & editing ─────────────────────────────────────────────────
-- Visual-order buffer cycling (matches bufferline.nvim display; complements LazyVim H/L)
map("n", "<A-h>", "<cmd>BufferLineCyclePrev<cr>", { desc = "Prev Buffer" })
map("n", "<A-l>", "<cmd>BufferLineCycleNext<cr>", { desc = "Next Buffer" })

-- Direct jump to ordinal buffer 1..9
for i = 1, 9 do
    map("n", "<leader>" .. i, "<cmd>BufferLineGoToBuffer " .. i .. "<cr>", {
        desc = "Go to Buffer " .. i,
    })
end

-- Move selected lines up/down in visual mode
map("v", "J", ":m '>+1<CR>gv=gv", { silent = true, desc = "Move selection down" })
map("v", "K", ":m '<-2<CR>gv=gv", { silent = true, desc = "Move selection up" })

-- Center cursor on vertical jumps and search navigation
-- Preserves LazyVim's consistent forward/backward n/N direction.
map("n", "<C-d>", "<C-d>zz", { desc = "Half-page down (centered)" })
map("n", "<C-u>", "<C-u>zz", { desc = "Half-page up (centered)" })
map("n", "n", "'Nn'[v:searchforward].'zzzv'", { expr = true, desc = "Next Search Result (centered)" })
map("n", "N", "'nN'[v:searchforward].'zzzv'", { expr = true, desc = "Prev Search Result (centered)" })

-- Replace visual selection without overwriting default register
map("v", "<leader>p", '"_dP', { desc = "Paste without yanking selection" })

-- ─── Buffers & Tabs ───────────────────────────────────────────────────────
-- Smart buffer delete via Snacks.bufdelete (preserves splits & explorer; falls back safely)
map("n", "<leader>tc", function()
    if type(_G.Snacks) == "table" and type(_G.Snacks.bufdelete) == "function" then
        _G.Snacks.bufdelete()
    else
        vim.cmd("confirm bdelete")
    end
end, { desc = "Close Buffer (smart)" })
map("n", "<leader>tt", "<cmd>tabnew<cr>", { desc = "New Tab" })
map("n", "<leader>to", "<cmd>tabonly<cr>", { desc = "Only This Tab" })

-- ─── Multi-language Runner & Terminal Focus ───────────────────────────────
map({ "n", "i", "t" }, "<F5>", function()
    require("config.runner").run()
end, { desc = "Run current file / project" })

map("n", "<leader>rr", function()
    require("config.runner").run()
end, { desc = "Run current file / project" })

map("n", "<leader>rR", function()
    require("config.runner").run({ single_file = true })
end, { desc = "Run current file (standalone)" })

map("n", "<leader>rx", function()
    require("config.runner").stop()
end, { desc = "Stop running process" })

map("n", "<leader>rc", function()
    require("config.runner").close()
end, { desc = "Close runner terminal" })

-- Focus toggle: <leader>k in normal mode only (avoids terminal-mode spacebar lag);
-- <A-t> toggles runner focus from both normal and terminal modes.
map("n", "<leader>k", function()
    require("config.runner").toggle_focus()
end, { desc = "Focus runner terminal" })

map({ "n", "t" }, "<A-t>", function()
    require("config.runner").toggle_focus()
end, { desc = "Toggle code/runner terminal focus" })
