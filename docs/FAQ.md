# Frequently Asked Questions (FAQ)

Every answer below is verified against the actual Lua implementation in `nvim/`.

---

### Does this work without End4Dots?
**Yes.** If `~/.local/state/quickshell/user/generated/material_colors.scss` (and `colors.json`) does not exist on your machine, `lua/config/material_you.lua` automatically falls back to `catppuccin-mocha` (`lazy = true` in `lua/plugins/colorscheme.lua`) with transparent `Normal`, `NormalNC`, and `EndOfBuffer` backgrounds and zero startup errors.

### Does it require Hyprland?
**No.** Neovim itself has zero Hyprland dependency. End4Dots happens to run on Hyprland + Quickshell, which generates `material_colors.scss`, but this configuration works on any Linux desktop (Wayland, X11, TTY, or SSH) and falls back cleanly when End4Dots isn't present.

### Does it work in Kitty and other terminals?
**Yes.** It was verified in Kitty (`background_opacity 0.85`), and works in any modern truecolor terminal emulator (Alacritty, Foot, Ghostty, WezTerm, Konsole, GNOME Terminal, etc.). Because `Normal`, `NormalNC`, and `EndOfBuffer` have `bg = NONE`, whatever background color or opacity your terminal emulator configures will show through automatically.

### Does it support Fish, Bash, and Zsh?
- **Fish (`4.10.0`) & Bash (`5.3.20`):** Fully tested end-to-end (startup, plugins, `<F5>` runner, C/C++ builds, interactive terminal I/O, process termination, spaces in paths, and `codelldb` DAP).
- **Zsh:** All custom process calls use direct `argv` arrays (zero `sh -c`, zero `vim.o.shell` overrides), and `install.sh` is strictly POSIX `/bin/sh`. However, Zsh was **not installed** on the test machine, so live Zsh execution is marked `NOT TESTED`.
- See [SHELL_COMPATIBILITY.md](SHELL_COMPATIBILITY.md) for the full audit.

### How does Material You synchronization work?
`lua/config/material_you.lua` parses End4Dots's `~/.local/state/quickshell/user/generated/material_colors.scss` in pure Lua, extracting `$darkmode`, all Material 3 semantic tokens (`$surface*`, `$onSurface*`, `$primary*`, `$secondary*`, `$tertiary*`, `$error*`, `$success*`, `$outline*`), and all 16 harmonized ANSI terminal colors (`$term0`–`$term15`). It sets `vim.g.terminal_color_0..15` verbatim and applies WCAG contrast-checked highlight groups while keeping editor backgrounds transparent. See [MATERIAL_YOU.md](MATERIAL_YOU.md).

### Does the theme update automatically when I change wallpapers?
**Yes.** On `VeryLazy`, `lua/config/autocmds.lua` starts a libuv directory watcher (`vim.uv.new_fs_event()`) on `~/.local/state/quickshell/user/generated/`. When End4Dots regenerates `material_colors.scss`, Neovim debounces 150ms (with a 250ms retry if caught mid-write), re-parses the palette, updates highlights and `lualine`, and preserves transparency automatically. You can also run `:MaterialYouReload` manually at any time.

### How do I disable Material You synchronization?
1. In `nvim/lua/plugins/colorscheme.lua`, change `colorscheme = "end4-material"` to `"catppuccin-mocha"` (or your preferred colorscheme).
2. In `nvim/lua/config/autocmds.lua`, comment out `material_you.start_watcher()`.
See [CUSTOMIZATION.md](CUSTOMIZATION.md) for exact snippets.

### How do I switch colorschemes?
Temporarily during a session: run `:colorscheme catppuccin-mocha` (or any installed theme). Permanently: edit `opts.colorscheme` in `nvim/lua/plugins/colorscheme.lua`. Your `ColorScheme` autocmd in `autocmds.lua` keeps `Normal`, `NormalNC`, and `EndOfBuffer` transparent across any colorscheme switch.

### How do I add another programming language?
1. **Execution (`<F5>`):** Add a single strategy function to `M.strategies` in `nvim/lua/config/languages.lua` returning `{ ok = true, steps = { { ... } }, cwd = ..., label = ... }`. No edits to `runner.lua`, `build.lua`, or `keymaps.lua` are needed.
2. **LSP, Formatting & DAP:** Run `:LazyExtras` inside Neovim and enable the official `lang.<name>` extra (e.g., `lang.go`, `lang.typescript`, `lang.java`, `lang.dotnet`).

### How do I install language runtimes?
System packages are **never** installed automatically by default. You can use the opt-in dependency installer in `install.sh` (supported on **Arch Linux / `pacman`**, **Debian & Ubuntu / `apt-get`**, and **Fedora / `dnf`**):
- Interactive menu: `./install.sh --install-deps`
- Specific languages: `./install.sh --install-deps --language cpp --language python`
- Select all: `./install.sh --install-deps --all`
- Inspect package mappings first: `./install.sh --list-deps`

Or install runtimes manually through your OS package manager or version manager (`rustup`, `uv`, `nvm`, `SDKMAN!`). LSP servers, formatters, linters, and DAP adapters (`clangd`, `codelldb`, `basedpyright`, `ruff`, `debugpy`, `rust-analyzer`, `lua-language-server`, `stylua`, `shfmt`) are managed inside Neovim via `:Mason` — not duplicated by `install.sh`. See [DEPENDENCIES.md](DEPENDENCIES.md).

### Does `install.sh` automatically run `sudo` or install AUR packages?
**No.** Default `./install.sh` only installs the Neovim configuration and asks `[y/N]` (default No) before even opening the optional dependency menu. When you explicitly request `--install-deps`, `install.sh` displays the exact package list and command, asks for confirmation before invoking `sudo`, preserves native package manager prompts (no `--noconfirm` / `-y`), never installs AUR packages automatically, and never executes `curl | sh`.

### How do I update LazyVim and plugins?
Follow the isolated staging and regression workflow in [UPGRADE_GUIDE.md](UPGRADE_GUIDE.md), or run `:Lazy update` after backing up `lazy-lock.json` so you can always roll back with `:Lazy restore`.

### How do I restore my previous Neovim configuration?
Run `./install.sh --rollback` (restores the newest `~/.config/nvim.backup-*`), or specify a backup explicitly with `./install.sh --rollback ~/.config/nvim.backup-YYYYMMDD-HHMMSS`.

### What happens if the Material You palette file is missing or partially written?
- **Missing at startup:** Falls back cleanly to `catppuccin-mocha` with transparent backgrounds and a single warning notification.
- **Truncated / partially written during live wallpaper switch:** Validation rejects incomplete writes, retries once after 250ms, and **retains the last valid palette** so your editor never flashes broken or opaque colors.
