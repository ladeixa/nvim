-- lua/config/material_you.lua
-- Synchronizes Neovim's colorscheme directly with End4Dots's generated Material You palette
-- (`~/.local/state/quickshell/user/generated/material_colors.scss`, with `colors.json` fallback).
--
-- Design guarantees:
--   - Uses exact generated Material 3 tokens and terminal ANSI colors (zero hardcoded substitutes)
--   - Preserves mandatory terminal transparency (Normal, NormalNC, EndOfBuffer = NONE)
--   - Supports both dark and light palettes with WCAG contrast-aware token selection
--   - Live-reloads via libuv directory watcher (`vim.uv.new_fs_event`) with debounce,
--     partial-write retry, atomic-rename support, and retention of last valid palette on error
local M = {}

local uv = vim.uv

local state = {
    palette = nil,
    source_path = nil,
    last_hash = nil,
    fs_event = nil,
    debounce_timer = nil,
    retry_timer = nil,
}

-- ─── Palette Path Resolution ──────────────────────────────────────────────

--- Return primary (`material_colors.scss`) and fallback (`colors.json`) palette paths.
--- Resolves relative to `$HOME/.local/state` so End4Dots's live palette is still found
--- even when Neovim runs with an isolated `XDG_STATE_HOME`.
---@return string scss_path
---@return string json_path
function M.palette_paths()
    local override = vim.g.end4_colors_file or vim.env.END4_COLORS_FILE
    if type(override) == "string" and override ~= "" then
        local dir = vim.fs.dirname(override)
        if override:match("%.json$") then
            return vim.fs.joinpath(dir, "material_colors.scss"), override
        end
        return override, vim.fs.joinpath(dir, "colors.json")
    end

    local home = vim.env.HOME or uv.os_homedir() or ""
    local gen_dir = vim.fs.joinpath(home, ".local", "state", "quickshell", "user", "generated")
    return vim.fs.joinpath(gen_dir, "material_colors.scss"), vim.fs.joinpath(gen_dir, "colors.json")
end

-- ─── Parsing & Validation ─────────────────────────────────────────────────

local function is_hex(val)
    return type(val) == "string" and val:match("^#%x%x%x%x%x%x$") ~= nil
end

local function read_file(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local content = f:read("*a")
    f:close()
    return content
end

--- Convert snake_case JSON key (e.g. `on_surface_variant`) to camelCase (`onSurfaceVariant`).
---@param key string
---@return string
local function snake_to_camel(key)
    return (key:gsub("_(%l)", function(c)
        return c:upper()
    end))
end

--- Parse End4Dots `material_colors.scss` into a normalized palette table.
---@param content string
---@return table|nil palette
---@return string|nil err
function M.parse_scss(content)
    if type(content) ~= "string" or #content < 64 then
        return nil, "material_colors.scss is empty or incomplete"
    end

    local colors = {}
    local darkmode = nil
    for line in content:gmatch("[^\r\n]+") do
        local key, val = line:match("^%s*%$([%w_]+)%s*:%s*([^;]+);")
        if key and val then
            val = vim.trim(val)
            if key == "darkmode" then
                darkmode = val:lower() == "true"
            elseif is_hex(val) then
                colors[key] = val
            end
        end
    end

    local required = { "background", "surface", "onSurface", "primary", "secondary", "tertiary", "error", "outline" }
    for _, k in ipairs(required) do
        if not is_hex(colors[k]) then
            return nil, "material_colors.scss missing required token: " .. k
        end
    end

    if darkmode == nil then
        darkmode = M.relative_luminance(colors.background) < 0.5
    end

    return {
        source = "scss",
        darkmode = darkmode,
        colors = colors,
    }, nil
end

--- Parse Matugen `colors.json` as a secondary fallback when `material_colors.scss` is unavailable.
---@param content string
---@return table|nil palette
---@return string|nil err
function M.parse_json(content)
    if type(content) ~= "string" or #content < 32 then
        return nil, "colors.json is empty or incomplete"
    end

    local ok, decoded = pcall(vim.json.decode, content)
    if not ok or type(decoded) ~= "table" then
        return nil, "colors.json failed JSON decode"
    end

    local colors = {}
    for k, v in pairs(decoded) do
        if type(k) == "string" and is_hex(v) then
            colors[snake_to_camel(k)] = v
        end
    end

    local required = { "background", "surface", "onSurface", "primary", "secondary", "tertiary", "error", "outline" }
    for _, k in ipairs(required) do
        if not is_hex(colors[k]) then
            return nil, "colors.json missing required token: " .. k
        end
    end

    return {
        source = "json",
        darkmode = M.relative_luminance(colors.background) < 0.5,
        colors = colors,
    },
        nil
end

--- Load palette from disk (prefers `material_colors.scss`, falls back to `colors.json`).
---@return table|nil palette
---@return string|nil path
---@return string|nil raw_hash
---@return string|nil err
function M.load_palette()
    local scss_path, json_path = M.palette_paths()

    local scss_raw = read_file(scss_path)
    if scss_raw then
        local pal, err = M.parse_scss(scss_raw)
        if pal then
            return pal, scss_path, vim.fn.sha256(scss_raw), nil
        end
        -- If material_colors.scss exists but is partially written, report error rather than silently downgrading
        return nil, scss_path, nil, err
    end

    local json_raw = read_file(json_path)
    if json_raw then
        local pal, err = M.parse_json(json_raw)
        if pal then
            return pal, json_path, vim.fn.sha256(json_raw), nil
        end
        return nil, json_path, nil, err
    end

    return nil, scss_path, nil, "No End4Dots palette file found at " .. scss_path
end

-- ─── WCAG Contrast Helpers (Selects Strictly Among Generated Palette Tokens) ─

---@param hex string
---@return number
function M.relative_luminance(hex)
    local r = tonumber(hex:sub(2, 3), 16) / 255
    local g = tonumber(hex:sub(4, 5), 16) / 255
    local b = tonumber(hex:sub(6, 7), 16) / 255
    local function lin(c)
        return c <= 0.03928 and (c / 12.92) or ((c + 0.055) / 1.055) ^ 2.4
    end
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
end

---@param hex_a string
---@param hex_b string
---@return number
function M.contrast_ratio(hex_a, hex_b)
    local l1 = M.relative_luminance(hex_a)
    local l2 = M.relative_luminance(hex_b)
    if l1 < l2 then
        l1, l2 = l2, l1
    end
    return (l1 + 0.05) / (l2 + 0.05)
end

--- Pick the first valid hex token from `candidates` meeting `min_ratio` against `bg_hex`.
--- Falls back to the highest-contrast candidate in the list (never introduces hardcoded colors).
---@param bg_hex string
---@param min_ratio number
---@param candidates (string|nil)[]
---@return string
local function pick_readable(bg_hex, min_ratio, candidates)
    local best = nil
    local best_ratio = -1
    for _, hex in ipairs(candidates) do
        if is_hex(hex) then
            local ratio = M.contrast_ratio(hex, bg_hex)
            if ratio >= min_ratio then
                return hex
            end
            if ratio > best_ratio then
                best = hex
                best_ratio = ratio
            end
        end
    end
    return best
end

-- ─── Highlight Application ────────────────────────────────────────────────

--- Enforce mandatory transparency on editor canvas groups while preserving foregrounds.
function M.enforce_transparency()
    for _, group in ipairs({ "Normal", "NormalNC", "EndOfBuffer" }) do
        local hl = vim.api.nvim_get_hl(0, { name = group, link = false })
        hl.bg = "NONE"
        hl.ctermbg = "NONE"
        vim.api.nvim_set_hl(0, group, hl)
    end
end

--- Apply a parsed Material You palette to Neovim highlight groups and terminal ANSI slots.
---@param pal table
local function apply_palette(pal)
    local c = pal.colors

    if vim.g.colors_name then
        vim.cmd("highlight clear")
    end
    vim.o.termguicolors = true
    vim.o.background = pal.darkmode and "dark" or "light"
    vim.g.colors_name = "end4-material"

    -- Preserve exact terminal ANSI palette (0..15) when present in material_colors.scss
    for i = 0, 15 do
        local t = c["term" .. i]
        if is_hex(t) then
            vim.g["terminal_color_" .. i] = t
        end
    end

    -- Core Material 3 surfaces & text roles
    local bg_ref = c.term0 or c.background or c.surface
    local fg = c.onSurface or c.onBackground or c.term7
    local fg_dim = c.onSurfaceVariant or c.outline
    local muted = c.outline
    local border = c.outlineVariant or c.surfaceVariant or c.outline

    local surf_low = c.surfaceContainerLow or c.surfaceContainer or c.surface
    local surf = c.surfaceContainer or c.surfaceContainerLow or c.surface
    local surf_high = c.surfaceContainerHigh or c.surfaceContainer or c.surfaceVariant
    local surf_highest = c.surfaceContainerHighest or c.surfaceBright or surf_high

    local primary = c.primary
    local on_primary = c.onPrimary or bg_ref
    local primary_cont = c.primaryContainer or surf_high
    local on_primary_cont = c.onPrimaryContainer or fg

    local secondary = c.secondary
    local secondary_cont = c.secondaryContainer or surf_high
    local on_secondary_cont = c.onSecondaryContainer or fg

    local tertiary = c.tertiary
    local tertiary_cont = c.tertiaryContainer or surf_high
    local on_tertiary_cont = c.onTertiaryContainer or fg

    local err = c.error
    local err_cont = c.errorContainer or surf_high
    local on_err_cont = c.onErrorContainer or fg

    local ok_col = pick_readable(bg_ref, 3.5, { c.success, c.term4, c.term2, primary })
    local ok_cont = c.successContainer or surf_high

    -- Syntax roles: prefer harmonized End4Dots terminal hues ($term1..$term6) when readable
    -- against the terminal surface, falling back to WCAG-guaranteed M3 accents in light mode.
    local syn_red = pick_readable(bg_ref, 3.8, { c.term1, c.error, c.onErrorContainer })
    local syn_warn = pick_readable(bg_ref, 3.8, { c.term2, c.tertiary, c.primary })
    local syn_yellow = pick_readable(bg_ref, 3.8, { c.term6, c.term3, c.secondary, c.tertiary })
    local syn_green = pick_readable(bg_ref, 3.8, { c.term4, c.success, c.primary })
    local syn_coral = pick_readable(bg_ref, 3.8, { c.term5, c.primary, c.tertiary })
    local syn_accent = pick_readable(bg_ref, 3.8, { c.primary, c.onPrimaryContainer })
    local syn_sec = pick_readable(bg_ref, 3.8, { c.tertiary, c.secondary, c.onTertiaryContainer })
    local comment_fg = pick_readable(bg_ref, 3.0, { c.outline, c.term8, c.onSurfaceVariant })

    local set = function(group, spec)
        vim.api.nvim_set_hl(0, group, spec)
    end

    -- ── Editor Canvas (Mandatory Transparent Background) ─────────────────
    set("Normal", { fg = fg, bg = "NONE" })
    set("NormalNC", { fg = fg_dim, bg = "NONE" })
    set("EndOfBuffer", { fg = border, bg = "NONE" })
    set("SignColumn", { fg = muted, bg = "NONE" })
    set("FoldColumn", { fg = muted, bg = "NONE" })
    set("LineNr", { fg = muted, bg = "NONE" })
    set("LineNrAbove", { fg = muted, bg = "NONE" })
    set("LineNrBelow", { fg = muted, bg = "NONE" })
    set("CursorLineNr", { fg = primary, bg = "NONE", bold = true })

    -- ── Cursor, Selection, Search & Folding ──────────────────────────────
    set("Cursor", { fg = on_primary, bg = primary })
    set("lCursor", { link = "Cursor" })
    set("TermCursor", { link = "Cursor" })
    set("CursorLine", { bg = surf_low })
    set("CursorColumn", { bg = surf_low })
    set("ColorColumn", { bg = surf_low })
    set("Visual", { fg = on_secondary_cont, bg = secondary_cont })
    set("VisualNOS", { link = "Visual" })
    set("Search", { fg = on_tertiary_cont, bg = tertiary_cont })
    set("IncSearch", { fg = on_primary, bg = primary, bold = true })
    set("CurSearch", { link = "IncSearch" })
    set("Substitute", { fg = on_err_cont, bg = err_cont })
    set("MatchParen", { fg = primary, bg = surf_highest, bold = true })
    set("Folded", { fg = fg_dim, bg = surf_low })

    -- ── Floating Windows, Popups, Splits & Bars ──────────────────────────
    set("NormalFloat", { fg = fg, bg = surf })
    set("FloatBorder", { fg = border, bg = surf })
    set("FloatTitle", { fg = primary, bg = surf, bold = true })
    set("Pmenu", { fg = fg, bg = surf })
    set("PmenuSel", { fg = on_primary_cont, bg = primary_cont, bold = true })
    set("PmenuSbar", { bg = surf_high })
    set("PmenuThumb", { bg = muted })
    set("StatusLine", { fg = fg, bg = surf })
    set("StatusLineNC", { fg = muted, bg = surf_low })
    set("WinBar", { fg = fg_dim, bg = "NONE" })
    set("WinBarNC", { fg = muted, bg = "NONE" })
    set("WinSeparator", { fg = border, bg = "NONE" })
    set("VertSplit", { link = "WinSeparator" })
    set("TabLine", { fg = fg_dim, bg = surf_low })
    set("TabLineFill", { fg = muted, bg = "NONE" })
    set("TabLineSel", { fg = on_primary_cont, bg = primary_cont, bold = true })
    set("BufferLineFill", { fg = muted, bg = "NONE" })

    -- ── Messages & UI Misc ───────────────────────────────────────────────
    set("NonText", { fg = border })
    set("Whitespace", { fg = border })
    set("SpecialKey", { fg = border })
    set("Conceal", { fg = muted })
    set("Title", { fg = primary, bold = true })
    set("Directory", { fg = syn_accent, bold = true })
    set("ErrorMsg", { fg = err, bold = true })
    set("WarningMsg", { fg = syn_warn, bold = true })
    set("MoreMsg", { fg = ok_col, bold = true })
    set("ModeMsg", { fg = primary, bold = true })
    set("Question", { fg = syn_sec })
    set("QuickFixLine", { fg = on_primary_cont, bg = primary_cont, bold = true })

    -- ── Standard Syntax Highlighting ─────────────────────────────────────
    set("Comment", { fg = comment_fg, italic = true })
    set("Constant", { fg = syn_red })
    set("String", { fg = syn_green })
    set("Character", { fg = syn_green })
    set("Number", { fg = syn_red })
    set("Boolean", { fg = syn_red, bold = true })
    set("Float", { fg = syn_red })
    set("Identifier", { fg = fg })
    set("Function", { fg = syn_accent })
    set("Statement", { fg = syn_coral })
    set("Conditional", { fg = syn_coral })
    set("Repeat", { fg = syn_coral })
    set("Label", { fg = syn_coral })
    set("Operator", { fg = fg_dim })
    set("Keyword", { fg = syn_coral, italic = true })
    set("Exception", { fg = err })
    set("PreProc", { fg = syn_sec })
    set("Include", { fg = syn_coral })
    set("Define", { fg = syn_coral })
    set("Macro", { fg = syn_sec })
    set("Type", { fg = syn_yellow })
    set("StorageClass", { fg = syn_coral })
    set("Structure", { fg = syn_yellow })
    set("Typedef", { fg = syn_yellow })
    set("Special", { fg = syn_sec })
    set("SpecialChar", { fg = syn_red })
    set("Tag", { fg = primary })
    set("Delimiter", { fg = fg_dim })
    set("Underlined", { fg = primary, underline = true })
    set("Error", { fg = err, bold = true })
    set("Todo", { fg = on_primary, bg = primary, bold = true })

    -- ── Treesitter & LSP Semantic Tokens (Standard Links) ────────────────
    set("@comment", { link = "Comment" })
    set("@variable", { fg = fg })
    set("@variable.builtin", { fg = syn_red, italic = true })
    set("@variable.parameter", { fg = fg_dim })
    set("@variable.member", { fg = syn_sec })
    set("@constant", { link = "Constant" })
    set("@constant.builtin", { fg = syn_red, bold = true })
    set("@string", { link = "String" })
    set("@string.escape", { fg = syn_sec })
    set("@number", { link = "Number" })
    set("@boolean", { link = "Boolean" })
    set("@function", { link = "Function" })
    set("@function.builtin", { fg = syn_accent, italic = true })
    set("@function.method", { link = "Function" })
    set("@constructor", { link = "Type" })
    set("@keyword", { link = "Keyword" })
    set("@keyword.return", { fg = syn_coral, bold = true })
    set("@operator", { link = "Operator" })
    set("@type", { link = "Type" })
    set("@type.builtin", { fg = syn_yellow, italic = true })
    set("@property", { fg = syn_sec })
    set("@punctuation.delimiter", { fg = fg_dim })
    set("@punctuation.bracket", { fg = fg_dim })
    set("@tag", { link = "Tag" })
    set("@tag.attribute", { fg = syn_sec })
    set("@markup.heading", { link = "Title" })
    set("@markup.link", { fg = primary, underline = true })
    set("@markup.raw", { fg = syn_green })

    -- ── Diagnostics, Diffs, Git & LSP References ─────────────────────────
    set("DiagnosticError", { fg = err })
    set("DiagnosticWarn", { fg = syn_warn })
    set("DiagnosticInfo", { fg = primary })
    set("DiagnosticHint", { fg = syn_green })
    set("DiagnosticOk", { fg = ok_col })
    set("DiagnosticUnderlineError", { sp = err, undercurl = true })
    set("DiagnosticUnderlineWarn", { sp = syn_warn, undercurl = true })
    set("DiagnosticUnderlineInfo", { sp = primary, undercurl = true })
    set("DiagnosticUnderlineHint", { sp = syn_green, undercurl = true })
    set("LspReferenceText", { bg = surf_high })
    set("LspReferenceRead", { bg = surf_high })
    set("LspReferenceWrite", { bg = surf_highest })
    set("LspInlayHint", { fg = comment_fg, bg = "NONE", italic = true })

    set("Added", { fg = ok_col })
    set("Changed", { fg = syn_warn })
    set("Removed", { fg = err })
    set("DiffAdd", { bg = ok_cont })
    set("DiffChange", { bg = surf_high })
    set("DiffDelete", { fg = err, bg = err_cont })
    set("DiffText", { fg = on_primary_cont, bg = primary_cont })

    -- Minimal high-signal integration groups that do not inherit from core Vim groups
    set("SnacksDashboardHeader", { fg = primary, bold = true })
    set("SnacksDashboardKey", { fg = syn_coral, bold = true })
    set("SnacksDashboardIcon", { fg = syn_accent })
    set("SnacksDashboardDesc", { fg = fg })
    set("SnacksDashboardFooter", { fg = comment_fg, italic = true })
    set("FlashLabel", { fg = on_primary, bg = primary, bold = true })
    set("FlashMatch", { fg = on_secondary_cont, bg = secondary_cont })
    set("DapStoppedLine", { bg = primary_cont })

    M.enforce_transparency()
end

--- Refresh loaded UI plugins that cache highlight colors (guarded, zero hard dependency).
local function refresh_ui()
    if package.loaded["lualine"] then
        pcall(function()
            local lualine = require("lualine")
            local cfg = lualine.get_config()
            if type(cfg) == "table" then
                lualine.setup(cfg)
            end
        end)
    end
    pcall(vim.cmd, "redrawstatus")
end

-- ─── Public Apply, Reload & File Watcher API ──────────────────────────────

--- Apply the End4Dots Material You colorscheme.
--- If no valid palette exists yet on startup, falls back passively to `catppuccin-mocha`.
--- If a previous valid palette is active during a reload error, retains it cleanly.
---@param opts? { silent?: boolean }
---@return boolean ok
---@return string|nil info
function M.apply(opts)
    opts = opts or {}
    local pal, path, hash, err = M.load_palette()

    if pal then
        state.palette = pal
        state.source_path = path
        state.last_hash = hash
        apply_palette(pal)
        return true, path
    end

    -- Retain last valid palette during temporary regeneration failures
    if state.palette then
        apply_palette(state.palette)
        if not opts.silent then
            vim.notify(
                "[end4-material] Palette unreadable (" .. tostring(err) .. "); retaining last valid palette.",
                vim.log.levels.WARN
            )
        end
        return false, err
    end

    -- Startup fallback when End4Dots has not generated a palette on this machine
    local function load_fallback()
        local ok_lazy, lazy = pcall(require, "lazy")
        if ok_lazy then
            pcall(lazy.load, { plugins = { "catppuccin" } })
        end
        pcall(vim.cmd.colorscheme, "catppuccin-mocha")
        M.enforce_transparency()
    end

    load_fallback()
    if vim.g.colors_name ~= "catppuccin-mocha" then
        -- Deferred once if invoked re-entrantly while lazy.nvim is still initializing
        vim.schedule(load_fallback)
    end
    if not opts.silent then
        vim.notify("[end4-material] " .. tostring(err) .. " — falling back to catppuccin-mocha.", vim.log.levels.WARN)
    end
    return false, err
end

--- Re-read the palette file and re-apply highlights if valid and changed (or forced).
---@param opts? { force?: boolean, silent?: boolean }
---@return boolean updated
function M.reload(opts)
    opts = opts or {}
    local pal, path, hash, err = M.load_palette()
    if not pal then
        -- Keep last valid palette intact during partial writes or transient failures
        if not opts.silent and err then
            vim.notify("[end4-material] Reload skipped: " .. err, vim.log.levels.WARN)
        end
        return false
    end

    if not opts.force and state.last_hash == hash and vim.g.colors_name == "end4-material" then
        return false
    end

    state.palette = pal
    state.source_path = path
    state.last_hash = hash

    if vim.g.colors_name == "end4-material" or opts.force then
        apply_palette(pal)
        refresh_ui()
        return true
    end
    return false
end

local function close_handle(handle)
    if handle then
        pcall(function()
            if not handle:is_closing() then
                handle:stop()
                handle:close()
            end
        end)
    end
end

--- Stop and clean up the libuv directory watcher and debounce timers.
function M.stop_watcher()
    close_handle(state.debounce_timer)
    close_handle(state.retry_timer)
    close_handle(state.fs_event)
    state.debounce_timer = nil
    state.retry_timer = nil
    state.fs_event = nil
end

--- Watch End4Dots's generated directory for live wallpaper/theme updates.
--- Watches the parent directory (not the file inode) to survive atomic `mv` replacements
--- as well as in-place `>` redirection writes, with debounce and partial-write retry.
---@return boolean started
function M.start_watcher()
    M.stop_watcher()

    local scss_path, json_path = M.palette_paths()
    local watch_dir = vim.fs.dirname(scss_path)
    local scss_name = vim.fs.basename(scss_path)
    local json_name = vim.fs.basename(json_path)

    local st = uv.fs_stat(watch_dir)
    if not st or st.type ~= "directory" then
        return false
    end

    local fs_event = uv.new_fs_event()
    local debounce = uv.new_timer()
    local retry = uv.new_timer()
    if not fs_event or not debounce or not retry then
        close_handle(fs_event)
        close_handle(debounce)
        close_handle(retry)
        return false
    end

    local function attempt_reload(allow_retry)
        local pal, path, hash = M.load_palette()
        if not pal then
            if allow_retry and state.retry_timer and not state.retry_timer:is_closing() then
                state.retry_timer:stop()
                state.retry_timer:start(250, 0, function()
                    vim.schedule(function()
                        attempt_reload(false)
                    end)
                end)
            end
            return
        end

        if state.last_hash == hash and vim.g.colors_name == "end4-material" then
            return
        end

        state.palette = pal
        state.source_path = path
        state.last_hash = hash

        if vim.g.colors_name == "end4-material" then
            apply_palette(pal)
            refresh_ui()
        end
    end

    local ok_start = pcall(fs_event.start, fs_event, watch_dir, {}, function(err, fname)
        if err then
            vim.schedule(function()
                M.stop_watcher()
            end)
            return
        end

        if fname ~= nil and fname ~= scss_name and fname ~= json_name then
            return
        end

        if state.debounce_timer and not state.debounce_timer:is_closing() then
            state.debounce_timer:stop()
            state.debounce_timer:start(150, 0, function()
                vim.schedule(function()
                    attempt_reload(true)
                end)
            end)
        end
    end)

    if not ok_start then
        close_handle(fs_event)
        close_handle(debounce)
        close_handle(retry)
        return false
    end

    state.fs_event = fs_event
    state.debounce_timer = debounce
    state.retry_timer = retry
    return true
end

--- Read-only snapshot of active palette state (useful for diagnostics and tests).
---@return table
function M.status()
    return {
        colors_name = vim.g.colors_name,
        background = vim.o.background,
        source_path = state.source_path,
        source_kind = state.palette and state.palette.source or nil,
        darkmode = state.palette and state.palette.darkmode or nil,
        watching = state.fs_event ~= nil and not state.fs_event:is_closing(),
        has_palette = state.palette ~= nil,
    }
end

return M
