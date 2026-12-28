# External Dependencies & Tooling

`install.sh` validates these dependencies via `./install.sh --check-deps` and **never** installs system packages or language runtimes automatically.

## 1. Required Dependencies

| Tool | Purpose | Minimum Version |
|---|---|---|
| `nvim` | Neovim editor runtime (LazyVim requirement) | `>= 0.11.2` |
| `git` | `lazy.nvim` plugin installation and lockfile management | Any modern Git |
| C compiler (`gcc`, `clang`, or `cc`) | `nvim-treesitter` parser compilation | Any C99+ compiler |
| Nerd Font | Icons in statusline, bufferline, dashboard, and explorer | Any Nerd Font v3 |

### Strongly Recommended
- `ripgrep` (`rg`) — fast grep backend for Snacks picker
- `fd` — fast file finder backend for Snacks picker

---

## 2. Primary Language Toolchains (C, C++, Python, Rust)

LSP servers, formatters, and DAP adapters marked **Mason** install automatically inside Neovim (`:Mason`) on first online launch; compilers and runtimes are installed via your OS package manager or toolchain manager.

| Language | Tool | Managed By | Purpose |
|---|---|---|---|
| **C / C++** | `gcc` / `g++` or `clang` / `clang++` | System package | Compilation (runner & DAP) |
| **C / C++** | `make`, `cmake` | System package | Project-based builds |
| **C / C++** | `clangd` | Mason or System | LSP + `--clang-tidy` diagnostics |
| **C / C++ / Rust** | `codelldb` | Mason (`:MasonInstall codelldb`) | DAP debug adapter |
| **Python** | `python3` | System package / `uv` / `pyenv` | Script execution & virtual environments |
| **Python** | `basedpyright` | Mason or System (`pip`/`uv`/`pacman`) | Python LSP (no Node.js required) |
| **Python** | `ruff` | Mason or System | Python linting + `ruff_format` |
| **Python** | `debugpy` (`debugpy-adapter`) | Mason (`mason-nvim-dap`) | Python DAP debugger |
| **Rust** | `rustc`, `cargo` | `rustup` or System package | Compilation & Cargo workspaces |
| **Rust** | `rust-analyzer` | Mason or `rustup` / System | Rust LSP (used by `rustaceanvim`) |
| **Rust** | `rust-src` | `rustup component add rust-src` or System | Standard library completion & hover |
| **Lua / Shell** | `lua-language-server`, `stylua`, `shfmt` | Mason | Neovim Lua & shell tooling |

---

## 3. Optional Runtimes (Additional Runner Languages)

Install only the runtimes for languages you use. Missing tools are reported cleanly by the `<F5>` runner without crashing.

| Language | Runtime / Build Tool | Optional LazyVim Extra (`:LazyExtras`) |
|---|---|---|
| **Go** | `go` | `lang.go` (`gopls`, `delve`, `gofumpt`, `goimports`) |
| **Java** | JDK 11+ (`java`), `mvn`, `gradle` | `lang.java` (`jdtls`, `java-debug-adapter`) |
| **JavaScript** | `node` (or `bun` / `deno`), `npm`/`pnpm`/`yarn` | `lang.typescript` |
| **TypeScript** | `tsx` / `bun` / `deno` / `node` (22.6+) | `lang.typescript` |
| **C#** | `dotnet` SDK | `lang.dotnet` (`omnisharp`, `netcoredbg`) |
| **Kotlin** | `kotlinc`, `java`, `gradle` | `lang.kotlin` |
| **PHP** | `php` | `lang.php` |
| **Ruby** | `ruby`, `bundler` | `lang.ruby` |
| **Bash / Fish / Zsh** | `bash`, `fish`, `zsh` | Included (`shfmt`, `fish_indent`) |
