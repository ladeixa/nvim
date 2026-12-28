# Installation, Dependency Setup, Updating & Rollback Guide

## Prerequisites

- **Neovim >= 0.11.2** (tested on `v0.13.0`)
- **Git** (used by `lazy.nvim` to clone and lock plugins)
- **C compiler** (`gcc`, `clang`, or `cc`) for `nvim-treesitter` parser compilation
- **Nerd Font** configured in your terminal emulator for UI icons
- Optional: `ripgrep` (`rg`), `fd`, `curl`, `unzip`, clipboard utilities, and language toolchains (see [DEPENDENCIES.md](DEPENDENCIES.md))

Verify your environment read-only before installing:

```sh
./install.sh --check-deps
```

---

## Fresh Installation

Works from **Fish**, **Bash**, or **Zsh**:

```sh
git clone https://github.com/ladeixa/nvim.git
cd nvim
./install.sh
```

Preview every action without touching your filesystem first:

```sh
./install.sh --dry-run
```

### What `install.sh` Does

1. Checks required dependencies (`nvim >= 0.11.2`, `git`) and reports optional tools read-only without installing anything automatically.
2. Checks `${XDG_CONFIG_HOME:-$HOME/.config}/nvim`:
   - If an existing configuration is found, asks for explicit confirmation (`y/N`) and creates a timestamped backup (`~/.config/nvim.backup-YYYYMMDD-HHMMSS`) via `cp -a` before replacing anything.
   - If no existing configuration is found, copies `nvim/` cleanly into `~/.config/nvim`.
3. Leaves `~/.local/share/nvim`, `~/.local/state/nvim`, `~/.cache/nvim`, and all End4Dots/Kitty configs untouched.
4. When run in an interactive terminal (without `--yes` or `--dry-run`), asks whether you want to open the **optional dependency setup menu** (`[y/N]`, default **No**). Non-interactive invocations skip the menu safely and print explicit CLI instructions.

---

## Optional System Dependency Installation

System package installation is **strictly opt-in**. `install.sh` supports **Arch Linux (`pacman`)**, **Debian / Ubuntu (`apt-get`)**, and **Fedora (`dnf`)**.

### 1. Inspect Available Profiles & Package Mappings (Read-Only)

```sh
./install.sh --list-deps
```

### 2. Interactive Selection Menu

```sh
./install.sh --install-deps
```

The portable POSIX terminal menu lets you:
- Enter numbers `1`–`14` (individually or space/comma-separated, e.g. `1 2 3` or `2,3,4`) to toggle categories.
- Enter `a` to select all categories, or `n` to clear selections.
- Enter `i` to review the exact package list and proceed.
- Enter `s` or `q` to skip without installing anything.

### 3. Direct CLI / Non-Interactive Modes

```sh
# Install all supported categories
./install.sh --install-deps --all

# Install a single language toolchain
./install.sh --install-deps --language cpp
./install.sh --install-deps --language python
./install.sh --install-deps --language rust

# Install multiple categories (repeatable flag or comma-separated)
./install.sh --install-deps --language core --language cpp --language python
./install.sh --install-deps --language core,cpp,python,rust

# Preview exact package manager command without executing anything
./install.sh --install-deps --language cpp,python --dry-run
```

### Safety Guarantees

- **No silent `sudo`:** Before running any privileged command, `install.sh` prints the exact package list and full command (`sudo pacman -S --needed ...`, `sudo apt-get update && sudo apt-get install ...`, or `sudo dnf install ...`) and requests explicit confirmation.
- **Native package manager prompts preserved:** `install.sh` never passes `--noconfirm` or `-y` to `pacman`, `apt-get`, or `dnf`.
- **No AUR helpers or remote scripts:** Never executes `curl | sh` or installs AUR packages automatically.
- **Unavailable packages handled honestly:** Tools not packaged in your distribution's official repositories (e.g., `tsx` on all distros, `gradle`/`kotlin` on Fedora, `dotnet-sdk` on Debian/Ubuntu) are reported clearly with manual installation hints rather than guessed or silently substituted.
- **Post-install verification:** After the package manager finishes, `install.sh` re-checks expected commands in `PATH` and never claims success if installation failed or was interrupted.
- **No Mason duplication:** LSP servers, formatters, linters, and DAP debuggers (`clangd`, `codelldb`, `basedpyright`, `ruff`, `debugpy`, `rust-analyzer`, `lua-language-server`, `stylua`, `shfmt`) remain managed by Mason inside Neovim.

For manual installation alternatives and unsupported distributions, see [DEPENDENCIES.md](DEPENDENCIES.md).

---

## Standard XDG Paths After Installation

Once installed into `~/.config/nvim`, launch Neovim normally with:

```sh
nvim
```

The installed configuration contains **zero references** to the cloned repository or review directories. Neovim automatically uses standard XDG paths:

| Purpose | Path |
|---|---|
| Configuration | `~/.config/nvim` (`$XDG_CONFIG_HOME/nvim`) |
| Plugins & Mason tools | `~/.local/share/nvim` (`$XDG_DATA_HOME/nvim`) |
| Logs, undo & sessions | `~/.local/state/nvim` (`$XDG_STATE_HOME/nvim`) |
| Runner scratch binaries | `~/.cache/nvim/nvim-runner/` (`$XDG_CACHE_HOME/nvim`) |
| End4Dots palette (read-only) | `~/.local/state/quickshell/user/generated/material_colors.scss` |

On first launch (with internet access), `lazy.nvim` installs plugins pinned in `lazy-lock.json`, and `mason.nvim` installs configured tools.

---

## Try Without Replacing `~/.config/nvim`

Works verbatim in **Fish**, **Bash**, and **Zsh**:

```sh
env \
  XDG_CONFIG_HOME="$PWD" \
  XDG_DATA_HOME="$HOME/.local/share/nvim-preview" \
  XDG_STATE_HOME="$HOME/.local/state/nvim-preview" \
  XDG_CACHE_HOME="$HOME/.cache/nvim-preview" \
  NVIM_APPNAME="nvim" \
  nvim
```

*(Because `lua/config/material_you.lua` resolves `~/.local/state/quickshell/...` via `$HOME`, live End4Dots Material You sync still works even under an isolated `XDG_STATE_HOME`.)*

---

## Updating an Existing Installation

Pull the latest repository changes and run:

```sh
git pull
./install.sh --update
```

This creates a fresh timestamped backup before updating `~/.config/nvim`. Then launch `nvim` and run `:Lazy sync` if `lazy-lock.json` changed. For upgrading LazyVim and plugins safely, see [UPGRADE_GUIDE.md](UPGRADE_GUIDE.md).

---

## Uninstalling Safely

```sh
./install.sh --uninstall
```

- Prompts for explicit confirmation before removing `~/.config/nvim`.
- **Never** deletes backups (`~/.config/nvim.backup-*`), user data (`~/.local/share/nvim`), state (`~/.local/state/nvim`), or cache (`~/.cache/nvim`), and never uninstalls system packages.

---

## Rolling Back to a Previous Configuration

Restore the most recent timestamped backup automatically:

```sh
./install.sh --rollback
```

Or restore a specific backup directory:

```sh
./install.sh --rollback "$HOME/.config/nvim.backup-YYYYMMDD-HHMMSS"
```

The backup directory itself is preserved after restoring.
