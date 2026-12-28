-- lua/config/autocmds.lua
-- Loaded automatically by LazyVim on VeryLazy.
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/autocmds.lua

-- ─── Relative-number toggle on Insert ─────────────────────────────────────
-- Switch to absolute line numbers while typing, back to relative on leave.
-- Guarded so terminals, floating prompts, and UI panels never gain line numbers.
local number_group = vim.api.nvim_create_augroup("user_number_toggle", { clear = true })

vim.api.nvim_create_autocmd("InsertEnter", {
    group = number_group,
    callback = function()
        if vim.wo.number and vim.bo.buftype == "" then
            vim.wo.relativenumber = false
        end
    end,
})

vim.api.nvim_create_autocmd("InsertLeave", {
    group = number_group,
    callback = function()
        if vim.wo.number and vim.bo.buftype == "" then
            vim.wo.relativenumber = true
        end
    end,
})

-- ─── C/C++ indentation (4 spaces) ─────────────────────────────────────────
-- Explicitly enforced so built-in ftplugins cannot override C/C++ indent settings.
vim.api.nvim_create_autocmd("FileType", {
    group = vim.api.nvim_create_augroup("user_c_cpp_indent", { clear = true }),
    pattern = { "c", "cpp" },
    callback = function()
        vim.opt_local.expandtab = true
        vim.opt_local.shiftwidth = 4
        vim.opt_local.tabstop = 4
        vim.opt_local.softtabstop = 4
    end,
})

-- ─── End4Dots Material You transparency & live reload ─────────────────────
local material_you = require("config.material_you")
local theme_group = vim.api.nvim_create_augroup("user_theme_overrides", { clear = true })

vim.api.nvim_create_autocmd("ColorScheme", {
    group = theme_group,
    callback = function()
        material_you.enforce_transparency()
    end,
})

vim.api.nvim_create_autocmd("VimLeavePre", {
    group = theme_group,
    callback = function()
        material_you.stop_watcher()
    end,
})

vim.api.nvim_create_user_command("MaterialYouReload", function()
    local updated = material_you.reload({ force = true })
    if updated then
        vim.notify("[end4-material] Reloaded Material You palette.", vim.log.levels.INFO)
    end
end, { desc = "Reload End4Dots Material You color palette" })

material_you.enforce_transparency()
material_you.start_watcher()
