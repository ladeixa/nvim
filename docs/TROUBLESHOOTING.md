# Troubleshooting

## 1. Editor Background Is Opaque Instead of Transparent
- Check active colorscheme and highlight groups inside Neovim:
  ```vim
  :echo g:colors_name
  :hi Normal
  :hi NormalNC
  :hi EndOfBuffer
  ```
- None of those three should show `guibg=...` or `ctermbg=...`.
- Confirm your terminal emulator actually has background opacity enabled (e.g., `background_opacity 0.85` in Kitty).
- If you switched to `:colorscheme catppuccin` on Neovim 0.13 before `catppuccin/nvim` loaded, Neovim 0.13's built-in `/usr/share/nvim/runtime/colors/catppuccin.vim` is opaque; use `:colorscheme catppuccin-mocha` or `:colorscheme end4-material`.

## 2. Material You Colors Didn't Update After Changing Wallpaper
- Check watcher and palette state inside Neovim:
  ```vim
  :lua print(vim.inspect(require("config.material_you").status()))
  ```
- Verify `source_path` exists and `watching = true`.
- Run `:MaterialYouReload` to force a reload and surface any parse warning.
- Check that End4Dots terminal/app theming is enabled (`enableAppsAndShell: true` in `~/.config/illogical-impulse/config.json`).

## 3. Python LSP (`basedpyright`), Formatter (`ruff`), or Debugger (`debugpy`) Missing
- Run `:Mason` inside Neovim and verify `basedpyright`, `ruff`, and `debugpy` are installed.
- On Arch Linux, you can also install `ruff` and `basedpyright` natively (`sudo pacman -S ruff basedpyright`).
- For virtual environments, press `<leader>cv` (`:VenvSelect`) in a Python buffer; the `<F5>` runner also auto-detects `$VIRTUAL_ENV`, `.venv`, and `venv`.

## 4. `rust-analyzer` Reports Missing `rust-src` Sysroot
- On Arch Linux (system `rust` package): install standard library sources with `sudo pacman -S rust-src`.
- With `rustup`: run `rustup component add rust-src`.

## 5. C/C++ `<F5>` Asks to Choose Between Make and CMake
- This is intentional: both `Makefile` and `CMakeLists.txt` exist in the same directory (without a `CMakeCache.txt` from an in-source CMake build). Pick your intended build system, or press `<leader>rR` to compile only the currently open single file.

## 6. DAP Build Fails or Breakpoint Not Hit
- When a DAP build fails, Neovim automatically opens the **quickfix list** (`:copen`) with full compiler diagnostics and aborts the debug launch (`dap.ABORT`) without reusing stale binaries.
- Verify `codelldb` is installed via `:Mason` (`:echo exepath("codelldb")`).
- For C/C++ Makefile projects, ensure your Makefile compiles with `-g` debug symbols.

## 7. Running `:!` Commands When Launched from Fish
- The custom runner, build system, and DAP never invoke `vim.o.shell` (they pass direct `argv` arrays), so Fish works seamlessly.
- However, manual `:!` ex-commands inside Neovim use `vim.o.shell` (`fish` when launched from Fish), so use Fish syntax in `:!` or run interactive shell commands inside `<C-/>` (`Snacks.terminal`).

## 8. Plugin Update Broke Something
- Roll back plugins to the last working lockfile with `:Lazy restore`.
- Or restore your entire previous `~/.config/nvim` backup with `./install.sh --rollback`.

## 9. `./install.sh --install-deps` Issues

### Unsupported Linux Distribution or Missing Package Manager
- Automatic dependency installation supports **Arch Linux (`pacman`)**, **Debian / Ubuntu (`apt-get`)**, and **Fedora (`dnf`)**.
- On other distributions (NixOS, Alpine, Void, openSUSE, Gentoo, macOS), run `./install.sh --list-deps` or check [DEPENDENCIES.md](DEPENDENCIES.md) and install the toolchains using your native package manager or version manager.

### Missing `sudo` or Insufficient Privileges
- If `sudo` is not installed and you are not running as `root`, `install.sh` refuses to fail silently and prints the exact package manager command to run manually as `root`.

### Package Unavailable in Official Repositories (e.g., `tsx`, Fedora `gradle`/`kotlin`, Debian/Ubuntu `dotnet-sdk`)
- `install.sh` never guesses or silently substitutes unrelated packages. When a tool is unavailable in official repositories, it prints a warning with a manual installation hint while still installing the remaining valid packages in your selection.

### Non-Interactive Shell / Piped Stdin
- When stdin/stdout is not a TTY, `./install.sh` skips the interactive menu safely. Pass explicit flags instead:
  ```sh
  ./install.sh --install-deps --language cpp,python --dry-run
  ./install.sh --install-deps --language cpp,python --yes
  ```
- Note that native package manager prompts (`pacman`, `apt-get`, `dnf`) still stay active unless you run your package manager directly.

### Interrupted or Failed Package Installation (Network Offline / Mirror Error)
- If you press `Ctrl-C` or the package manager exits non-zero (for example, when offline, declining the package manager prompt, or hitting a mirror error), `install.sh` refreshes the native package DB, separates **Successfully installed** from **Failed / still missing** packages, prints a safe retry command targeting only the failed packages, and offers an interactive `[r]` Retry / `[b]` Back recovery prompt. It never claims success after an error or interruption.

### Disabling ANSI Colors / Plain Terminal Mode
- `install.sh` automatically disables colors when stdout is not a TTY, `TERM=dumb`, or `NO_COLOR` is set (non-empty). You can also force plain ASCII output explicitly with `./install.sh --no-color --install-deps`. All menu and summary output uses strictly 7-bit ASCII (no Nerd Font or Unicode required) and adapts automatically to narrow terminal widths (`< 80` columns).

### Debian / Ubuntu `fd` Command Name
- On Debian and Ubuntu, the official `fd-find` package installs the executable as `fdfind` (not `fd`). `install.sh --check-deps` and post-install verification recognize both `fd` and `fdfind`. If you also want `fd` in your shell `PATH`, create a user symlink: `ln -s "$(command -v fdfind)" ~/.local/bin/fd`.
