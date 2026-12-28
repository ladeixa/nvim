-- lua/config/options.lua
-- Loaded automatically by LazyVim before plugins initialize.
-- LazyVim defaults: https://github.com/LazyVim/LazyVim/blob/main/lua/lazyvim/config/options.lua

-- Python tooling selection (read by lazyvim.plugins.extras.lang.python)
vim.g.lazyvim_python_lsp = "basedpyright"
vim.g.lazyvim_python_ruff = "ruff"

-- 4-space indentation across languages (aligned with stylua.toml, Python, Rust, and C/C++ preference)
vim.opt.tabstop = 4
vim.opt.shiftwidth = 4
vim.opt.softtabstop = 4
vim.opt.expandtab = true

-- Cursor shape per mode (Cursor highlight group is provided by end4-material / Catppuccin fallback)
vim.opt.guicursor = {
    "n-v-c:block-Cursor",
    "i-ci:ver25-Cursor",
    "r-cr:hor20-Cursor",
}
