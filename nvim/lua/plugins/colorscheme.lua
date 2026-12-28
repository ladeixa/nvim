-- lua/plugins/colorscheme.lua
-- Active default: `end4-material` (live-synced with End4Dots Material You palette).
-- Passive fallback: `catppuccin/nvim` (lazy = true, never loaded unless needed).
return {
    {
        "LazyVim/LazyVim",
        opts = {
            colorscheme = "end4-material",
        },
    },
    {
        "catppuccin/nvim",
        name = "catppuccin",
        lazy = true,
        opts = {
            flavour = "mocha",
            transparent_background = true,
            custom_highlights = function(colors)
                return {
                    Normal = { bg = colors.none },
                    NormalNC = { bg = colors.none },
                    EndOfBuffer = { bg = colors.none },
                }
            end,
        },
    },
}
