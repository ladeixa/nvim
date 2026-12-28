# Customization Guide

All personal configuration lives cleanly inside `nvim/lua/config/` and `nvim/lua/plugins/`. Follow LazyVim's extension rules: merge `opts` or `keys`, and avoid replacing upstream `config()` blocks.

---

## 1. Switching or Disabling Material You

### Switch Permanently to Catppuccin Mocha (or Another Theme)
Edit `nvim/lua/plugins/colorscheme.lua`:

```lua
return {
    {
        "LazyVim/LazyVim",
        opts = {
            colorscheme = "catppuccin-mocha", -- or "tokyonight", etc.
        },
    },
    -- ...
}
```

### Disable the Live File Watcher
In `nvim/lua/config/autocmds.lua`, comment out `material_you.start_watcher()`.

### Point Material You at a Custom Palette File
Set the environment variable `END4_COLORS_FILE=/path/to/material_colors.scss` (or set `vim.g.end4_colors_file` in `nvim/lua/config/options.lua`).

### Make Floating Windows Transparent Too (Optional)
By default, `NormalFloat` uses Material 3 `surfaceContainer` so popups remain readable over transparent terminals. To make floats transparent as well, set `bg = "NONE"` for `NormalFloat` and `FloatBorder` in `nvim/lua/config/material_you.lua`.

---

## 2. Adding a New Language to the `<F5>` Runner

Open `nvim/lua/config/languages.lua` and add one entry to `M.strategies` using direct `argv` arrays (no `sh -c`):

```lua
local function zig_strategy(ctx)
    if not build.is_executable("zig") then
        return { ok = false, err = "Zig compiler (`zig`) not found in PATH." }
    end
    local root = not ctx.single_file and build.find_project_root(ctx.dir, { "build.zig" }) or nil
    if root then
        return { ok = true, steps = { { "zig", "build", "run" } }, cwd = root, label = "Zig (zig build run)" }
    end
    return { ok = true, steps = { { "zig", "run", ctx.file } }, cwd = ctx.dir, label = "Zig (zig run)" }
end
```

Then register `zig = zig_strategy` inside `M.strategies`. To add LSP + Treesitter for Zig, run `:LazyExtras` and enable `lang.zig`.

---

## 3. Enabling Additional LazyVim Extras

Run `:LazyExtras` inside Neovim and press `x` on any extra (saved automatically into `nvim/lazyvim.json`):
- `lang.go`, `lang.typescript`, `lang.java`, `lang.dotnet`, `lang.kotlin`, `lang.php`, `lang.ruby`
- `editor.overseer` (interactive task runner UI for complex multi-target repos)

---

## 4. Indentation & Compiler Preferences

- **Indentation:** Global 4-space indentation is set in `nvim/lua/config/options.lua`, and C/C++ 4-space indentation is enforced in `nvim/lua/config/autocmds.lua`. To switch C/C++ to 8-wide real tabs (Linux kernel style), set `expandtab = false` and `shiftwidth/tabstop/softtabstop = 8` in `autocmds.lua`.
- **C/C++ Compiler:** Both `runner.lua` and `debugging.lua` honor `CC` and `CXX` environment variables (`CC=clang CXX=clang++ nvim`), falling back to `gcc`/`clang`/`cc` and `g++`/`clang++`/`c++`.

---

## 5. Dashboard Quotes & Header

- Add or remove startup quotes in `nvim/lua/config/quotes.lua` (plain Lua array of strings).
- Edit the ASCII art header in `nvim/lua/plugins/dashboard.lua`.
