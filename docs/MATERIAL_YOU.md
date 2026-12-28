# End4Dots Material You Color Synchronization

Neovim synchronizes directly with End4Dots's generated Material You palette — using zero extra plugins and requiring zero modifications to End4Dots or Kitty.

---

## 1. Source of Truth

On every wallpaper or theme change, End4Dots (`~/.config/quickshell/ii/scripts/colors/switchwall.sh`) runs `matugen` followed by `generate_colors_material.py` and `applycolor.sh`:

1. **Primary source:** `~/.local/state/quickshell/user/generated/material_colors.scss`
   - Contains `$darkmode` (`True`/`False`), all 54 Material 3 semantic tokens (`$surface*`, `$onSurface*`, `$primary*`, `$secondary*`, `$tertiary*`, `$error*`, `$success*`, `$outline*`), and all 16 harmonized ANSI colors (`$term0`–`$term15`, used by `applycolor.sh` to generate Kitty's theme).
2. **Secondary fallback:** `~/.local/state/quickshell/user/generated/colors.json` (if `.scss` is absent).
3. **Passive colorscheme fallback:** `catppuccin-mocha` (`lazy = true`, unloaded during normal startups) if launched on a machine without End4Dots.

> **Isolated `XDG_STATE_HOME` support:** `lua/config/material_you.lua` resolves `~/.local/state/quickshell/user/generated/` from `$HOME` rather than `stdpath("state")`, so launching the review config with an isolated `XDG_STATE_HOME` still picks up your live End4Dots palette automatically. (For safe testing, set `END4_COLORS_FILE` or `vim.g.end4_colors_file`.)

---

## 2. Transparency & Contrast Guarantees

- **Mandatory terminal transparency:** `Normal`, `NormalNC`, and `EndOfBuffer` (plus `SignColumn`, `FoldColumn`, `LineNr`, `CursorLineNr`, `TabLineFill`, `BufferLineFill`) always have `bg = NONE` / `ctermbg = NONE` so your terminal emulator's background opacity (e.g., Kitty's `background_opacity 0.85`) shows through cleanly.
- **Readable floating surfaces:** `NormalFloat`, `FloatBorder`, and `Pmenu` use Material 3 `surfaceContainer` so popups, completions, and hovers stay legible over transparent terminals.
- **Exact ANSI sync:** `vim.g.terminal_color_0` through `vim.g.terminal_color_15` are populated verbatim from `$term0`–`$term15`.
- **Dark & light mode contrast:** `$darkmode` sets `vim.o.background` automatically. Syntax highlights prefer End4Dots's harmonized `$term1`–`$term6` accents when they meet WCAG contrast (`>= 3.8:1`) against the terminal surface, automatically selecting from the palette's own Material 3 semantic tokens (`primary`, `secondary`, `tertiary`, `success`, `error`) when a light-mode pastel ANSI color would otherwise wash out. Zero hardcoded substitute hex values exist.

---

## 3. Live Dynamic Reloading

- `lua/config/autocmds.lua` starts a libuv directory watcher (`vim.uv.new_fs_event()`) on `~/.local/state/quickshell/user/generated/` on `VeryLazy` and stops it cleanly on `VimLeavePre`.
- Watching the **parent directory** catches both in-place `>` redirection writes (used by `switchwall.sh`) and atomic `mv` replacements.
- **Resilience:** 150ms debounce + 250ms partial-write retry + strict hex/required-token validation. If `material_colors.scss` is truncated mid-write or temporarily invalid, Neovim **retains the last valid palette** without crashing or flashing opaque backgrounds.
- **Manual reload command:** `:MaterialYouReload` (or `:colorscheme end4-material`).
