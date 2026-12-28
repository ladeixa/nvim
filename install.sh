#!/bin/sh
# install.sh — POSIX-compatible installer, updater, uninstaller, and rollback utility
# Compatible when invoked from Fish, Bash, Zsh, or any POSIX /bin/sh.
# Does not automatically install system packages or language runtimes.

set -eu

# ─── Resolve source paths (handles spaces safely) ─────────────────────────
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR="$SCRIPT_DIR/nvim"
CONFIG_PARENT="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_DIR="$CONFIG_PARENT/nvim"

MODE="install"
DRY_RUN=0
AUTO_YES=0
ROLLBACK_SRC=""

# ─── Helpers ──────────────────────────────────────────────────────────────
info()  { printf '[info] %s\n' "$1"; }
ok()    { printf '[ ok ] %s\n' "$1"; }
warn()  { printf '[warn] %s\n' "$1" >&2; }
err()   { printf '[err ] %s\n' "$1" >&2; }

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Install, update, uninstall, or roll back this LazyVim + End4Dots Material You
Neovim configuration without silently overwriting existing files.

Options:
  (default)             Install (or update) configuration into ~/.config/nvim
  --update              Update an existing installation (creates backup first)
  --uninstall           Safely remove installed configuration (keeps backups & user data)
  --rollback [PATH]     Restore the latest (or specified) timestamped backup
  --check-deps          Validate required and optional dependencies only
  --target DIR          Override target config directory (default: $XDG_CONFIG_HOME/nvim)
  -n, --dry-run         Show planned actions without modifying the filesystem
  -y, --yes             Skip interactive confirmation prompts
  -h, --help            Show this help message

Examples:
  ./install.sh                     # Interactive install / update
  ./install.sh --dry-run           # Preview actions safely
  ./install.sh --uninstall         # Remove config (preserves backups & plugins)
  ./install.sh --rollback          # Restore most recent backup
EOF
}

confirm() {
    prompt="$1"
    if [ "$AUTO_YES" -eq 1 ]; then
        info "$prompt -> auto-confirmed (--yes)"
        return 0
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would prompt: $prompt"
        return 0
    fi
    printf '%s [y/N]: ' "$prompt"
    if ! IFS= read -r answer; then
        return 1
    fi
    case "$answer" in
        y|Y|yes|YES|Yes) return 0 ;;
        *) return 1 ;;
    esac
}

has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

# Check Neovim >= 0.11.2 (LazyVim requirement)
check_nvim_version() {
    if ! has_cmd nvim; then
        return 1
    fi
    ver=$(nvim --version 2>/dev/null | head -n 1 | sed -n 's/^NVIM v\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
    if [ -z "$ver" ]; then
        return 0
    fi
    major=$(printf '%s' "$ver" | cut -d. -f1)
    minor=$(printf '%s' "$ver" | cut -d. -f2)
    patch=$(printf '%s' "$ver" | cut -d. -f3)
    if [ "$major" -gt 0 ]; then
        return 0
    fi
    if [ "$minor" -gt 11 ]; then
        return 0
    fi
    if [ "$minor" -eq 11 ] && [ "$patch" -ge 2 ]; then
        return 0
    fi
    return 2
}

check_dependencies() {
    missing_req=0
    printf '\n=== Required Dependencies ===\n'

    if has_cmd nvim; then
        nvim_ver=$(nvim --version 2>/dev/null | head -n 1)
        if check_nvim_version; then
            ok "neovim ($nvim_ver)"
        else
            err "neovim >= 0.11.2 required by LazyVim (found: $nvim_ver)"
            missing_req=1
        fi
    else
        err "neovim (nvim >= 0.11.2) — NOT FOUND"
        missing_req=1
    fi

    if has_cmd git; then
        ok "git ($(git --version 2>/dev/null | head -n 1))"
    else
        err "git — NOT FOUND (required by lazy.nvim)"
        missing_req=1
    fi

    if has_cmd cc || has_cmd gcc || has_cmd clang; then
        ok "C compiler (available for Treesitter parser builds)"
    else
        warn "C compiler (gcc/clang/cc) — NOT FOUND (recommended for nvim-treesitter)"
    fi

    printf '\n=== Optional Dependencies (Not Auto-Installed) ===\n'
    for pair in \
        "rg:ripgrep (fast grep/picker)" \
        "fd:fd (fast file finder)" \
        "make:Make (C/C++ Make projects)" \
        "cmake:CMake (C/C++ CMake projects)" \
        "clangd:clangd (C/C++ LSP + clang-tidy)" \
        "python3:Python 3 (runner + venvs)" \
        "ruff:Ruff (Python formatting/linting; also via :Mason)" \
        "basedpyright-langserver:BasedPyright (Python LSP; also via :Mason)" \
        "rustc:Rust compiler (rustc)" \
        "cargo:Cargo (Rust projects & workspaces)" \
        "go:Go toolchain" \
        "node:Node.js (JS/TS runner)" \
        "java:Java JDK (Java runner)" \
        "dotnet:.NET SDK (C# runner)" \
        "kotlinc:Kotlin compiler" \
        "php:PHP runtime" \
        "ruby:Ruby runtime"
    do
        cmd_name=${pair%%:*}
        desc=${pair#*:}
        if has_cmd "$cmd_name"; then
            ok "$desc"
        else
            info "optional missing: $desc"
        fi
    done

    m3_file="$HOME/.local/state/quickshell/user/generated/material_colors.scss"
    if [ -f "$m3_file" ]; then
        ok "End4Dots Material You palette detected ($m3_file)"
    else
        info "End4Dots palette not found ($m3_file) — Neovim will fall back cleanly to Catppuccin Mocha"
    fi
    printf '\n'

    return "$missing_req"
}

make_backup_path() {
    ts=$(date +%Y%m%d-%H%M%S)
    base="${TARGET_DIR}.backup-${ts}"
    candidate="$base"
    n=1
    while [ -e "$candidate" ] || [ -L "$candidate" ]; do
        candidate="${base}-${n}"
        n=$((n + 1))
    done
    printf '%s' "$candidate"
}

find_latest_backup() {
    parent=$(dirname -- "$TARGET_DIR")
    base=$(basename -- "$TARGET_DIR")
    latest=""
    for entry in "$parent/${base}.backup-"*; do
        if [ -d "$entry" ]; then
            latest="$entry"
        fi
    done
    printf '%s' "$latest"
}

is_same_dir() {
    if [ ! -d "$1" ] || [ ! -d "$2" ]; then
        return 1
    fi
    p1=$(CDPATH= cd -- "$1" && pwd -P)
    p2=$(CDPATH= cd -- "$2" && pwd -P)
    [ "$p1" = "$p2" ]
}

# ─── Operations ───────────────────────────────────────────────────────────

do_install() {
    if [ ! -d "$SOURCE_DIR" ] || [ ! -f "$SOURCE_DIR/init.lua" ]; then
        err "Source configuration not found at: $SOURCE_DIR"
        exit 1
    fi

    if is_same_dir "$SOURCE_DIR" "$TARGET_DIR"; then
        err "Source and target directories are the same ($TARGET_DIR). Aborting."
        exit 1
    fi

    if ! check_dependencies; then
        err "Required dependencies are missing. Install them first and re-run ./install.sh."
        exit 1
    fi

    target_parent=$(dirname -- "$TARGET_DIR")

    if [ -e "$TARGET_DIR" ] || [ -L "$TARGET_DIR" ]; then
        if [ -f "$TARGET_DIR/colors/end4-material.lua" ]; then
            info "Existing installation of this configuration detected at: $TARGET_DIR"
            action_label="Update existing configuration at $TARGET_DIR (a timestamped backup will be created first)?"
        else
            warn "Existing Neovim configuration detected at: $TARGET_DIR"
            action_label="Back up and replace existing configuration at $TARGET_DIR?"
        fi

        if ! confirm "$action_label"; then
            info "Installation cancelled. Existing configuration was not modified."
            exit 0
        fi

        backup_path=$(make_backup_path)
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] Would back up: $TARGET_DIR -> $backup_path"
            info "[dry-run] Would remove old target and copy: $SOURCE_DIR -> $TARGET_DIR"
            ok "[dry-run] No changes were made."
            return 0
        fi

        info "Creating backup at: $backup_path"
        cp -a "$TARGET_DIR" "$backup_path"
        ok "Backup created: $backup_path"

        rm -rf "$TARGET_DIR"
    else
        if [ "$MODE" = "update" ]; then
            info "No existing configuration at $TARGET_DIR; performing fresh installation."
        fi
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] Would create directory: $target_parent"
            info "[dry-run] Would copy: $SOURCE_DIR -> $TARGET_DIR"
            ok "[dry-run] No changes were made."
            return 0
        fi
    fi

    mkdir -p "$target_parent"
    cp -a "$SOURCE_DIR" "$TARGET_DIR"
    ok "Configuration installed to: $TARGET_DIR"

    printf '\n=== Next Steps ===\n'
    info "Launch Neovim normally with: nvim"
    info "Neovim will use standard XDG directories:"
    info "  Config : $TARGET_DIR"
    info "  Data   : ${XDG_DATA_HOME:-$HOME/.local/share}/nvim"
    info "  State  : ${XDG_STATE_HOME:-$HOME/.local/state}/nvim"
    info "  Cache  : ${XDG_CACHE_HOME:-$HOME/.cache}/nvim"
    info "On first launch, lazy.nvim installs plugins from lazy-lock.json and Mason installs configured tools."
}

do_uninstall() {
    if [ ! -e "$TARGET_DIR" ] && [ ! -L "$TARGET_DIR" ]; then
        info "Nothing to uninstall: $TARGET_DIR does not exist."
        return 0
    fi

    if [ ! -f "$TARGET_DIR/colors/end4-material.lua" ]; then
        warn "$TARGET_DIR does not appear to be managed by this repository."
    fi

    if ! confirm "Remove configuration at $TARGET_DIR? (Backups and ~/.local/share/nvim data will NOT be deleted)"; then
        info "Uninstall cancelled."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would remove: $TARGET_DIR"
        info "[dry-run] Would preserve backups and Neovim data/state/cache directories."
        ok "[dry-run] No changes were made."
        return 0
    fi

    rm -rf "$TARGET_DIR"
    ok "Removed: $TARGET_DIR"
    info "Preserved user data (${XDG_DATA_HOME:-$HOME/.local/share}/nvim), state, cache, and any backups."
    latest=$(find_latest_backup)
    if [ -n "$latest" ]; then
        info "To restore your previous configuration, run: ./install.sh --rollback"
    fi
}

do_rollback() {
    src="$ROLLBACK_SRC"
    if [ -z "$src" ]; then
        src=$(find_latest_backup)
    fi

    if [ -z "$src" ] || [ ! -d "$src" ]; then
        err "No backup directory found to restore (looked for ${TARGET_DIR}.backup-*)."
        exit 1
    fi

    if is_same_dir "$src" "$TARGET_DIR"; then
        err "Rollback source and target are the same directory ($TARGET_DIR). Aborting."
        exit 1
    fi

    info "Selected backup: $src"
    if ! confirm "Restore $src -> $TARGET_DIR?"; then
        info "Rollback cancelled."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would replace $TARGET_DIR with copy of $src (backup directory preserved)."
        ok "[dry-run] No changes were made."
        return 0
    fi

    mkdir -p "$(dirname -- "$TARGET_DIR")"
    rm -rf "$TARGET_DIR"
    cp -a "$src" "$TARGET_DIR"
    ok "Restored $TARGET_DIR from $src"
    info "Backup preserved at: $src"
}

# ─── Argument Parsing ─────────────────────────────────────────────────────
while [ "$#" -gt 0 ]; do
    case "$1" in
        --update)
            MODE="update"
            shift
            ;;
        --uninstall)
            MODE="uninstall"
            shift
            ;;
        --rollback)
            MODE="rollback"
            if [ "$#" -ge 2 ]; then
                case "$2" in
                    -*) ;;
                    *)
                        ROLLBACK_SRC="$2"
                        shift
                        ;;
                esac
            fi
            shift
            ;;
        --check-deps)
            MODE="check-deps"
            shift
            ;;
        --target)
            if [ "$#" -lt 2 ]; then
                err "--target requires a directory argument"
                exit 1
            fi
            TARGET_DIR="$2"
            shift 2
            ;;
        -n|--dry-run)
            DRY_RUN=1
            shift
            ;;
        -y|--yes)
            AUTO_YES=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            err "Unknown option: $1"
            usage >&2
            exit 1
            ;;
    esac
done

case "$MODE" in
    install|update) do_install ;;
    uninstall)      do_uninstall ;;
    rollback)       do_rollback ;;
    check-deps)
        if check_dependencies; then
            ok "All required dependencies satisfied."
        else
            exit 1
        fi
        ;;
esac
