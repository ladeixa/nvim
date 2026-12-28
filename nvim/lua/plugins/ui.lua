-- lua/plugins/ui.lua
-- Minimal UI overrides: ordinal bufferline numbers + which-key group labels.
return {
    {
        "akinsho/bufferline.nvim",
        opts = {
            options = {
                numbers = "ordinal",
                always_show_bufferline = true,
            },
        },
    },
    {
        "folke/which-key.nvim",
        opts = {
            spec = {
                { "<leader>r", group = "run" },
                { "<leader>t", group = "tabs/buffer" },
                { "<leader>m", group = "highlight" },
                -- Keep <leader>1..9 functional without cluttering the root which-key menu
                { "<leader>1", hidden = true },
                { "<leader>2", hidden = true },
                { "<leader>3", hidden = true },
                { "<leader>4", hidden = true },
                { "<leader>5", hidden = true },
                { "<leader>6", hidden = true },
                { "<leader>7", hidden = true },
                { "<leader>8", hidden = true },
                { "<leader>9", hidden = true },
            },
        },
    },
}
