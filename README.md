# ladeixa/nvim

A minimal, maintainable, upgrade-friendly **LazyVim** configuration for **Neovim 0.11.2+** with live **End4Dots Material You** wallpaper color synchronization, transparent terminal background support, an extensible shell-independent multi-language code runner, and asynchronous DAP debugging.

- **Repository:** [https://github.com/ladeixa/nvim](https://github.com/ladeixa/nvim)
- **License:** [MIT](LICENSE)

---

## Screenshots

> *Screenshots are not included yet. Recommended captures to add under `assets/` before publishing:*
> - `assets/dashboard.png` — Startup Snacks dashboard with Material You colors and transparent Kitty background
> - `assets/editor.png` — Code buffer with LSP diagnostics, Treesitter highlighting, and floating hover window
> - `assets/runner.png` — `<F5>` multi-language runner output split (C++/Python/Rust)
> - `assets/debugging.png` — `nvim-dap` + `dap-ui` session stopped at a breakpoint

| Dashboard (Material You Dark) | Code & LSP (Transparent Terminal) |
|---|---|
| `![Dashboard](assets/dashboard.png)` | `![Editor](assets/editor.png)` |

| Multi-Language Runner (`<F5>`) | DAP Debugging (`<leader>du`) |
|---|---|
| `![Runner](assets/runner.png)` | `![Debugging](assets/debugging.png)` |

---

## Highlights & Features

- **LazyVim Foundation (Upgrade-Friendly):** Built on official LazyVim extras (`dap.core`, `lang.clangd`, `lang.python`, `lang.rust`) with thin `opts` overrides, zero copied upstream `config()` blocks, zero LazyVim internal API calls, and a reproducible `lazy-lock.json`.
- **Live End4Dots Material You Sync (`end4-material`):** Reads `~/.local/state/quickshell/user/generated/material_colors.scss` directly, preserving exact Material 3 semantic tokens and harmonized ANSI colors (`$term0`–`$term15`) with automatic `inotify` live reload on wallpaper/theme changes (supports dark & light modes with WCAG contrast-aware token selection and passive `catppuccin-mocha` fallback).
- **Mandatory Terminal Transparency:** `Normal`, `NormalNC`, and `EndOfBuffer` stay `bg = NONE` across startup, colorscheme reapplication, and live palette reloads so your terminal emulator's background opacity shows through while floating windows remain readable.
- **Shell-Independent Multi-Language Runner (`<F5>`):** Executes **13+ languages** via direct `argv` arrays (`jobstart(..., { term = true })`, zero `sh -c`) — works identically when launched from **Fish**, **Bash**, or **Zsh**. Supports standalone files, project build systems (Make, CMake, Cargo workspaces, Go modules, Maven/Gradle, npm/pnpm/yarn/bun, .NET, Bundler), ambiguity prompts, interactive stdin, auto-save, and zero orphan processes.
- **Asynchronous DAP Debugging (`<leader>d*`):** Uses official LazyVim `dap.core` keybindings + shared `config.build` async `vim.system()` compilation inside `nvim-dap` coroutines (separate C/C++/Rust builds, Cargo workspace JSON artifact resolution, quickfix diagnostics, zero stale binary reuse).
- **Dashboard Showcase:** Custom Snacks dashboard with 920 curated developer, Linux, Neovim, Hyprland, DevOps, and networking jokes (`lua/config/quotes.lua`).

---

## Supported Languages & Tools

| Language | Runner (`<F5>`) | Project Builds | LSP (Day 1 / Extra) | Formatting / Linting | DAP Debugging |
|---|---|---|---|---|---|
| **C** | `gcc`/`clang` (`-std=c17`, current file only) | Make, CMake | `clangd` (**Day 1**) | `clangd --clang-tidy` | **Day 1** (`codelldb`) |
| **C++** | `g++`/`clang++` (`-std=c++20`, current file only) | Make, CMake | `clangd` + `clangd_extensions` (**Day 1**) | `clangd --clang-tidy` | **Day 1** (`codelldb`) |
| **Python** | Active venv / `.venv` / `python3` | Auto venv detection | `basedpyright` + `ruff` (**Day 1**) | `ruff` + `ruff_format` | **Day 1** (`debugpy`) |
| **Rust** | `rustc -g` (to cache) | Cargo crates & workspaces | `rustaceanvim` + `crates.nvim` (**Day 1**) | `clippy` + `rustfmt` | **Day 1** (`codelldb`) |
| **Go** | `go run <file>` | `go.mod` / `go.work` | `:LazyExtras` -> `lang.go` | Via `lang.go` | Via `lang.go` (`delve`) |
| **Java** | `java <file>` (JDK 11+) | Maven, Gradle | `:LazyExtras` -> `lang.java` | Via `lang.java` | Via `lang.java` |
| **JavaScript** | `node` / `bun` / `deno` | `package.json` (`npm`/`pnpm`/`yarn`/`bun`) | `:LazyExtras` -> `lang.typescript` | Via extras | Via `lang.typescript` |
| **TypeScript** | `tsx` / `bun` / `deno` / `node` | `package.json` scripts | `:LazyExtras` -> `lang.typescript` | Via extras | Via `lang.typescript` |
| **C#** | Project required | `*.csproj` / `*.sln` (`dotnet run`) | `:LazyExtras` -> `lang.dotnet` | Via `lang.dotnet` | Via `lang.dotnet` |
| **Kotlin** | `kotlinc` -> cache JAR | Gradle (`./gradlew run`) | `:LazyExtras` -> `lang.kotlin` | Via `lang.kotlin` | Limited via `lang.kotlin` |
| **PHP** | `php <file>` | Direct | `:LazyExtras` -> `lang.php` | Via `lang.php` | Via `lang.php` |
| **Ruby** | `ruby <file>` | `Gemfile` (`bundle exec`) | `:LazyExtras` -> `lang.ruby` | Via `lang.ruby` | Via `lang.ruby` |
| **Bash / Sh / Fish / Zsh** | Native shell interpreter | Standalone | Optional | `shfmt` / `fish_indent` | Execution only |
| **Lua** | `nvim -l <file>` | Standalone | `lua_ls` + `lazydev` (**Day 1**) | `stylua` (**Day 1**) | Optional (`dap.nlua`) |

Full details: [docs/LANGUAGE_SUPPORT.md](docs/LANGUAGE_SUPPORT.md).

---

## Installation

### Quick Install (Works from Fish, Bash, and Zsh)

```sh
git clone https://github.com/ladeixa/nvim.git
cd nvim
./install.sh
```

`install.sh` is strictly POSIX `/bin/sh`:
- Never silently overwrites an existing `~/.config/nvim` — prompts explicitly and creates a timestamped backup (`~/.config/nvim.backup-YYYYMMDD-HHMMSS`).
- Validates required vs. optional dependencies (`--check-deps`, read-only) and **never** installs system packages automatically.
- After installing interactively, offers an **opt-in dependency setup menu** for Arch Linux (`pacman`), Debian/Ubuntu (`apt-get`), and Fedora (`dnf`).
- Supports `--dry-run`, `--update`, `--uninstall`, `--rollback`, `--check-deps`, `--list-deps`, `--install-deps`, `--all`, `--language`, and `--target DIR`.
- After installation, launch normally with `nvim` — Neovim uses standard XDG paths (`~/.config/nvim`, `~/.local/share/nvim`, `~/.local/state/nvim`, `~/.cache/nvim`) with zero dependency on the cloned repo directory.

### Optional Dependency Setup (Opt-In)

System packages are strictly opt-in. The POSIX terminal UI queries your native package database read-only to show installed/partial/missing status, supports inspecting per-language package & Mason details (`d <#>`), lets you navigate **Back** (`b`) from the 4-section summary without losing selections, supports partial-failure retry, respects `NO_COLOR` / `--no-color`, and always displays the exact command before requesting `sudo` confirmation:

```sh
./install.sh --list-deps                                 # Inspect package mappings & live status
./install.sh --install-deps                              # Interactive ASCII dependency selection UI
./install.sh --install-deps --all                        # Select all supported categories
./install.sh --install-deps --language cpp               # Install C / C++ toolchain
./install.sh --install-deps --language python --language rust
./install.sh --install-deps --language cpp,python --dry-run
./install.sh --no-color --install-deps                   # Plain-text mode (also respects NO_COLOR)
```

Supported native package managers: **Arch Linux (`pacman`)**, **Debian / Ubuntu (`apt-get`)**, and **Fedora (`dnf`)**. Unsupported distributions and unavailable packages print clear manual installation hints instead of failing or guessing.

### Preview Without Touching `~/.config/nvim`

Works verbatim in **Fish, Bash, and Zsh**:

```sh
env \
  XDG_CONFIG_HOME="$PWD" \
  XDG_DATA_HOME="$HOME/.local/share/nvim-preview" \
  XDG_STATE_HOME="$HOME/.local/state/nvim-preview" \
  XDG_CACHE_HOME="$HOME/.cache/nvim-preview" \
  NVIM_APPNAME="nvim" \
  nvim
```

### Update, Uninstall, and Rollback

```sh
./install.sh --update        # Creates a fresh timestamped backup before updating
./install.sh --uninstall     # Removes ~/.config/nvim only; keeps backups & plugin data
./install.sh --rollback      # Restores the most recent ~/.config/nvim.backup-*
```

Full guide: [docs/INSTALLATION.md](docs/INSTALLATION.md) and [docs/UPGRADE_GUIDE.md](docs/UPGRADE_GUIDE.md).

---

## Dependencies

Tooling is cleanly split across three layers with zero duplication:
1. **System packages (opt-in via `./install.sh --install-deps` or your OS package manager):** Compilers, runtimes, build systems, and CLI tools (`git`, `ripgrep`, `fd`, `curl`, `unzip`, clipboard utilities, `gcc`/`clang`, `make`, `cmake`, `python3`, `rustc`/`cargo`, `go`, `nodejs`, etc.).
2. **Mason (`:Mason` inside Neovim):** Automatically manages LSP servers, formatters, linters, and DAP debuggers (`clangd`, `codelldb`, `basedpyright`, `ruff`, `debugpy`, `rust-analyzer`, `lua-language-server`, `stylua`, `shfmt`).
3. **lazy.nvim (inside Neovim):** Installs Neovim plugins pinned in `nvim/lazy-lock.json`.

- **Required:** `nvim >= 0.11.2`, `git`, C compiler (`gcc`/`clang`/`cc` for Treesitter), and a Nerd Font for icons.
- **Recommended:** `ripgrep` (`rg`), `fd`, `curl`, `unzip`, and a clipboard utility (`wl-clipboard` / `xclip`).

Full breakdown and per-distribution package tables: [docs/DEPENDENCIES.md](docs/DEPENDENCIES.md).

---

## Keybindings Overview

| Key | Mode | Action |
|---|---|---|
| `<F5>` / `<leader>rr` | `n`, `i`, `t` / `n` | Run current file or project |
| `<leader>rR` | `n` | Run current file standalone (bypass project build) |
| `<leader>rx` / `<leader>rc` | `n` | Stop running process / close runner split |
| `<leader>k` / `<A-t>` | `n` / `n`, `t` | Focus runner terminal / toggle code-runner focus |
| `<leader>db` / `<leader>dc` | `n` | Toggle Breakpoint / Debug Run & Continue (`dap.core`) |
| `<leader>di` / `<leader>dO` / `<leader>do` | `n` | Step Into / Step Over / Step Out (`dap.core`) |
| `<leader>dt` / `<leader>du` / `<leader>de` | `n` / `n` / `n`, `x` | Terminate / Toggle DAP UI / Eval (`dap.core`) |
| `<A-h>` / `<A-l>` / `<leader>1`–`9` | `n` | Cycle buffers visually / jump to buffer 1–9 |
| `<leader>tc` / `<leader>tt` / `<leader>to` | `n` | Smart close buffer / new tab / only tab |
| `jk` / `<C-l>` / `<C-BS>` | `i` | Exit insert / jump past closing pair / delete word |
| `<leader>mh` / `<leader>mr` / `<leader>mc` | `n` | `vim-highlighter` highlight / remove / clear |

Complete reference: [docs/KEYBINDINGS.md](docs/KEYBINDINGS.md).

---

## Documentation

- [Installation, Update & Rollback](docs/INSTALLATION.md)
- [End4Dots Material You Integration](docs/MATERIAL_YOU.md)
- [Customization Guide](docs/CUSTOMIZATION.md)
- [Keybindings Reference](docs/KEYBINDINGS.md)
- [Language Support Matrix](docs/LANGUAGE_SUPPORT.md)
- [Dependencies](docs/DEPENDENCIES.md)
- [Shell Compatibility (Fish, Bash, Zsh)](docs/SHELL_COMPATIBILITY.md)
- [LazyVim Upgrade Guide](docs/UPGRADE_GUIDE.md)
- [Troubleshooting](docs/TROUBLESHOOTING.md)
- [Frequently Asked Questions](docs/FAQ.md)
- [Architecture Overview](docs/ARCHITECTURE.md)
- [Testing & Verification Results](docs/TESTING.md)
- [Contributing Guidelines](CONTRIBUTING.md)

---

## Known Limitations

- **Zsh live testing:** Static POSIX & shell-independence audits passed, but Zsh was not installed on the test machine (marked `NOT TESTED` live; Fish and Bash were fully verified).
- **Uninstalled language runtimes:** Live execution was tested for C, C++, Python, Rust, Go, Bash, Fish, and Lua; Java, JavaScript, TypeScript, C#, Kotlin, PHP, and Ruby had strategy/project/missing-runtime checks verified, with live execution marked `NOT TESTED` until their runtimes are installed.
- **Python LSP/DAP on fresh systems:** `basedpyright`, `ruff`, and `debugpy` install automatically on first online launch via Mason (or via your system package manager).
- **Bash/Fish/Zsh debugging:** Execution-only (no mainstream DAP adapter configured).

---

## Contributing

Contributions, bug reports, and new language strategies in `nvim/lua/config/languages.lua` are welcome. See [CONTRIBUTING.md](CONTRIBUTING.md).

---

## License

This project is licensed under the **MIT License** — see [LICENSE](LICENSE) for the full text.
