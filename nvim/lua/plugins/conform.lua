-- lua/plugins/conform.lua
-- Explicit formatter overrides merged into LazyVim's conform.nvim setup.
return {
    {
        "stevearc/conform.nvim",
        opts = {
            formatters_by_ft = {
                python = { "ruff_format" },
            },
        },
    },
}
