-- lua/plugins/dashboard.lua
-- Customizes Snacks dashboard header and startup quote without mutating global math.randomseed.
return {
    {
        "folke/snacks.nvim",
        opts = function(_, opts)
            local lines = require("config.quotes")
            local line = ""
            if type(lines) == "table" and #lines > 0 then
                local idx = tonumber(vim.uv.hrtime() % #lines) + 1
                line = lines[idx]
            end

            opts.dashboard = vim.tbl_deep_extend("force", opts.dashboard or {}, {
                preset = {
                    header = [[
███╗   ██╗██╗   ██╗██╗███╗   ███╗
████╗  ██║██║   ██║██║████╗ ████║
██╔██╗ ██║██║   ██║██║██╔████╔██║
██║╚██╗██║╚██╗ ██╔╝██║██║╚██╔╝██║
██║ ╚████║ ╚████╔╝ ██║██║ ╚═╝ ██║
╚═╝  ╚═══╝  ╚═══╝  ╚═╝╚═╝     ╚═╝
                    ]],
                },
                sections = {
                    { section = "header" },
                    { section = "keys", gap = 1, padding = 1 },
                    { text = line, align = "center" },
                    { gap = 1 },
                    { section = "startup", align = "center" },
                },
            })

            return opts
        end,
    },
}
