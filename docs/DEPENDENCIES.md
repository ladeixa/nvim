# External Dependencies & Tooling

`install.sh` validates dependencies read-only via `./install.sh --check-deps`, lists exact per-distro mappings via `./install.sh --list-deps`, and offers an **opt-in** native package installer via `./install.sh --install-deps`. System packages are **never** installed automatically during a default `./install.sh` run without your explicit selection and confirmation.

---

## 1. Three-Layer Responsibility Split (System vs. Mason vs. lazy.nvim)

To avoid duplicating tool installations or version conflicts, tooling is split cleanly across three layers:

| Layer | Managed By | What It Installs |
|---|---|---|
| **1. System Packages** | OS package manager (`pacman`, `apt-get`, `dnf`) via opt-in `./install.sh --install-deps` or manually | Compilers (`gcc`, `clang`, `rustc`, `go`), runtimes (`python3`, `node`, `java`, `dotnet`, `php`, `ruby`), build tools (`make`, `cmake`, `cargo`, `maven`, `gradle`), and CLI utilities (`git`, `rg`, `fd`, `curl`, `unzip`, clipboard) |
| **2. Neovim Tooling (LSP / Format / Lint / DAP)** | **Mason** (`:Mason` inside Neovim, automatic on first online launch) | `clangd`, `codelldb`, `basedpyright`, `ruff`, `debugpy`, `rust-analyzer`, `lua-language-server`, `stylua`, `shfmt` |
| **3. Neovim Plugins** | **lazy.nvim** (automatic on first online launch, pinned in `nvim/lazy-lock.json`) | LazyVim, official extras (`dap.core`, `lang.clangd`, `lang.python`, `lang.rust`), `snacks.nvim`, `nvim-dap`, `conform.nvim`, `catppuccin`, `vim-highlighter`, etc. |

Tools managed by **Mason** are intentionally **not** installed by `install.sh` (for example, `shfmt`, `clangd`, `codelldb`, `basedpyright`, `ruff`, `debugpy`, `rust-analyzer`, `lua-language-server`, and `stylua`).

---

## 2. Required vs. Recommended Core Dependencies

| Tool | Tier | Purpose |
|---|---|---|
| `nvim >= 0.11.2` | **Required** | Neovim editor runtime (LazyVim requirement; tested on `v0.13.0`) |
| `git` | **Required** | `lazy.nvim` plugin installation and `lazy-lock.json` management |
| C compiler (`gcc`, `clang`, or `cc`) | **Required (Treesitter)** | Compiles `nvim-treesitter` parsers |
| Nerd Font v3 | **Required (UI)** | Icons in statusline, bufferline, dashboard, and explorer |
| `ripgrep` (`rg`) | **Recommended** | Fast grep backend for `snacks.picker` |
| `fd` (`fdfind` on Debian/Ubuntu) | **Recommended** | Fast file finder backend for `snacks.picker` |
| `curl`, `unzip` | **Recommended** | Used by Mason to fetch and extract LSP/DAP binaries |
| `wl-clipboard` / `xclip` | **Recommended** | System clipboard integration (`unnamedplus`) on Wayland / X11 |

> **Why is `fzf` not included in the `core` profile?** LazyVim uses `snacks.picker` by default (not `fzf-lua`), so this configuration does not require `fzf`.

---

## 3. Exact Package Mappings per Distribution (`--install-deps`)

Supported Linux distributions and native package managers:
- **Arch Linux** (and Arch derivatives such as CachyOS, EndeavourOS, Manjaro, Garuda): `pacman -S --needed`
- **Debian / Ubuntu** (and derivatives such as Pop!_OS, Linux Mint, elementary OS): `apt-get update && apt-get install`
- **Fedora** (and derivatives such as Nobara, Ultramarine): `dnf install`

`install.sh` **never** passes `--noconfirm` / `-y` to the package manager, **never** installs AUR packages automatically, and **never** runs `curl | sh` scripts. During interactive selection (`--install-deps`) and `--list-deps`, it queries the native package DB read-only (`pacman -Qq`, `dpkg-query` filtered to `install ok installed`, or `rpm -qa`) to distinguish fully installed, partially installed, and missing profiles accurately.

### Optional Recommendation Tags
- **`[recommended]` (`core`):** CLI utilities used by LazyVim (`git`), Snacks picker (`ripgrep`, `fd`), Mason (`curl`, `unzip`), and system clipboard (`wl-clipboard`, `xclip`).
- **`[day-1]` (`cpp`, `python`, `rust`):** Languages with official LazyVim extras already enabled in `nvim/lazyvim.json` (`lang.clangd`, `lang.python`, `lang.rust`) with full LSP, formatting, and DAP support out of the box.
- **`[optional]` (`lua`):** Not required because `<F5>` runs Lua via built-in `nvim -l`, and Mason manages `lua-language-server` and `stylua`.
- Recommendations are strictly optional (shortcut `r` in the menu) and are never pre-selected or installed automatically.

| Profile (`--language`) | Arch Linux (`pacman`) | Debian / Ubuntu (`apt-get`) | Fedora (`dnf`) | Notes / Manual Hints |
|---|---|---|---|---|
| `core` | `git ripgrep fd curl unzip wl-clipboard xclip` | `git ripgrep fd-find curl unzip wl-clipboard xclip` | `git ripgrep fd-find curl unzip wl-clipboard xclip` | On Debian/Ubuntu, `fd-find` installs the binary as `fdfind`. `fzf` is not needed by Snacks picker. |
| `cpp` | `gcc clang make cmake ninja` | `gcc g++ clang make cmake ninja-build` | `gcc gcc-c++ clang make cmake ninja-build` | `clangd` and `codelldb` are managed by Mason. `gdb` is not required because `debugging.lua` uses `codelldb`. |
| `python` | `python python-pip` | `python3 python3-pip python3-venv` | `python3 python3-pip` | `venv` is bundled on Arch & Fedora; `python3-venv` is required on Debian/Ubuntu for venvs & Mason's `debugpy`. `basedpyright`, `ruff`, `debugpy` are Mason-managed. |
| `rust` | `rust rust-src` | `rustc cargo rustfmt rust-clippy rust-src` | `rust cargo rustfmt clippy rust-src` | Arch's `rust` package bundles `rustc`, `cargo`, `rustfmt`, and `clippy`. `rust-analyzer` & `codelldb` are Mason-managed. Alternative: `rustup`. |
| `go` | `go` | `golang-go` | `golang` | Enables `<F5>` (`go run`) and `go.mod`/`go.work`. Enable `:LazyExtras` -> `lang.go` for `gopls`/`delve`. |
| `javascript` | `nodejs npm` | `nodejs npm` | `nodejs npm` | Runner also supports `bun`, `deno`, `pnpm`, and `yarn` if installed manually. |
| `typescript` | `nodejs npm` *(see note)* | `nodejs npm` *(see note)* | `nodejs npm` *(see note)* | **`tsx` is not in official distro repos.** Install Node.js 22.6+ (native TS), run `npm install -g tsx`, or install `bun`/`deno`. |
| `java` | `jdk-openjdk maven gradle` | `default-jdk maven gradle` | `java-latest-openjdk-devel maven` *(see note)* | **`gradle` was retired from official Fedora repos.** Use your project's `./gradlew` wrapper, https://gradle.org/install/, or SDKMAN!. |
| `csharp` | `dotnet-sdk` | *(manual install required)* | `dotnet-sdk-8.0` | **Debian/Ubuntu:** `.NET SDK` requires Microsoft's apt feed (see https://learn.microsoft.com/dotnet/core/install/linux). |
| `kotlin` | `kotlin jdk-openjdk gradle` | `kotlin default-jdk gradle` | `java-latest-openjdk-devel` *(see note)* | **Fedora:** `kotlin` and `gradle` are not in official DNF repos. Install via https://kotlinlang.org/docs/command-line.html & https://gradle.org/install/ (or SDKMAN!). |
| `php` | `php composer` | `php-cli composer` | `php-cli composer` | `<F5>` runs `php <file>`; `composer` is included as standard PHP project tooling. |
| `ruby` | `ruby ruby-bundler` | `ruby bundler` | `ruby rubygem-bundler` | `<F5>` runs `bundle exec ruby <file>` when a `Gemfile` exists, or `ruby <file>` otherwise. |
| `lua` | `lua` | `lua5.4` | `lua` | **Optional:** `<F5>` runs Lua via `nvim -l` with zero external Lua dependency; `lua-language-server` & `stylua` are Mason-managed. |
| `shell` | `bash fish shellcheck` | `bash fish shellcheck` | `bash fish ShellCheck` | `shfmt` is already installed automatically by Mason via LazyVim. |

---

## 4. Mason-Managed Tools (Primary Languages — Day 1)

These install automatically inside Neovim on first online launch (inspect or update with `:Mason`):

| Language | Tool | Managed By | Purpose |
|---|---|---|---|
| **C / C++** | `clangd` | Mason (`lang.clangd`) | LSP + `--clang-tidy` diagnostics |
| **C / C++ / Rust** | `codelldb` | Mason (`dap.core` / `debugging.lua`) | DAP debug adapter |
| **Python** | `basedpyright` | Mason (`lang.python`) | Python LSP (no Node.js required) |
| **Python** | `ruff` | Mason (`lua/plugins/lsp.lua`) | Python linting + `ruff_format` |
| **Python** | `debugpy` | Mason (`mason-nvim-dap`) | Python DAP debugger |
| **Rust** | `rust-analyzer` | Mason (`lang.rust` / `rustaceanvim`) | Rust LSP |
| **Lua / Shell** | `lua-language-server`, `stylua`, `shfmt` | Mason (LazyVim defaults) | Neovim Lua LSP/formatting & shell formatting |

---

## 5. Manual Installation Alternatives (Unsupported Distros or Custom Toolchains)

If you use another distribution (NixOS, Alpine, Void, openSUSE, Gentoo, macOS) or prefer version managers instead of distro packages:

- **Rust:** Install via `rustup` (`rustup component add rustfmt clippy rust-src`) instead of distro `rust` packages.
- **Python:** Use `uv`, `pyenv`, or system `python3` + `.venv`.
- **Node / TypeScript:** Use `fnm`, `nvm`, `volta`, `bun`, or `deno`, or install `tsx` globally (`npm install -g tsx`).
- **Java / Kotlin / Gradle:** Use **SDKMAN!** or official upstream binaries (especially on Fedora, where `gradle` and `kotlin` are not in official DNF repos).
- **C# (.NET):** Follow Microsoft's Linux documentation at https://learn.microsoft.com/dotnet/core/install/linux.
- **Additional LazyVim Language Extras:** Run `:LazyExtras` inside Neovim to enable `lang.go`, `lang.java`, `lang.typescript`, `lang.dotnet`, `lang.kotlin`, `lang.php`, or `lang.ruby`.
