-- lua/plugins/lsp.lua
-- Thin LSP overrides layered on top of official LazyVim language extras
-- (lang.clangd, lang.python, lang.rust in lazyvim.json).
return {
    {
        "neovim/nvim-lspconfig",
        opts = {
            servers = {
                basedpyright = {
                    settings = {
                        basedpyright = {
                            analysis = {
                                typeCheckingMode = "standard",
                            },
                        },
                    },
                },
            },
        },
    },
    {
        "mason-org/mason.nvim",
        opts = {
            ensure_installed = {
                "ruff", -- standalone Rust binary for Ruff formatting & linting
            },
        },
    },
}
