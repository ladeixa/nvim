#!/bin/sh
# install.sh — POSIX-compatible installer, updater, uninstaller, rollback utility,
# and opt-in system dependency installer for ladeixa/nvim.
#
# Compatible when invoked from Fish, Bash, Zsh, or any POSIX /bin/sh.
# Never installs system packages automatically unless explicitly requested.

set -eu

# ─── Resolve source paths (handles spaces safely) ─────────────────────────
SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
SOURCE_DIR="$SCRIPT_DIR/nvim"
CONFIG_PARENT="${XDG_CONFIG_HOME:-$HOME/.config}"
TARGET_DIR="$CONFIG_PARENT/nvim"

MODE="install"
DRY_RUN=0
AUTO_YES=0
NO_COLOR_FLAG=0
ROLLBACK_SRC=""

# Dependency-installer CLI state
DEP_SELECT_ALL=0
DEP_SELECTED_GROUPS=""

# Ordered canonical dependency group IDs
ALL_DEP_GROUPS="core cpp python rust go javascript typescript java csharp kotlin php ruby lua shell"
RECOMMENDED_DEP_GROUPS="core cpp python rust"

# Detected distribution / package manager state (populated by detect_distro)
DISTRO_ID=""
DISTRO_LIKE=""
DISTRO_NAME="Unknown"
DISTRO_FAMILY="unsupported"
PKG_MANAGER=""

# Native package database snapshot (populated once by load_installed_pkg_db)
PKG_DB_AVAILABLE=0
INSTALLED_PKGS_NL=""

# Terminal styling (initialized via init_colors after CLI parsing)
C_RESET=""
C_BOLD=""
C_DIM=""
C_CYAN=""
C_GREEN=""
C_YELLOW=""
C_RED=""

# Terminal width cache (updated on each render via detect_term_width)
TERM_WIDTH=80

# ─── Helpers ──────────────────────────────────────────────────────────────
has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

is_interactive() {
    [ -t 0 ] && [ -t 1 ]
}

init_colors() {
    C_RESET=""
    C_BOLD=""
    C_DIM=""
    C_CYAN=""
    C_GREEN=""
    C_YELLOW=""
    C_RED=""

    if [ "$NO_COLOR_FLAG" -eq 1 ]; then
        return 0
    fi
    # Respect the NO_COLOR standard (https://no-color.org/) when set and non-empty
    if [ -n "${NO_COLOR:-}" ]; then
        return 0
    fi
    if [ ! -t 1 ]; then
        return 0
    fi
    if [ "${TERM:-dumb}" = "dumb" ]; then
        return 0
    fi

    _esc=$(printf '\033')
    C_RESET="${_esc}[0m"
    C_BOLD="${_esc}[1m"
    C_DIM="${_esc}[2m"
    C_CYAN="${_esc}[36m"
    C_GREEN="${_esc}[32m"
    C_YELLOW="${_esc}[33m"
    C_RED="${_esc}[31m"
}

info()  { printf '%s[info]%s %s\n' "$C_CYAN" "$C_RESET" "$1"; }
ok()    { printf '%s[ ok ]%s %s\n' "$C_GREEN" "$C_RESET" "$1"; }
warn()  { printf '%s[warn]%s %s\n' "$C_YELLOW" "$C_RESET" "$1" >&2; }
err()   { printf '%s[err ]%s %s\n' "$C_RED" "$C_RESET" "$1" >&2; }

is_pos_int() {
    case "$1" in
        ''|*[!0-9]*) return 1 ;;
        *) [ "$1" -gt 0 ] 2>/dev/null ;;
    esac
}

# Robust terminal width detection: $COLUMNS -> stty size -> tput cols -> 80
detect_term_width() {
    _dtw_w=""
    if [ -n "${COLUMNS:-}" ] && is_pos_int "${COLUMNS:-}"; then
        _dtw_w="$COLUMNS"
    fi
    if [ -z "$_dtw_w" ] && [ -t 1 ] && has_cmd stty; then
        _dtw_stty=$(stty size 2>/dev/null || true)
        _dtw_cols=$(printf '%s' "$_dtw_stty" | cut -d' ' -f2)
        if is_pos_int "$_dtw_cols"; then
            _dtw_w="$_dtw_cols"
        fi
    fi
    if [ -z "$_dtw_w" ] && [ -t 1 ] && has_cmd tput; then
        _dtw_tput=$(tput cols 2>/dev/null || true)
        if is_pos_int "$_dtw_tput"; then
            _dtw_w="$_dtw_tput"
        fi
    fi
    if [ -z "$_dtw_w" ]; then
        _dtw_w=80
    fi
    if [ "$_dtw_w" -lt 20 ]; then
        _dtw_w=20
    fi
    TERM_WIDTH="$_dtw_w"
}

print_rule() {
    _pr_char="$1"
    _pr_w="$TERM_WIDTH"
    if [ "$_pr_w" -gt 78 ]; then
        _pr_w=78
    fi
    _pr_i=0
    _pr_line=""
    while [ "$_pr_i" -lt "$_pr_w" ]; do
        _pr_line="${_pr_line}${_pr_char}"
        _pr_i=$((_pr_i + 1))
    done
    printf '%s\n' "$_pr_line"
}

usage() {
    cat <<'EOF'
Usage: ./install.sh [OPTIONS]

Install, update, uninstall, or roll back ladeixa/nvim without silently
overwriting existing files. System dependency installation is strictly opt-in.

Configuration Options:
  (default)                   Install (or update) configuration into ~/.config/nvim
  --update                    Update an existing installation (creates backup first)
  --uninstall                 Safely remove installed configuration (keeps backups & data)
  --rollback [PATH]           Restore the latest (or specified) timestamped backup
  --target DIR                Override target config directory (default: $XDG_CONFIG_HOME/nvim)

Dependency Options:
  --check-deps                Read-only check of required and optional dependencies
  --list-deps                 List all dependency profiles and distro package mappings
  --install-deps              Launch opt-in dependency installer (interactive if TTY)
  --all                       With --install-deps: select all dependency categories
  --language LANG[,LANG...]   With --install-deps: select one or more language profiles
                              (repeatable; e.g. --language cpp --language python)

General Options:
  --no-color                  Disable ANSI colors (also respects NO_COLOR & TERM=dumb)
  -n, --dry-run               Show planned actions without modifying the system
  -y, --yes                   Skip installer confirmation prompts (native package
                              manager confirmation prompts remain active)
  -h, --help                  Show this help message

Examples:
  ./install.sh                                       # Install config (+ optional dep menu)
  ./install.sh --dry-run                             # Preview config install safely
  ./install.sh --check-deps                          # Read-only dependency check
  ./install.sh --list-deps                           # Inspect package mappings per distro
  ./install.sh --install-deps                        # Interactive dependency menu
  ./install.sh --install-deps --all                  # Install all supported categories
  ./install.sh --install-deps --language cpp         # Install C / C++ toolchain
  ./install.sh --install-deps --language python,rust # Install Python and Rust toolchains
  ./install.sh --uninstall                           # Remove config (preserves backups)
  ./install.sh --rollback                            # Restore most recent backup
EOF
}

confirm() {
    _cfm_prompt="$1"
    if [ "$AUTO_YES" -eq 1 ]; then
        info "$_cfm_prompt -> auto-confirmed (--yes)"
        return 0
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would prompt: $_cfm_prompt"
        return 0
    fi
    printf '%s [y/N]: ' "$_cfm_prompt"
    if ! IFS= read -r _cfm_answer; then
        printf '\n'
        return 1
    fi
    case "$_cfm_answer" in
        y|Y|yes|YES|Yes) return 0 ;;
        *) return 1 ;;
    esac
}

# Check Neovim >= 0.11.2 (LazyVim requirement)
check_nvim_version() {
    if ! has_cmd nvim; then
        return 1
    fi
    _ver=$(nvim --version 2>/dev/null | head -n 1 | sed -n 's/^NVIM v\([0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*\).*/\1/p')
    if [ -z "$_ver" ]; then
        return 0
    fi
    _major=$(printf '%s' "$_ver" | cut -d. -f1)
    _minor=$(printf '%s' "$_ver" | cut -d. -f2)
    _patch=$(printf '%s' "$_ver" | cut -d. -f3)
    if [ "$_major" -gt 0 ]; then
        return 0
    fi
    if [ "$_minor" -gt 11 ]; then
        return 0
    fi
    if [ "$_minor" -eq 11 ] && [ "$_patch" -ge 2 ]; then
        return 0
    fi
    return 2
}

# Check pipe-separated alternative command names (e.g. "fd|fdfind")
has_any_cmd() {
    _hac_alts="$1"
    _hac_old_ifs=$IFS
    IFS='|'
    for _hac_c in $_hac_alts; do
        if has_cmd "$_hac_c"; then
            IFS=$_hac_old_ifs
            return 0
        fi
    done
    IFS=$_hac_old_ifs
    return 1
}

# ─── Read-Only Dependency Check (--check-deps) ────────────────────────────
check_dependencies() {
    _missing_req=0
    printf '\n=== Required Dependencies ===\n'

    if has_cmd nvim; then
        _nvim_ver=$(nvim --version 2>/dev/null | head -n 1)
        if check_nvim_version; then
            ok "neovim ($_nvim_ver)"
        else
            err "neovim >= 0.11.2 required by LazyVim (found: $_nvim_ver)"
            _missing_req=1
        fi
    else
        err "neovim (nvim >= 0.11.2) - NOT FOUND"
        _missing_req=1
    fi

    if has_cmd git; then
        ok "git ($(git --version 2>/dev/null | head -n 1))"
    else
        err "git - NOT FOUND (required by lazy.nvim)"
        _missing_req=1
    fi

    if has_cmd cc || has_cmd gcc || has_cmd clang; then
        ok "C compiler (available for Treesitter parser builds)"
    else
        warn "C compiler (gcc/clang/cc) - NOT FOUND (recommended for nvim-treesitter)"
    fi

    printf '\n=== Optional Dependencies (Not Auto-Installed) ===\n'
    for _pair in \
        "rg:ripgrep (fast grep/picker)" \
        "fd|fdfind:fd (fast file finder)" \
        "curl:curl (Mason downloads)" \
        "unzip:unzip (Mason archives)" \
        "wl-copy|xclip|xsel:clipboard utility (system clipboard)" \
        "make:Make (C/C++ Make projects)" \
        "cmake:CMake (C/C++ CMake projects)" \
        "ninja:Ninja (optional CMake build backend)" \
        "clangd:clangd (C/C++ LSP; also installed via :Mason)" \
        "python3:Python 3 (runner + venvs)" \
        "ruff:Ruff (Python lint/format; also installed via :Mason)" \
        "basedpyright-langserver:BasedPyright (Python LSP; also installed via :Mason)" \
        "rustc:Rust compiler (rustc)" \
        "cargo:Cargo (Rust projects & workspaces)" \
        "go:Go toolchain" \
        "node:Node.js (JS/TS runner)" \
        "npm:npm (JS/TS package scripts)" \
        "tsx:tsx (optional TypeScript runner; Node 22.6+ also supported)" \
        "java:Java JDK (Java runner)" \
        "mvn:Maven (Java projects)" \
        "gradle:Gradle (Java/Kotlin projects)" \
        "dotnet:.NET SDK (C# runner)" \
        "kotlinc:Kotlin compiler" \
        "php:PHP runtime" \
        "composer:Composer (PHP project tool)" \
        "ruby:Ruby runtime" \
        "bundle:Bundler (Ruby Gemfile projects)" \
        "fish:Fish shell" \
        "shellcheck:ShellCheck (shell static analysis)"
    do
        _cmds=${_pair%%:*}
        _desc=${_pair#*:}
        if has_any_cmd "$_cmds"; then
            ok "$_desc"
        else
            info "optional missing: $_desc"
        fi
    done

    _m3_file="$HOME/.local/state/quickshell/user/generated/material_colors.scss"
    if [ -f "$_m3_file" ]; then
        ok "End4Dots Material You palette detected ($_m3_file)"
    else
        info "End4Dots palette not found ($_m3_file) - Neovim will fall back cleanly to Catppuccin Mocha"
    fi
    printf '\n'

    return "$_missing_req"
}

# ─── Distribution & Native Package DB Detection ───────────────────────────

# Safely parse a single KEY=value field from an os-release file without sourcing it.
read_os_release_field() {
    _file="$1"
    _key="$2"
    if [ ! -r "$_file" ]; then
        return 0
    fi
    sed -n "s/^${_key}=//p" "$_file" 2>/dev/null | head -n 1 | sed 's/^"//; s/"$//; s/^'\''//; s/'\''$//'
}

detect_distro() {
    _os_rel="${NVIM_INSTALL_OS_RELEASE:-/etc/os-release}"
    DISTRO_ID=""
    DISTRO_LIKE=""
    DISTRO_NAME="Unknown"
    DISTRO_FAMILY="unsupported"
    PKG_MANAGER=""

    if [ -r "$_os_rel" ]; then
        DISTRO_ID=$(read_os_release_field "$_os_rel" "ID" | tr '[:upper:]' '[:lower:]')
        DISTRO_LIKE=$(read_os_release_field "$_os_rel" "ID_LIKE" | tr '[:upper:]' '[:lower:]')
        DISTRO_NAME=$(read_os_release_field "$_os_rel" "PRETTY_NAME")
        if [ -z "$DISTRO_NAME" ]; then
            DISTRO_NAME="${DISTRO_ID:-Unknown}"
        fi
    fi

    _tokens=" $DISTRO_ID $DISTRO_LIKE "
    case "$_tokens" in
        *" arch "*|*" archlinux "*|*" cachyos "*|*" endeavouros "*|*" manjaro "*|*" garuda "*)
            DISTRO_FAMILY="arch"
            if has_cmd pacman; then
                PKG_MANAGER="pacman"
            fi
            ;;
        *" debian "*|*" ubuntu "*|*" linuxmint "*|*" pop "*|*" elementary "*|*" kali "*|*" raspbian "*)
            DISTRO_FAMILY="debian"
            if has_cmd apt-get; then
                PKG_MANAGER="apt"
            fi
            ;;
        *" fedora "*|*" nobara "*|*" ultramarine "*)
            DISTRO_FAMILY="fedora"
            if has_cmd dnf; then
                PKG_MANAGER="dnf"
            fi
            ;;
        *)
            DISTRO_FAMILY="unsupported"
            PKG_MANAGER=""
            ;;
    esac
}

# Query native package manager database once (read-only, zero sudo).
# Sets PKG_DB_AVAILABLE=1 and caches newline-delimited package names in INSTALLED_PKGS_NL.
load_installed_pkg_db() {
    PKG_DB_AVAILABLE=0
    INSTALLED_PKGS_NL=""

    case "$DISTRO_FAMILY" in
        arch)
            if has_cmd pacman; then
                if _db_out=$(pacman -Qq 2>/dev/null); then
                    PKG_DB_AVAILABLE=1
                    INSTALLED_PKGS_NL="
${_db_out}
"
                fi
            fi
            ;;
        debian)
            if has_cmd dpkg-query; then
                if _db_raw=$(dpkg-query -W -f='${Status}\t${Package}\n' 2>/dev/null); then
                    _db_out=$(printf '%s\n' "$_db_raw" | sed -n 's/^install ok installed	//p')
                    PKG_DB_AVAILABLE=1
                    INSTALLED_PKGS_NL="
${_db_out}
"
                fi
            fi
            ;;
        fedora)
            if has_cmd rpm; then
                if _db_out=$(rpm -qa --qf '%{NAME}\n' 2>/dev/null); then
                    PKG_DB_AVAILABLE=1
                    INSTALLED_PKGS_NL="
${_db_out}
"
                fi
            fi
            ;;
    esac
}

is_pkg_installed() {
    _ipi_pkg="$1"
    if [ "$PKG_DB_AVAILABLE" -ne 1 ]; then
        return 1
    fi
    case "$INSTALLED_PKGS_NL" in
        *"
${_ipi_pkg}
"*) return 0 ;;
        *) return 1 ;;
    esac
}

# ─── Dependency Profile Catalog (Strictly Verified Package Names) ─────────

normalize_dep_group() {
    _raw=$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')
    case "$_raw" in
        core|tools|base)                  printf 'core' ;;
        cpp|c|c++|c/c++|cxx|cc)           printf 'cpp' ;;
        python|py|python3)                printf 'python' ;;
        rust|rs|cargo)                    printf 'rust' ;;
        go|golang)                        printf 'go' ;;
        javascript|js|node|nodejs)        printf 'javascript' ;;
        typescript|ts)                    printf 'typescript' ;;
        java|jdk|jvm)                     printf 'java' ;;
        csharp|cs|c#|dotnet|.net)         printf 'csharp' ;;
        kotlin|kt)                        printf 'kotlin' ;;
        php)                              printf 'php' ;;
        ruby|rb)                          printf 'ruby' ;;
        lua)                              printf 'lua' ;;
        shell|sh|bash|fish)               printf 'shell' ;;
        *)                                return 1 ;;
    esac
}

dep_group_title() {
    case "$1" in
        core)       printf 'Core development tools' ;;
        cpp)        printf 'C / C++' ;;
        python)     printf 'Python' ;;
        rust)       printf 'Rust' ;;
        go)         printf 'Go' ;;
        javascript) printf 'JavaScript' ;;
        typescript) printf 'TypeScript' ;;
        java)       printf 'Java' ;;
        csharp)     printf 'C#' ;;
        kotlin)     printf 'Kotlin' ;;
        php)        printf 'PHP' ;;
        ruby)       printf 'Ruby' ;;
        lua)        printf 'Lua' ;;
        shell)      printf 'Bash / Fish / Shell tools' ;;
    esac
}

dep_group_tag() {
    case "$1" in
        core)              printf '[recommended]' ;;
        cpp|python|rust)   printf '[day-1]' ;;
        lua)               printf '[optional]' ;;
        *)                 printf '' ;;
    esac
}

dep_group_recommendation_reason() {
    case "$1" in
        core)
            printf 'Recommended for all users: supplies CLI tools used by LazyVim (git), Snacks picker (ripgrep, fd), Mason (curl, unzip), and system clipboard.'
            ;;
        cpp)
            printf 'Recommended (Day-1 LazyVim extra lang.clangd enabled): provides C/C++ compilers, Treesitter C compiler, Make/CMake build tools for <F5> and DAP.'
            ;;
        python)
            printf 'Recommended (Day-1 LazyVim extra lang.python enabled): provides Python 3, pip, and venv needed for the <F5> runner, virtualenvs, and Mason debugpy.'
            ;;
        rust)
            printf 'Recommended (Day-1 LazyVim extra lang.rust enabled): provides rustc, cargo, rustfmt, clippy, and rust-src required by rustaceanvim and Cargo DAP.'
            ;;
        lua)
            printf 'Optional (not required): <F5> runs Lua via built-in nvim -l; Mason already installs lua-language-server and stylua.'
            ;;
        *)
            printf 'Optional language profile: install only if you develop in this language.'
            ;;
    esac
}

dep_group_components() {
    case "$1" in
        core)       printf 'VCS (git), Search (ripgrep, fd), Mason fetch (curl, unzip), Clipboard (wl-clipboard, xclip)' ;;
        cpp)        printf 'Compilers (gcc/g++, clang), Build tools (make, cmake, ninja)' ;;
        python)     printf 'Runtime (python3), Package manager & envs (pip, venv)' ;;
        rust)       printf 'Toolchain (rustc, cargo), Format/Lint (rustfmt, clippy), Stdlib sources (rust-src)' ;;
        go)         printf 'Compiler & module runner (go)' ;;
        javascript) printf 'Runtime (nodejs), Package manager (npm)' ;;
        typescript) printf 'Runtime & scripts (nodejs, npm); standalone TS runner (tsx manual hint or Node 22.6+)' ;;
        java)       printf 'JDK (java, javac), Project build tools (Maven, Gradle)' ;;
        csharp)     printf '.NET SDK & project runner (dotnet)' ;;
        kotlin)     printf 'Kotlin compiler (kotlinc), JVM runtime (JDK), Build tool (Gradle)' ;;
        php)        printf 'CLI runtime (php), Dependency manager (composer)' ;;
        ruby)       printf 'Runtime (ruby), Gemfile runner (bundler)' ;;
        lua)        printf 'Standalone Lua interpreter (optional; <F5> uses nvim -l)' ;;
        shell)      printf 'Shell interpreters (bash, fish), Static linter (shellcheck)' ;;
    esac
}

dep_group_mason_tools() {
    case "$1" in
        core)   printf '(none - core tools are OS-level CLI utilities)' ;;
        cpp)    printf 'clangd (LSP + clang-tidy), codelldb (DAP debugger)' ;;
        python) printf 'basedpyright (LSP), ruff (lint + ruff_format), debugpy (DAP debugger)' ;;
        rust)   printf 'rust-analyzer (LSP), codelldb (DAP debugger)' ;;
        lua)    printf 'lua-language-server (LSP), stylua (formatter)' ;;
        shell)  printf 'shfmt (formatter, managed by LazyVim Mason defaults)' ;;
        go)     printf 'Optional via :LazyExtras -> lang.go (gopls, delve, gofumpt)' ;;
        java)   printf 'Optional via :LazyExtras -> lang.java (jdtls, java-debug-adapter)' ;;
        javascript|typescript) printf 'Optional via :LazyExtras -> lang.typescript (vtsls)' ;;
        csharp) printf 'Optional via :LazyExtras -> lang.dotnet (omnisharp, netcoredbg)' ;;
        kotlin) printf 'Optional via :LazyExtras -> lang.kotlin' ;;
        php)    printf 'Optional via :LazyExtras -> lang.php' ;;
        ruby)   printf 'Optional via :LazyExtras -> lang.ruby' ;;
    esac
}

dep_group_lazy_plugins() {
    case "$1" in
        core)   printf 'LazyVim core, snacks.nvim, mason.nvim, nvim-treesitter' ;;
        cpp)    printf 'lazyvim.plugins.extras.lang.clangd (clangd_extensions.nvim), nvim-dap' ;;
        python) printf 'lazyvim.plugins.extras.lang.python (venv-selector.nvim, nvim-dap-python), conform.nvim' ;;
        rust)   printf 'lazyvim.plugins.extras.lang.rust (rustaceanvim, crates.nvim), nvim-dap' ;;
        lua)    printf 'lazydev.nvim, conform.nvim (stylua)' ;;
        *)      printf 'Built-in <F5> runner (lua/config/languages.lua); optional :LazyExtras lang extra' ;;
    esac
}

dep_group_summary() {
    case "$1" in
        core)       printf 'git, ripgrep, fd, curl, unzip, clipboard (wl-clipboard, xclip)' ;;
        cpp)        printf 'gcc/g++, clang, make, cmake, ninja (DAP uses Mason codelldb)' ;;
        python)     printf 'python3, pip, venv (LSP/format/DAP via Mason)' ;;
        rust)       printf 'rustc, cargo, rustfmt, clippy, rust-src (LSP/DAP via Mason)' ;;
        go)         printf 'go toolchain (go run / go.mod / go.work)' ;;
        javascript) printf 'nodejs, npm' ;;
        typescript) printf 'nodejs, npm (+ manual hint for tsx)' ;;
        java)       printf 'JDK, Maven, Gradle' ;;
        csharp)     printf '.NET SDK (dotnet)' ;;
        kotlin)     printf 'kotlinc, JDK, Gradle' ;;
        php)        printf 'php, composer' ;;
        ruby)       printf 'ruby, bundler' ;;
        lua)        printf 'standalone lua (optional: <F5> runner uses nvim -l)' ;;
        shell)      printf 'bash, fish, shellcheck (shfmt managed by Mason)' ;;
    esac
}

# Verified native repository packages per (family, group).
dep_group_packages() {
    _dg_fam="$1"
    _dg_grp="$2"
    case "$_dg_fam:$_dg_grp" in
        arch:core)         printf 'git ripgrep fd curl unzip wl-clipboard xclip' ;;
        debian:core)       printf 'git ripgrep fd-find curl unzip wl-clipboard xclip' ;;
        fedora:core)       printf 'git ripgrep fd-find curl unzip wl-clipboard xclip' ;;

        arch:cpp)          printf 'gcc clang make cmake ninja' ;;
        debian:cpp)        printf 'gcc g++ clang make cmake ninja-build' ;;
        fedora:cpp)        printf 'gcc gcc-c++ clang make cmake ninja-build' ;;

        arch:python)       printf 'python python-pip' ;;
        debian:python)     printf 'python3 python3-pip python3-venv' ;;
        fedora:python)     printf 'python3 python3-pip' ;;

        arch:rust)         printf 'rust rust-src' ;;
        debian:rust)       printf 'rustc cargo rustfmt rust-clippy rust-src' ;;
        fedora:rust)       printf 'rust cargo rustfmt clippy rust-src' ;;

        arch:go)           printf 'go' ;;
        debian:go)         printf 'golang-go' ;;
        fedora:go)         printf 'golang' ;;

        arch:javascript)   printf 'nodejs npm' ;;
        debian:javascript) printf 'nodejs npm' ;;
        fedora:javascript) printf 'nodejs npm' ;;

        arch:typescript)   printf 'nodejs npm' ;;
        debian:typescript) printf 'nodejs npm' ;;
        fedora:typescript) printf 'nodejs npm' ;;

        arch:java)         printf 'jdk-openjdk maven gradle' ;;
        debian:java)       printf 'default-jdk maven gradle' ;;
        fedora:java)       printf 'java-latest-openjdk-devel maven' ;;

        arch:csharp)       printf 'dotnet-sdk' ;;
        debian:csharp)     printf '' ;;
        fedora:csharp)     printf 'dotnet-sdk-8.0' ;;

        arch:kotlin)       printf 'kotlin jdk-openjdk gradle' ;;
        debian:kotlin)     printf 'kotlin default-jdk gradle' ;;
        fedora:kotlin)     printf 'java-latest-openjdk-devel' ;;

        arch:php)          printf 'php composer' ;;
        debian:php)        printf 'php-cli composer' ;;
        fedora:php)        printf 'php-cli composer' ;;

        arch:ruby)         printf 'ruby ruby-bundler' ;;
        debian:ruby)       printf 'ruby bundler' ;;
        fedora:ruby)       printf 'ruby rubygem-bundler' ;;

        arch:lua)          printf 'lua' ;;
        debian:lua)        printf 'lua5.4' ;;
        fedora:lua)        printf 'lua' ;;

        arch:shell)        printf 'bash fish shellcheck' ;;
        debian:shell)      printf 'bash fish shellcheck' ;;
        fedora:shell)      printf 'bash fish ShellCheck' ;;

        *)                 printf '' ;;
    esac
}

distro_family_label() {
    case "$1" in
        arch)   printf 'Arch Linux' ;;
        debian) printf 'Debian/Ubuntu' ;;
        fedora) printf 'Fedora' ;;
        *)      printf '%s' "$1" ;;
    esac
}

# Short tool names unavailable in official repositories for (family, group)
dep_group_unavail_names() {
    _dgun_fam="$1"
    _dgun_grp="$2"
    case "$_dgun_fam:$_dgun_grp" in
        *:typescript)  printf 'tsx' ;;
        fedora:java)   printf 'gradle' ;;
        debian:csharp) printf 'dotnet-sdk' ;;
        fedora:kotlin) printf 'kotlin, gradle' ;;
        *)             printf '' ;;
    esac
}

# Detailed unavailability reason (without manual instructions)
dep_group_unavailable() {
    _dgu_fam="$1"
    _dgu_grp="$2"
    _dgu_label=$(distro_family_label "$_dgu_fam")
    case "$_dgu_fam:$_dgu_grp" in
        *:typescript)
            printf "tsx: not packaged in official %s repositories.\n" "$_dgu_label"
            ;;
        fedora:java)
            printf "gradle: retired from official Fedora DNF repositories.\n"
            ;;
        debian:csharp)
            printf "dotnet-sdk: not available in default Debian/Ubuntu standard repositories.\n"
            ;;
        fedora:kotlin)
            printf "kotlin, gradle: not packaged in official Fedora DNF repositories.\n"
            ;;
    esac
}

# Concrete manual installation instructions for unavailable tools
dep_group_manual_hint() {
    _dgm_fam="$1"
    _dgm_grp="$2"
    case "$_dgm_fam:$_dgm_grp" in
        *:typescript)
            printf "tsx: use Node.js 22.6+ (native TS), run 'npm install -g tsx', or install bun/deno.\n"
            ;;
        fedora:java)
            printf "gradle: use your project's './gradlew' wrapper or install from https://gradle.org/install/ (or SDKMAN!).\n"
            ;;
        debian:csharp)
            printf "dotnet-sdk: install via Microsoft's Linux feed (https://learn.microsoft.com/dotnet/core/install/linux).\n"
            ;;
        fedora:kotlin)
            printf "kotlin / gradle: install via https://kotlinlang.org/docs/command-line.html and https://gradle.org/install/ (or SDKMAN!).\n"
            ;;
    esac
}

# Informational notes clarifying Mason / Neovim overlap.
dep_group_notes() {
    _dgn_fam="$1"
    _dgn_grp="$2"
    case "$_dgn_grp" in
        core)
            if [ "$_dgn_fam" = "debian" ]; then
                printf "Debian/Ubuntu 'fd-find' installs the binary as 'fdfind'.\n"
            fi
            printf "'fzf' is not installed because LazyVim uses snacks.picker by default.\n"
            ;;
        cpp)
            printf "'clangd' (LSP) and 'codelldb' (DAP) are installed automatically by Mason; 'gdb' is not required.\n"
            ;;
        python)
            printf "'basedpyright', 'ruff', and 'debugpy' are installed automatically by Mason.\n"
            ;;
        rust)
            printf "'rust-analyzer' and 'codelldb' are installed automatically by Mason.\n"
            ;;
        lua)
            printf "<F5> runs Lua via 'nvim -l' (no system Lua required); 'lua-language-server' and 'stylua' are Mason-managed.\n"
            ;;
        shell)
            printf "'shfmt' is already installed automatically by Mason.\n"
            ;;
    esac
}

# Commands verified after installing a group (space-separated; pipe means alternatives).
dep_group_verify_cmds() {
    _dgv_fam="$1"
    _dgv_grp="$2"
    case "$_dgv_fam:$_dgv_grp" in
        *:core)         printf 'git rg fd|fdfind curl unzip wl-copy|xclip' ;;
        *:cpp)          printf 'gcc g++ clang make cmake ninja' ;;
        *:python)       printf 'python3 pip3|pip' ;;
        *:rust)         printf 'rustc cargo rustfmt cargo-clippy|clippy-driver' ;;
        *:go)           printf 'go' ;;
        *:javascript)   printf 'node npm' ;;
        *:typescript)   printf 'node npm' ;;
        fedora:java)    printf 'java javac mvn' ;;
        *:java)         printf 'java javac mvn gradle' ;;
        debian:csharp)  printf '' ;;
        *:csharp)       printf 'dotnet' ;;
        fedora:kotlin)  printf 'java javac' ;;
        *:kotlin)       printf 'kotlinc java gradle' ;;
        *:php)          printf 'php composer' ;;
        *:ruby)         printf 'ruby bundle' ;;
        *:lua)          printf 'lua|lua5.4' ;;
        *:shell)        printf 'bash fish shellcheck' ;;
        *)              printf '' ;;
    esac
}

# Primary command hint used ONLY to detect non-distro external installs (e.g. rustup/nvm)
# without ever marking a profile as fully installed from a single binary.
dep_group_external_hint_cmd() {
    case "$1" in
        rust)       printf 'rustc' ;;
        go)         printf 'go' ;;
        javascript) printf 'node' ;;
        typescript) printf 'node' ;;
        python)     printf 'python3' ;;
        java)       printf 'java' ;;
        csharp)     printf 'dotnet' ;;
        kotlin)     printf 'kotlinc' ;;
        *)          printf '' ;;
    esac
}

# ─── Space-Delimited List Helpers ─────────────────────────────────────────
list_contains() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

list_toggle() {
    _lt_list="$1"
    _lt_item="$2"
    if list_contains "$_lt_list" "$_lt_item"; then
        _lt_out=""
        for _lt_w in $_lt_list; do
            if [ "$_lt_w" != "$_lt_item" ]; then
                _lt_out="${_lt_out:+$_lt_out }$_lt_w"
            fi
        done
        printf '%s' "$_lt_out"
    else
        printf '%s' "${_lt_list:+$_lt_list }$_lt_item"
    fi
}

list_add_unique() {
    _la_list="$1"
    _la_item="$2"
    if list_contains "$_la_list" "$_la_item"; then
        printf '%s' "$_la_list"
    else
        printf '%s' "${_la_list:+$_la_list }$_la_item"
    fi
}

list_count() {
    _lcnt_n=0
    for _lcnt_w in $1; do
        _lcnt_n=$((_lcnt_n + 1))
    done
    printf '%d' "$_lcnt_n"
}

group_by_index() {
    _gbi_target="$1"
    _gbi_i=1
    for _gbi_g in $ALL_DEP_GROUPS; do
        if [ "$_gbi_i" -eq "$_gbi_target" ]; then
            printf '%s' "$_gbi_g"
            return 0
        fi
        _gbi_i=$((_gbi_i + 1))
    done
    return 1
}

# Compute exact native package counts for (family, group):
# Sets GRP_TOTAL, GRP_INSTALLED, GRP_MISSING.
group_pkg_counts() {
    _gpc_fam="$1"
    _gpc_grp="$2"
    GRP_TOTAL=0
    GRP_INSTALLED=0
    GRP_MISSING=0

    _gpc_pkgs=$(dep_group_packages "$_gpc_fam" "$_gpc_grp")
    for _gpc_p in $_gpc_pkgs; do
        GRP_TOTAL=$((GRP_TOTAL + 1))
        if is_pkg_installed "$_gpc_p"; then
            GRP_INSTALLED=$((GRP_INSTALLED + 1))
        else
            GRP_MISSING=$((GRP_MISSING + 1))
        fi
    done
}

# Produce honest status label & color for a category row.
# Sets ROW_STATUS_TEXT and ROW_STATUS_COLOR.
compute_group_status() {
    _cgs_fam="$1"
    _cgs_grp="$2"
    ROW_STATUS_TEXT=""
    ROW_STATUS_COLOR=""

    if [ "$_cgs_fam" = "unsupported" ]; then
        ROW_STATUS_TEXT="manual only (unsupported distro)"
        ROW_STATUS_COLOR="$C_YELLOW"
        return 0
    fi

    group_pkg_counts "$_cgs_fam" "$_cgs_grp"
    _cgs_unavail=$(dep_group_unavail_names "$_cgs_fam" "$_cgs_grp")

    if [ "$GRP_TOTAL" -eq 0 ]; then
        if [ -n "$_cgs_unavail" ]; then
            ROW_STATUS_TEXT="manual only (unavail: $_cgs_unavail)"
        else
            ROW_STATUS_TEXT="manual only"
        fi
        ROW_STATUS_COLOR="$C_YELLOW"
        return 0
    fi

    if [ "$PKG_DB_AVAILABLE" -ne 1 ]; then
        if [ -n "$_cgs_unavail" ]; then
            ROW_STATUS_TEXT="status unknown ($GRP_TOTAL pkgs; manual: $_cgs_unavail)"
        else
            ROW_STATUS_TEXT="status unknown ($GRP_TOTAL pkgs)"
        fi
        ROW_STATUS_COLOR="$C_DIM"
        return 0
    fi

    if [ "$GRP_INSTALLED" -eq "$GRP_TOTAL" ]; then
        if [ -n "$_cgs_unavail" ]; then
            ROW_STATUS_TEXT="installed ($GRP_INSTALLED/$GRP_TOTAL; manual: $_cgs_unavail)"
            ROW_STATUS_COLOR="$C_YELLOW"
        else
            ROW_STATUS_TEXT="installed ($GRP_INSTALLED/$GRP_TOTAL)"
            ROW_STATUS_COLOR="$C_GREEN"
        fi
        return 0
    fi

    if [ "$GRP_INSTALLED" -gt 0 ]; then
        if [ -n "$_cgs_unavail" ]; then
            ROW_STATUS_TEXT="partial ($GRP_INSTALLED/$GRP_TOTAL; manual: $_cgs_unavail)"
        else
            ROW_STATUS_TEXT="partial ($GRP_INSTALLED/$GRP_TOTAL)"
        fi
        ROW_STATUS_COLOR="$C_YELLOW"
        return 0
    fi

    # 0 of N native packages installed
    if [ "$_cgs_grp" = "lua" ]; then
        ROW_STATUS_TEXT="not required (0/$GRP_TOTAL; uses nvim -l)"
        ROW_STATUS_COLOR="$C_DIM"
        return 0
    fi

    _cgs_ext=""
    _cgs_hint_cmd=$(dep_group_external_hint_cmd "$_cgs_grp")
    if [ -n "$_cgs_hint_cmd" ] && has_cmd "$_cgs_hint_cmd"; then
        _cgs_ext="; external in PATH"
    fi

    if [ -n "$_cgs_unavail" ]; then
        ROW_STATUS_TEXT="not installed (0/$GRP_TOTAL; manual: $_cgs_unavail${_cgs_ext})"
    else
        ROW_STATUS_TEXT="not installed (0/$GRP_TOTAL${_cgs_ext})"
    fi
    ROW_STATUS_COLOR="$C_DIM"
}

# Build deduplicated selection plan across chosen groups.
# Sets:
#   PLAN_GROUPS          (canonical order)
#   PLAN_ALL_PKGS        (all native pkgs for selected groups)
#   PLAN_WILL_INSTALL    (only missing native pkgs; or all if PKG_DB_AVAILABLE=0)
#   PLAN_ALREADY_INST    (native pkgs already installed in DB)
#   PLAN_UNAVAIL_MSGS    (newline-separated repo unavailability reasons)
#   PLAN_MANUAL_MSGS     (newline-separated manual install hints)
#   PLAN_MASON_MSGS      (newline-separated Mason scope lines)
#   PLAN_NOTE_MSGS       (newline-separated notes)
compute_selection_plan() {
    _csp_fam="$1"
    _csp_raw_groups="$2"

    PLAN_GROUPS=""
    for _csp_g in $ALL_DEP_GROUPS; do
        if list_contains "$_csp_raw_groups" "$_csp_g"; then
            PLAN_GROUPS="${PLAN_GROUPS:+$PLAN_GROUPS }$_csp_g"
        fi
    done

    PLAN_ALL_PKGS=""
    PLAN_WILL_INSTALL=""
    PLAN_ALREADY_INST=""
    PLAN_UNAVAIL_MSGS=""
    PLAN_MANUAL_MSGS=""
    PLAN_MASON_MSGS=""
    PLAN_NOTE_MSGS=""

    for _csp_g in $PLAN_GROUPS; do
        _csp_pkgs=$(dep_group_packages "$_csp_fam" "$_csp_g")
        for _csp_p in $_csp_pkgs; do
            PLAN_ALL_PKGS=$(list_add_unique "$PLAN_ALL_PKGS" "$_csp_p")
            if [ "$PKG_DB_AVAILABLE" -eq 1 ] && is_pkg_installed "$_csp_p"; then
                PLAN_ALREADY_INST=$(list_add_unique "$PLAN_ALREADY_INST" "$_csp_p")
            else
                PLAN_WILL_INSTALL=$(list_add_unique "$PLAN_WILL_INSTALL" "$_csp_p")
            fi
        done

        _csp_u=$(dep_group_unavailable "$_csp_fam" "$_csp_g")
        if [ -n "$_csp_u" ]; then
            PLAN_UNAVAIL_MSGS="${PLAN_UNAVAIL_MSGS}${_csp_u}
"
        fi

        _csp_m=$(dep_group_manual_hint "$_csp_fam" "$_csp_g")
        if [ -n "$_csp_m" ]; then
            PLAN_MANUAL_MSGS="${PLAN_MANUAL_MSGS}${_csp_m}
"
        fi

        _csp_title=$(dep_group_title "$_csp_g")
        _csp_mason=$(dep_group_mason_tools "$_csp_g")
        PLAN_MASON_MSGS="${PLAN_MASON_MSGS}${_csp_title}: ${_csp_mason}
"

        _csp_n=$(dep_group_notes "$_csp_fam" "$_csp_g")
        if [ -n "$_csp_n" ]; then
            PLAN_NOTE_MSGS="${PLAN_NOTE_MSGS}${_csp_n}
"
        fi
    done
}

format_pm_command() {
    _fpc_pm="$1"
    _fpc_priv="$2"
    _fpc_pkgs="$3"
    case "$_fpc_pm" in
        pacman)
            printf '%spacman -S --needed %s' "${_fpc_priv:+$_fpc_priv }" "$_fpc_pkgs"
            ;;
        apt)
            printf '%sapt-get update && %sapt-get install %s' "${_fpc_priv:+$_fpc_priv }" "${_fpc_priv:+$_fpc_priv }" "$_fpc_pkgs"
            ;;
        dnf)
            printf '%sdnf install %s' "${_fpc_priv:+$_fpc_priv }" "$_fpc_pkgs"
            ;;
    esac
}

# ─── List Dependency Profiles (--list-deps) ───────────────────────────────
do_list_deps() {
    detect_distro
    load_installed_pkg_db
    printf '\n=== ladeixa/nvim - System Dependency Profiles ===\n'
    printf 'Detected system : %s\n' "$DISTRO_NAME"
    if [ "$DISTRO_FAMILY" != "unsupported" ]; then
        printf 'Distro family   : %s (package manager: %s)\n' "$DISTRO_FAMILY" "${PKG_MANAGER:-NOT FOUND}"
    else
        printf 'Distro family   : unsupported (supported: Arch/pacman, Debian/Ubuntu/apt, Fedora/dnf)\n'
    fi
    printf '\nResponsibility Split:\n'
    printf '  1. System packages (this opt-in menu) : compilers, runtimes, build tools, CLI utils\n'
    printf '  2. Mason (:Mason inside Neovim)       : clangd, codelldb, basedpyright, ruff, debugpy,\n'
    printf '                                          rust-analyzer, lua-language-server, stylua, shfmt\n'
    printf '  3. lazy.nvim (inside Neovim)          : Neovim plugins pinned in nvim/lazy-lock.json\n\n'

    for _g in $ALL_DEP_GROUPS; do
        _title=$(dep_group_title "$_g")
        _tag=$(dep_group_tag "$_g")
        _sum=$(dep_group_summary "$_g")
        compute_group_status "$DISTRO_FAMILY" "$_g"
        printf '%-12s %s%s - %s\n' "$_g" "$_title" "${_tag:+ $_tag}" "$_sum"
        printf '             status : %s\n' "$ROW_STATUS_TEXT"
        for _fam in arch debian fedora; do
            _pkgs=$(dep_group_packages "$_fam" "$_g")
            if [ -n "$_pkgs" ]; then
                printf '             %-7s: %s\n' "$_fam" "$_pkgs"
            else
                printf '             %-7s: (manual install required)\n' "$_fam"
            fi
        done
    done
    printf '\nUsage:\n'
    printf '  ./install.sh --install-deps\n'
    printf '  ./install.sh --install-deps --all\n'
    printf '  ./install.sh --install-deps --language cpp --language python\n\n'
}

# ─── Interactive Sub-Views: Category Details & Help ───────────────────────
show_dep_details() {
    _sdd_grp="$1"
    detect_term_width
    _sdd_title=$(dep_group_title "$_sdd_grp")
    _sdd_tag=$(dep_group_tag "$_sdd_grp")
    _sdd_reason=$(dep_group_recommendation_reason "$_sdd_grp")
    _sdd_comp=$(dep_group_components "$_sdd_grp")
    _sdd_mason=$(dep_group_mason_tools "$_sdd_grp")
    _sdd_lazy=$(dep_group_lazy_plugins "$_sdd_grp")
    _sdd_pkgs=$(dep_group_packages "$DISTRO_FAMILY" "$_sdd_grp")
    _sdd_unavail=$(dep_group_unavailable "$DISTRO_FAMILY" "$_sdd_grp")
    _sdd_manual=$(dep_group_manual_hint "$DISTRO_FAMILY" "$_sdd_grp")
    _sdd_notes=$(dep_group_notes "$DISTRO_FAMILY" "$_sdd_grp")

    printf '\n'
    print_rule '-'
    printf '%s  Details: %s%s%s\n' "$C_BOLD" "$_sdd_title" "${_sdd_tag:+ $_sdd_tag}" "$C_RESET"
    print_rule '-'
    printf '  Recommendation : %s\n' "$_sdd_reason"
    printf '  Components     : %s\n\n' "$_sdd_comp"

    printf '  1. System packages (%s):\n' "${PKG_MANAGER:-unsupported}"
    if [ -n "$_sdd_pkgs" ]; then
        for _sdd_p in $_sdd_pkgs; do
            if [ "$PKG_DB_AVAILABLE" -eq 1 ]; then
                if is_pkg_installed "$_sdd_p"; then
                    printf '     %s[installed]%s    %s\n' "$C_GREEN" "$C_RESET" "$_sdd_p"
                else
                    printf '     %s[will install]%s %s\n' "$C_CYAN" "$C_RESET" "$_sdd_p"
                fi
            else
                printf '     [package]      %s\n' "$_sdd_p"
            fi
        done
    else
        printf '     (no native repository packages for %s)\n' "$DISTRO_FAMILY"
    fi

    if [ -n "$_sdd_unavail" ]; then
        printf '\n  Unavailable in official repositories:\n'
        printf '%s' "$_sdd_unavail" | while IFS= read -r _sdd_line; do
            [ -n "$_sdd_line" ] && printf '     %s[unavailable]%s  %s\n' "$C_YELLOW" "$C_RESET" "$_sdd_line"
        done
    fi

    if [ -n "$_sdd_manual" ]; then
        printf '\n  Manual installation required:\n'
        printf '%s' "$_sdd_manual" | while IFS= read -r _sdd_line; do
            [ -n "$_sdd_line" ] && printf '     %s[manual]%s       %s\n' "$C_YELLOW" "$C_RESET" "$_sdd_line"
        done
    fi

    printf '\n  2. Managed by Mason (:Mason in Neovim):\n'
    printf '     %s\n' "$_sdd_mason"
    printf '  3. Managed by lazy.nvim (nvim/lazy-lock.json):\n'
    printf '     %s\n' "$_sdd_lazy"

    if [ -n "$_sdd_notes" ]; then
        printf '\n  Notes:\n'
        printf '%s' "$_sdd_notes" | while IFS= read -r _sdd_line; do
            [ -n "$_sdd_line" ] && printf '     - %s\n' "$_sdd_line"
        done
    fi

    print_rule '-'
    printf 'Press Enter to return to selection menu...'
    IFS= read -r _sdd_pause || true
}

show_dep_help() {
    detect_term_width
    printf '\n'
    print_rule '-'
    printf '%s  Dependency Selection Help & Legend%s\n' "$C_BOLD" "$C_RESET"
    print_rule '-'
    printf '  Shortcuts:\n'
    printf '    1-14        Toggle one or more numbers (e.g. "2 3", "2,4", or "1-4")\n'
    printf '    cpp, py...  Toggle by language name or alias\n'
    printf '    d <#|name>  Inspect packages, Mason tools, and reasons (alias: ? <#>)\n'
    printf '    r           Select optional recommended baseline (core, cpp, python, rust)\n'
    printf '    a           Select all 14 categories\n'
    printf '    n           Select none (clear all selections)\n'
    printf '    c / i       Continue to Installation Summary & Confirmation\n'
    printf '    s / q       Skip dependency installation cleanly\n\n'
    printf '  Recommendation tags (always optional):\n'
    printf '    [recommended] Core CLI tools used by LazyVim, Snacks picker, Mason, clipboard\n'
    printf '    [day-1]       Languages with pre-enabled LazyVim extras (C/C++, Python, Rust)\n'
    printf '    [optional]    Lua runner uses nvim -l; external lua is not required\n\n'
    printf '  Status indicators (checked against native package DB):\n'
    printf '    installed (n/n)     Every native package in this profile is installed\n'
    printf '    partial (k/n)       Only k of n packages are installed; missing ones install\n'
    printf '    not installed (0/n) No native packages installed (notes external PATH binary)\n'
    printf '    manual only         No official distro package; manual instructions shown\n'
    printf '    not required        Not needed for Neovim <F5> runner (e.g. Lua via nvim -l)\n\n'
    printf '  Three-layer split:\n'
    printf '    1. OS package manager : compilers, runtimes, build systems, CLI utilities\n'
    printf '    2. Mason (:Mason)     : LSP servers, formatters, linters, DAP adapters\n'
    printf '    3. lazy.nvim          : Neovim plugins pinned in nvim/lazy-lock.json\n'
    print_rule '-'
    printf 'Press Enter to return to selection menu...'
    IFS= read -r _sdh_pause || true
}

# ─── Render Selection Menu (Adapts to Terminal Width) ─────────────────────
render_dep_menu() {
    _rdm_sel="$1"
    detect_term_width
    compute_selection_plan "$DISTRO_FAMILY" "$_rdm_sel"

    _rdm_sel_cnt=$(list_count "$PLAN_GROUPS")
    _rdm_will_cnt=$(list_count "$PLAN_WILL_INSTALL")
    _rdm_inst_cnt=$(list_count "$PLAN_ALREADY_INST")

    printf '\n'
    print_rule '='
    printf '%s  ladeixa/nvim - System Dependency Setup%s\n' "$C_BOLD" "$C_RESET"
    print_rule '='
    if [ "$DISTRO_FAMILY" != "unsupported" ] && [ -n "$PKG_MANAGER" ]; then
        printf '  System   : %s (%s)\n' "$DISTRO_NAME" "$PKG_MANAGER"
    else
        printf '  System   : %s (unsupported or missing package manager)\n' "$DISTRO_NAME"
    fi

    if [ "$_rdm_sel_cnt" -eq 0 ]; then
        printf '  Selected : 0 of 14 categories\n'
    elif [ "$PKG_DB_AVAILABLE" -eq 1 ]; then
        printf '  Selected : %s%d of 14 categories%s (%d pkg(s) to install, %d already installed)\n' \
            "$C_CYAN" "$_rdm_sel_cnt" "$C_RESET" "$_rdm_will_cnt" "$_rdm_inst_cnt"
    else
        printf '  Selected : %s%d of 14 categories%s (%d pkg(s) selected)\n' \
            "$C_CYAN" "$_rdm_sel_cnt" "$C_RESET" "$_rdm_will_cnt"
    fi
    printf '\n'

    if [ "$TERM_WIDTH" -ge 80 ]; then
        printf '  %s#   Sel  Category                    Tag            Status%s\n' "$C_BOLD" "$C_RESET"
        print_rule '-'
        _rdm_idx=1
        for _rdm_g in $ALL_DEP_GROUPS; do
            if list_contains "$_rdm_sel" "$_rdm_g"; then
                _rdm_mark="${C_CYAN}[x]${C_RESET}"
            else
                _rdm_mark="[ ]"
            fi
            _rdm_title=$(dep_group_title "$_rdm_g")
            _rdm_tag=$(dep_group_tag "$_rdm_g")
            compute_group_status "$DISTRO_FAMILY" "$_rdm_g"
            printf '  %2d) %s  %-26s  %-13s  %s%s%s\n' \
                "$_rdm_idx" "$_rdm_mark" "$_rdm_title" "$_rdm_tag" \
                "$ROW_STATUS_COLOR" "$ROW_STATUS_TEXT" "$C_RESET"
            _rdm_idx=$((_rdm_idx + 1))
        done
    else
        # Compact stacked layout for narrow terminals (< 80 columns)
        print_rule '-'
        _rdm_idx=1
        for _rdm_g in $ALL_DEP_GROUPS; do
            if list_contains "$_rdm_sel" "$_rdm_g"; then
                _rdm_mark="${C_CYAN}[x]${C_RESET}"
            else
                _rdm_mark="[ ]"
            fi
            _rdm_title=$(dep_group_title "$_rdm_g")
            _rdm_tag=$(dep_group_tag "$_rdm_g")
            compute_group_status "$DISTRO_FAMILY" "$_rdm_g"
            printf ' %2d) %s %s%s\n' "$_rdm_idx" "$_rdm_mark" "$_rdm_title" "${_rdm_tag:+ $_rdm_tag}"
            printf '     %s%s%s\n' "$ROW_STATUS_COLOR" "$ROW_STATUS_TEXT" "$C_RESET"
            _rdm_idx=$((_rdm_idx + 1))
        done
    fi

    print_rule '-'
    if [ "$TERM_WIDTH" -ge 80 ]; then
        printf '  Tags (optional): [recommended] LazyVim/Snacks/Mason CLI | [day-1] Pre-enabled extras\n'
        printf '  Scope: OS packages here | LSP/Format/DAP via :Mason | Plugins via lazy.nvim\n\n'
        printf '  Commands: 1-14 (or 2 3, 1-4) toggle | d <#> details | r recommended\n'
        printf '            a all | n none | c continue | h help | s/q skip\n\n'
    else
        printf '  Tags: [recommended]=core CLI, [day-1]=C++/Py/Rust\n'
        printf '  Scope: OS pkgs | :Mason=LSP/DAP | lazy.nvim=plugins\n'
        printf '  Keys: 1-14/2-4 toggle | d <#> details | r rec\n'
        printf '        a all | n none | c summary | h help | s/q skip\n\n'
    fi
}

# ─── Interactive Selection Menu Loop ──────────────────────────────────────
# Returns:
#   0 -> user chose to continue to summary (DEP_SELECTED_GROUPS populated)
#   1 -> user chose to skip / EOF
# 130 -> interrupted via Ctrl+C / SIGTERM
run_interactive_dep_menu() {
    _rim_sel="$DEP_SELECTED_GROUPS"
    _rim_interrupted=0
    trap '_rim_interrupted=1' INT TERM

    while true; do
        render_dep_menu "$_rim_sel"
        printf 'Selection> '

        if ! IFS= read -r _rim_input; then
            trap - INT TERM
            printf '\n'
            if [ "$_rim_interrupted" -eq 1 ]; then
                warn "Selection interrupted by user. No system packages were modified."
                DEP_SELECTED_GROUPS=""
                return 130
            fi
            info "Input closed (EOF); skipping dependency installation."
            DEP_SELECTED_GROUPS=""
            return 1
        fi

        if [ "$_rim_interrupted" -eq 1 ]; then
            trap - INT TERM
            printf '\n'
            warn "Selection interrupted by user. No system packages were modified."
            DEP_SELECTED_GROUPS=""
            return 130
        fi

        _rim_trimmed=$(printf '%s' "$_rim_input" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
        if [ -z "$_rim_trimmed" ]; then
            info "Enter 1-14 to toggle, 'd <#>' for details, 'r' recommended, 'c' summary, or 's' to skip."
            continue
        fi

        # Handle two-word detail command: "d <target>" or "? <target>"
        _rim_first=$(printf '%s' "$_rim_trimmed" | tr '\t' ' ' | cut -d' ' -f1)
        _rim_first_l=$(printf '%s' "$_rim_first" | tr '[:upper:]' '[:lower:]')
        case "$_rim_first_l" in
            d|detail|details|info|'?')
                _rim_rest=$(printf '%s' "$_rim_trimmed" | sed 's/^[^[:space:]]*[[:space:]]*//')
                if [ -z "$_rim_rest" ]; then
                    warn "Specify a category number or name to inspect (e.g. 'd 2' or 'd cpp')."
                    continue
                fi
                _rim_dgrp=""
                if is_pos_int "$_rim_rest"; then
                    _rim_dgrp=$(group_by_index "$_rim_rest" || true)
                else
                    _rim_dgrp=$(normalize_dep_group "$_rim_rest" || true)
                fi
                if [ -n "$_rim_dgrp" ]; then
                    show_dep_details "$_rim_dgrp"
                else
                    warn "Unknown category for details: $_rim_rest (valid: 1-14 or language name)"
                fi
                continue
                ;;
        esac

        # Normalize commas to spaces (disable globbing so '*' cannot expand filenames)
        _rim_cleaned=$(printf '%s' "$_rim_trimmed" | tr ',' ' ')
        set -f
        for _rim_tok in $_rim_cleaned; do
            _rim_ltok=$(printf '%s' "$_rim_tok" | tr '[:upper:]' '[:lower:]')
            case "$_rim_ltok" in
                a|all)
                    _rim_sel="$ALL_DEP_GROUPS"
                    ;;
                n|none)
                    _rim_sel=""
                    ;;
                r|rec|recommended)
                    _rim_sel="$RECOMMENDED_DEP_GROUPS"
                    info "Selected optional recommended baseline: core (CLI tools), cpp, python, rust (pre-enabled Day-1 LazyVim extras)."
                    ;;
                h|help)
                    set +f
                    show_dep_help
                    set -f
                    ;;
                c|continue|i|install)
                    if [ -z "$_rim_sel" ]; then
                        warn "No categories selected. Choose 1-14, 'r' for recommended, 'a' for all, or 's' to skip."
                    else
                        set +f
                        trap - INT TERM
                        DEP_SELECTED_GROUPS="$_rim_sel"
                        return 0
                    fi
                    ;;
                s|skip|q|quit)
                    set +f
                    trap - INT TERM
                    info "Skipping dependency installation."
                    DEP_SELECTED_GROUPS=""
                    return 1
                    ;;
                [0-9]*-[0-9]*)
                    _rim_lo=${_rim_ltok%-*}
                    _rim_hi=${_rim_ltok#*-}
                    if is_pos_int "$_rim_lo" && is_pos_int "$_rim_hi" && [ "$_rim_lo" -le "$_rim_hi" ] && [ "$_rim_hi" -le 14 ]; then
                        _rim_k="$_rim_lo"
                        while [ "$_rim_k" -le "$_rim_hi" ]; do
                            if _rim_grp=$(group_by_index "$_rim_k"); then
                                _rim_sel=$(list_toggle "$_rim_sel" "$_rim_grp")
                            fi
                            _rim_k=$((_rim_k + 1))
                        done
                    else
                        warn "Invalid range: $_rim_tok (valid range: 1-14, e.g. 2-4)"
                    fi
                    ;;
                [0-9]|[0-9][0-9])
                    if _rim_grp=$(group_by_index "$_rim_ltok"); then
                        _rim_sel=$(list_toggle "$_rim_sel" "$_rim_grp")
                    else
                        warn "Invalid selection number: $_rim_tok (valid range: 1-14)"
                    fi
                    ;;
                *)
                    if _rim_grp=$(normalize_dep_group "$_rim_ltok"); then
                        _rim_sel=$(list_toggle "$_rim_sel" "$_rim_grp")
                    else
                        warn "Unknown menu option: $_rim_tok (enter 'h' for help)"
                    fi
                    ;;
            esac
        done
        set +f
    done
}

# ─── Installation Summary Renderer ────────────────────────────────────────
render_install_summary() {
    _ris_priv="$1"
    _ris_needs_sudo="$2"
    detect_term_width

    _ris_grp_cnt=$(list_count "$PLAN_GROUPS")
    _ris_will_cnt=$(list_count "$PLAN_WILL_INSTALL")
    _ris_inst_cnt=$(list_count "$PLAN_ALREADY_INST")

    # Build comma-separated titles for selected groups
    _ris_titles=""
    for _ris_g in $PLAN_GROUPS; do
        _ris_t=$(dep_group_title "$_ris_g")
        _ris_titles="${_ris_titles:+$_ris_titles, }$_ris_t"
    done

    printf '\n'
    print_rule '='
    printf '%s  Installation Summary%s\n' "$C_BOLD" "$C_RESET"
    print_rule '='
    printf '  System          : %s\n' "$DISTRO_NAME"
    printf '  Package manager : %s\n' "$PKG_MANAGER"
    if [ -z "$PLAN_WILL_INSTALL" ]; then
        printf '  Privileges      : none required (no new system packages to install)\n'
    elif [ "$_ris_needs_sudo" -eq 1 ]; then
        if [ -n "$_ris_priv" ]; then
            printf '  Privileges      : sudo required (native %s prompt remains active)\n' "$PKG_MANAGER"
        else
            printf '  Privileges      : %sroot required (sudo not found in PATH)%s\n' "$C_RED" "$C_RESET"
        fi
    else
        printf '  Privileges      : running as root (native %s prompt remains active)\n' "$PKG_MANAGER"
    fi
    printf '  Selected (%d)    : %s\n\n' "$_ris_grp_cnt" "$_ris_titles"

    printf '  %s1. Already installed (%d):%s\n' "$C_GREEN" "$_ris_inst_cnt" "$C_RESET"
    if [ -n "$PLAN_ALREADY_INST" ]; then
        printf '     %s\n' "$PLAN_ALREADY_INST"
    elif [ "$PKG_DB_AVAILABLE" -ne 1 ]; then
        printf '     (native package DB unavailable; cannot distinguish pre-installed packages)\n'
    else
        printf '     (none)\n'
    fi

    printf '\n  %s2. Will be installed (%d):%s\n' "$C_CYAN" "$_ris_will_cnt" "$C_RESET"
    if [ -n "$PLAN_WILL_INSTALL" ]; then
        printf '     %s\n' "$PLAN_WILL_INSTALL"
    else
        printf '     (none - all native packages for your selection are already installed or manual-only)\n'
    fi

    printf '\n  %s3. Unavailable in official repositories:%s\n' "$C_YELLOW" "$C_RESET"
    if [ -n "$PLAN_UNAVAIL_MSGS" ]; then
        printf '%s' "$PLAN_UNAVAIL_MSGS" | while IFS= read -r _ris_line; do
            [ -n "$_ris_line" ] && printf '     - %s\n' "$_ris_line"
        done
    else
        printf '     (none)\n'
    fi

    printf '\n  %s4. Manual installation required:%s\n' "$C_YELLOW" "$C_RESET"
    if [ -n "$PLAN_MANUAL_MSGS" ]; then
        printf '%s' "$PLAN_MANUAL_MSGS" | while IFS= read -r _ris_line; do
            [ -n "$_ris_line" ] && printf '     - %s\n' "$_ris_line"
        done
    else
        printf '     (none)\n'
    fi

    printf '\n  %sManaged separately by Neovim (not installed by %s):%s\n' "$C_DIM" "$PKG_MANAGER" "$C_RESET"
    printf '%s' "$PLAN_MASON_MSGS" | while IFS= read -r _ris_line; do
        [ -n "$_ris_line" ] && printf '     Mason     - %s\n' "$_ris_line"
    done
    printf '     lazy.nvim - Neovim plugins pinned in nvim/lazy-lock.json\n'

    if [ -n "$PLAN_NOTE_MSGS" ]; then
        printf '\n  Notes:\n'
        printf '%s' "$PLAN_NOTE_MSGS" | while IFS= read -r _ris_line; do
            [ -n "$_ris_line" ] && printf '     - %s\n' "$_ris_line"
        done
    fi

    if [ -n "$PLAN_WILL_INSTALL" ]; then
        _ris_cmd=$(format_pm_command "$PKG_MANAGER" "$_ris_priv" "$PLAN_WILL_INSTALL")
        printf '\n  %sPlanned command:%s\n' "$C_BOLD" "$C_RESET"
        printf '    %s\n' "$_ris_cmd"
    fi
    print_rule '-'
}

# ─── Post-Install Command Verification ────────────────────────────────────
verify_installed_deps() {
    _vid_fam="$1"
    _vid_groups="$2"
    _vid_all_present=1

    printf '\n=== Verification of Selected Toolchains ===\n'
    _vid_checked=""
    for _vid_g in $_vid_groups; do
        _vid_cmds=$(dep_group_verify_cmds "$_vid_fam" "$_vid_g")
        for _vid_spec in $_vid_cmds; do
            if list_contains "$_vid_checked" "$_vid_spec"; then
                continue
            fi
            _vid_checked=$(list_add_unique "$_vid_checked" "$_vid_spec")
            if has_any_cmd "$_vid_spec"; then
                ok "available: $_vid_spec"
            else
                warn "not found in PATH: $_vid_spec"
                _vid_all_present=0
            fi
        done
    done

    if [ "$_vid_all_present" -eq 1 ]; then
        ok "All expected commands for selected native packages are available in PATH."
    else
        warn "Some commands were not found in PATH (check package manager output or open a new shell)."
    fi
}

# Run package manager on a vetted list of package names.
# Sets EPI_RC, EPI_INTERRUPTED, EPI_SUCCEEDED, EPI_FAILED.
execute_pkg_install() {
    _epi_priv="$1"
    _epi_pkgs="$2"

    EPI_RC=0
    EPI_INTERRUPTED=0
    EPI_SUCCEEDED=""
    EPI_FAILED=""

    trap 'EPI_INTERRUPTED=1; printf "\n"; warn "Package installation interrupted by user."' INT TERM

    # Package names in $_epi_pkgs are strictly hardcoded repository identifiers from dep_group_packages()
    # shellcheck disable=SC2086
    case "$PKG_MANAGER" in
        pacman)
            if [ -n "$_epi_priv" ]; then
                "$_epi_priv" pacman -S --needed $_epi_pkgs || EPI_RC=$?
            else
                pacman -S --needed $_epi_pkgs || EPI_RC=$?
            fi
            ;;
        apt)
            if [ -n "$_epi_priv" ]; then
                "$_epi_priv" apt-get update || EPI_RC=$?
                if [ "$EPI_RC" -eq 0 ] && [ "$EPI_INTERRUPTED" -eq 0 ]; then
                    "$_epi_priv" apt-get install $_epi_pkgs || EPI_RC=$?
                fi
            else
                apt-get update || EPI_RC=$?
                if [ "$EPI_RC" -eq 0 ] && [ "$EPI_INTERRUPTED" -eq 0 ]; then
                    apt-get install $_epi_pkgs || EPI_RC=$?
                fi
            fi
            ;;
        dnf)
            if [ -n "$_epi_priv" ]; then
                "$_epi_priv" dnf install $_epi_pkgs || EPI_RC=$?
            else
                dnf install $_epi_pkgs || EPI_RC=$?
            fi
            ;;
    esac

    trap - INT TERM

    # Refresh package DB to classify succeeded vs failed packages accurately
    load_installed_pkg_db
    if [ "$PKG_DB_AVAILABLE" -eq 1 ]; then
        for _epi_p in $_epi_pkgs; do
            if is_pkg_installed "$_epi_p"; then
                EPI_SUCCEEDED=$(list_add_unique "$EPI_SUCCEEDED" "$_epi_p")
            else
                EPI_FAILED=$(list_add_unique "$EPI_FAILED" "$_epi_p")
            fi
        done
    else
        if [ "$EPI_RC" -eq 0 ] && [ "$EPI_INTERRUPTED" -eq 0 ]; then
            EPI_SUCCEEDED="$_epi_pkgs"
        else
            EPI_FAILED="$_epi_pkgs"
        fi
    fi
}

# ─── Execute Dependency Installation Plan ─────────────────────────────────
do_install_deps() {
    detect_distro
    load_installed_pkg_db

    _did_from_menu=0
    if [ "$DEP_SELECT_ALL" -eq 1 ]; then
        DEP_SELECTED_GROUPS="$ALL_DEP_GROUPS"
    fi

    if [ -z "$DEP_SELECTED_GROUPS" ]; then
        if is_interactive; then
            _did_from_menu=1
        else
            info "Interactive terminal unavailable; skipping interactive dependency menu."
            info "Run explicitly with one of:"
            info "  ./install.sh --list-deps"
            info "  ./install.sh --install-deps --language cpp --language python"
            info "  ./install.sh --install-deps --all"
            return 0
        fi
    fi

    while true; do
        if [ "$_did_from_menu" -eq 1 ]; then
            _did_menu_rc=0
            run_interactive_dep_menu || _did_menu_rc=$?
            if [ "$_did_menu_rc" -eq 130 ]; then
                return 130
            fi
            if [ "$_did_menu_rc" -ne 0 ]; then
                return 0
            fi
        fi

        if [ -z "$DEP_SELECTED_GROUPS" ]; then
            info "No dependency categories selected."
            return 0
        fi

        # Check distribution & package manager support
        if [ "$DISTRO_FAMILY" = "unsupported" ]; then
            err "Unsupported Linux distribution for automatic package installation: $DISTRO_NAME"
            info "Supported package managers: Arch Linux (pacman), Debian/Ubuntu (apt-get), Fedora (dnf)."
            info "Run './install.sh --list-deps' or read docs/DEPENDENCIES.md for manual installation."
            return 1
        fi

        if [ -z "$PKG_MANAGER" ]; then
            case "$DISTRO_FAMILY" in
                arch)   _did_exp_pm="pacman" ;;
                debian) _did_exp_pm="apt-get" ;;
                fedora) _did_exp_pm="dnf" ;;
                *)      _did_exp_pm="package manager" ;;
            esac
            err "Detected $DISTRO_NAME ($DISTRO_FAMILY), but expected package manager '$_did_exp_pm' was not found in PATH."
            info "Install the required toolchains manually (see docs/DEPENDENCIES.md)."
            return 1
        fi

        compute_selection_plan "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
        DEP_SELECTED_GROUPS="$PLAN_GROUPS"

        # Determine privilege prefix (never invoke sudo silently)
        _did_uid=$(id -u 2>/dev/null || printf '1000')
        _did_priv=""
        _did_needs_sudo=0
        if [ "$_did_uid" -ne 0 ]; then
            _did_needs_sudo=1
            if has_cmd sudo; then
                _did_priv="sudo"
            fi
        fi

        render_install_summary "$_did_priv" "$_did_needs_sudo"

        if [ -z "$PLAN_WILL_INSTALL" ]; then
            if [ -n "$PLAN_ALREADY_INST" ]; then
                if [ "$DRY_RUN" -eq 1 ]; then
                    ok "[dry-run] All native $PKG_MANAGER packages for the selected profile(s) are already installed; no changes would be made."
                else
                    ok "All native $PKG_MANAGER packages for the selected profile(s) are already installed."
                fi
            else
                if [ "$DRY_RUN" -eq 1 ]; then
                    warn "[dry-run] No native $PKG_MANAGER packages are available for the selected profile(s)."
                else
                    warn "No native $PKG_MANAGER packages are available for the selected profile(s)."
                fi
                info "Follow the manual installation instructions listed above."
            fi

            if [ "$DRY_RUN" -eq 0 ] && [ "$_did_from_menu" -eq 1 ] && is_interactive; then
                printf '  [b] Back to edit selections   [q/Enter] Done\n'
                printf 'Action [b/Q]> '
                if IFS= read -r _did_empty_ans; then
                    case "$_did_empty_ans" in
                        b|B|back|BACK) continue ;;
                    esac
                fi
            fi
            return 0
        fi

        if [ "$DRY_RUN" -eq 1 ]; then
            ok "[dry-run] No system packages were installed."
            return 0
        fi

        if [ "$_did_needs_sudo" -eq 1 ] && [ -z "$_did_priv" ]; then
            err "Root privileges or 'sudo' are required to install system packages, but 'sudo' was not found in PATH."
            info "Run the following command manually as root:"
            printf '  %s\n' "$(format_pm_command "$PKG_MANAGER" "" "$PLAN_WILL_INSTALL")"
            return 1
        fi

        # Confirm before running privileged package manager
        if [ "$_did_from_menu" -eq 1 ] && [ "$AUTO_YES" -eq 0 ]; then
            printf '  [y] Proceed with installation   [b] Back to edit selections   [n/q] Cancel\n'
            printf 'Confirm [y/b/N]> '
            _did_sum_int=0
            trap '_did_sum_int=1' INT TERM
            if ! IFS= read -r _did_sum_ans; then
                trap - INT TERM
                printf '\n'
                if [ "$_did_sum_int" -eq 1 ]; then
                    warn "Cancelled by user (Ctrl+C). No system packages were modified."
                    return 130
                fi
                info "Dependency installation cancelled (EOF). No system packages were modified."
                return 0
            fi
            trap - INT TERM
            case "$_did_sum_ans" in
                y|Y|yes|YES|Yes) ;;
                b|B|back|BACK)
                    continue
                    ;;
                *)
                    info "Dependency installation cancelled. No system packages were modified."
                    return 0
                    ;;
            esac
        else
            if [ "$AUTO_YES" -eq 0 ] && ! [ -t 0 ]; then
                warn "Non-interactive stdin detected; refusing to invoke privileged package manager without confirmation."
                info "Run interactively, preview with --dry-run, or pass --yes to confirm the installer prompt."
                return 1
            fi
            if ! confirm "Proceed with running the package manager command above?"; then
                info "Dependency installation cancelled. No system packages were modified."
                return 0
            fi
        fi

        # Execute installation with partial-failure tracking and safe retry loop
        _did_target_pkgs="$PLAN_WILL_INSTALL"
        while true; do
            execute_pkg_install "$_did_priv" "$_did_target_pkgs"

            if [ "$EPI_INTERRUPTED" -eq 1 ]; then
                err "Package installation was interrupted before completion. No unverified tools are assumed installed."
                if [ "$PKG_DB_AVAILABLE" -eq 1 ]; then
                    info "Successfully installed : ${EPI_SUCCEEDED:-(none)}"
                    warn "Still missing          : ${EPI_FAILED:-(none)}"
                fi
                if [ -n "$EPI_FAILED" ]; then
                    info "Safe retry command     : $(format_pm_command "$PKG_MANAGER" "$_did_priv" "$EPI_FAILED")"
                fi
                verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
                return 130
            fi

            if [ "$EPI_RC" -eq 0 ]; then
                ok "Package manager '$PKG_MANAGER' completed successfully."
                if [ -n "$EPI_SUCCEEDED" ]; then
                    ok "Confirmed in package DB: $EPI_SUCCEEDED"
                fi
                if [ "$PKG_DB_AVAILABLE" -eq 1 ] && [ -n "$EPI_FAILED" ]; then
                    info "Not matched by exact name in package DB (may be satisfied by a provider): $EPI_FAILED"
                fi
                verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
                return 0
            fi

            # Partial or complete failure path
            err "Package manager '$PKG_MANAGER' exited with status $EPI_RC."
            warn "Possible causes: prompt declined, missing sudo privileges, network offline, or mirror/repo error."
            printf '\n=== Partial / Failed Installation Report ===\n'
            if [ "$PKG_DB_AVAILABLE" -eq 1 ]; then
                if [ -n "$EPI_SUCCEEDED" ]; then
                    ok "Successfully installed : $EPI_SUCCEEDED"
                else
                    info "Successfully installed : (none)"
                fi
                if [ -n "$EPI_FAILED" ]; then
                    err "Failed / still missing : $EPI_FAILED"
                else
                    ok "Failed / still missing : (none)"
                fi
            else
                warn "Native package DB unavailable to separate partial installs; checking PATH commands below."
            fi

            if [ -n "$EPI_FAILED" ]; then
                _did_retry_cmd=$(format_pm_command "$PKG_MANAGER" "$_did_priv" "$EPI_FAILED")
                info "Safe retry command (failed packages only):"
                printf '  %s\n' "$_did_retry_cmd"
            fi

            if [ "$_did_from_menu" -eq 1 ] && is_interactive && [ -n "$EPI_FAILED" ]; then
                printf '\n  [r] Retry failed packages only   [b] Back to selection menu   [q/Enter] Exit\n'
                printf 'Recovery [r/b/Q]> '
                if IFS= read -r _did_rec_ans; then
                    case "$_did_rec_ans" in
                        r|R|retry|RETRY)
                            _did_target_pkgs="$EPI_FAILED"
                            info "Retrying failed packages: $_did_target_pkgs"
                            continue
                            ;;
                        b|B|back|BACK)
                            break
                            ;;
                    esac
                fi
            fi

            verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
            return "$EPI_RC"
        done
    done
}

# ─── Offer Opt-In Dependency Menu After Config Install ────────────────────
offer_optional_dep_setup() {
    if [ "$DRY_RUN" -eq 1 ]; then
        return 0
    fi

    # Never unexpectedly install system packages under --yes or non-interactive runs
    if [ "$AUTO_YES" -eq 1 ] || ! is_interactive; then
        printf '\n=== Optional Dependency Setup ===\n'
        info "System packages are never installed automatically."
        info "To install optional language toolchains later, run:"
        info "  ./install.sh --list-deps"
        info "  ./install.sh --install-deps"
        info "  ./install.sh --install-deps --language cpp --language python"
        return 0
    fi

    printf '\n=== Optional Dependency Setup ===\n'
    info "System packages are opt-in and never installed without your confirmation."
    if confirm "Would you like to open the optional language dependency setup menu?"; then
        DEP_SELECT_ALL=0
        DEP_SELECTED_GROUPS=""
        do_install_deps || warn "Dependency setup did not complete cleanly; your Neovim config installation remains intact."
    else
        info "Skipped optional dependency setup. You can run './install.sh --install-deps' anytime."
    fi
}

# ─── Backup & Path Helpers ────────────────────────────────────────────────
make_backup_path() {
    _ts=$(date +%Y%m%d-%H%M%S)
    _base="${TARGET_DIR}.backup-${_ts}"
    _candidate="$_base"
    _n=1
    while [ -e "$_candidate" ] || [ -L "$_candidate" ]; do
        _candidate="${_base}-${_n}"
        _n=$((_n + 1))
    done
    printf '%s' "$_candidate"
}

find_latest_backup() {
    _parent=$(dirname -- "$TARGET_DIR")
    _base=$(basename -- "$TARGET_DIR")
    _latest=""
    for _entry in "$_parent/${_base}.backup-"*; do
        if [ -d "$_entry" ]; then
            _latest="$_entry"
        fi
    done
    printf '%s' "$_latest"
}

is_same_dir() {
    if [ ! -d "$1" ] || [ ! -d "$2" ]; then
        return 1
    fi
    _p1=$(CDPATH='' cd -- "$1" && pwd -P)
    _p2=$(CDPATH='' cd -- "$2" && pwd -P)
    [ "$_p1" = "$_p2" ]
}

# ─── Configuration Operations ─────────────────────────────────────────────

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

    _target_parent=$(dirname -- "$TARGET_DIR")

    if [ -e "$TARGET_DIR" ] || [ -L "$TARGET_DIR" ]; then
        if [ -f "$TARGET_DIR/colors/end4-material.lua" ]; then
            info "Existing installation of this configuration detected at: $TARGET_DIR"
            _action_label="Update existing configuration at $TARGET_DIR (a timestamped backup will be created first)?"
        else
            warn "Existing Neovim configuration detected at: $TARGET_DIR"
            _action_label="Back up and replace existing configuration at $TARGET_DIR?"
        fi

        if ! confirm "$_action_label"; then
            info "Installation cancelled. Existing configuration was not modified."
            exit 0
        fi

        _backup_path=$(make_backup_path)
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] Would back up: $TARGET_DIR -> $_backup_path"
            info "[dry-run] Would remove old target and copy: $SOURCE_DIR -> $TARGET_DIR"
            ok "[dry-run] No changes were made."
            return 0
        fi

        info "Creating backup at: $_backup_path"
        cp -a "$TARGET_DIR" "$_backup_path"
        ok "Backup created: $_backup_path"

        rm -rf "$TARGET_DIR"
    else
        if [ "$MODE" = "update" ]; then
            info "No existing configuration at $TARGET_DIR; performing fresh installation."
        fi
        if [ "$DRY_RUN" -eq 1 ]; then
            info "[dry-run] Would create directory: $_target_parent"
            info "[dry-run] Would copy: $SOURCE_DIR -> $TARGET_DIR"
            ok "[dry-run] No changes were made."
            return 0
        fi
    fi

    mkdir -p "$_target_parent"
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

    offer_optional_dep_setup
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
    _latest=$(find_latest_backup)
    if [ -n "$_latest" ]; then
        info "To restore your previous configuration, run: ./install.sh --rollback"
    fi
}

do_rollback() {
    _src="$ROLLBACK_SRC"
    if [ -z "$_src" ]; then
        _src=$(find_latest_backup)
    fi

    if [ -z "$_src" ] || [ ! -d "$_src" ]; then
        err "No backup directory found to restore (looked for ${TARGET_DIR}.backup-*)."
        exit 1
    fi

    if is_same_dir "$_src" "$TARGET_DIR"; then
        err "Rollback source and target are the same directory ($TARGET_DIR). Aborting."
        exit 1
    fi

    info "Selected backup: $_src"
    if ! confirm "Restore $_src -> $TARGET_DIR?"; then
        info "Rollback cancelled."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would replace $TARGET_DIR with copy of $_src (backup directory preserved)."
        ok "[dry-run] No changes were made."
        return 0
    fi

    mkdir -p "$(dirname -- "$TARGET_DIR")"
    rm -rf "$TARGET_DIR"
    cp -a "$_src" "$TARGET_DIR"
    ok "Restored $TARGET_DIR from $_src"
    info "Backup preserved at: $_src"
}

# ─── Argument Parsing ─────────────────────────────────────────────────────
parse_language_arg() {
    _pla_arg="$1"
    _pla_old_ifs=$IFS
    set -f
    IFS=','
    for _pla_part in $_pla_arg; do
        IFS=$_pla_old_ifs
        set +f
        if [ -z "$_pla_part" ]; then
            set -f
            IFS=','
            continue
        fi
        if _pla_norm=$(normalize_dep_group "$_pla_part"); then
            DEP_SELECTED_GROUPS=$(list_add_unique "$DEP_SELECTED_GROUPS" "$_pla_norm")
        else
            err "Unknown language/dependency profile: $_pla_part"
            info "Valid profiles: $ALL_DEP_GROUPS"
            exit 1
        fi
        set -f
        IFS=','
    done
    IFS=$_pla_old_ifs
    set +f
}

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
        --list-deps)
            MODE="list-deps"
            shift
            ;;
        --install-deps)
            MODE="install-deps"
            shift
            ;;
        --all)
            DEP_SELECT_ALL=1
            shift
            ;;
        --language)
            if [ "$#" -lt 2 ]; then
                err "--language requires a language profile name (e.g. --language cpp)"
                exit 1
            fi
            parse_language_arg "$2"
            shift 2
            ;;
        --language=*)
            _val=${1#--language=}
            if [ -z "$_val" ]; then
                err "--language= requires a language profile name"
                exit 1
            fi
            parse_language_arg "$_val"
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
        --no-color)
            NO_COLOR_FLAG=1
            shift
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

init_colors

# Guard: --all and --language are only valid with --install-deps (never silently install packages)
if [ "$MODE" != "install-deps" ] && { [ "$DEP_SELECT_ALL" -eq 1 ] || [ -n "$DEP_SELECTED_GROUPS" ]; }; then
    err "--all and --language can only be used together with --install-deps."
    info "Example: ./install.sh --install-deps --language cpp"
    exit 1
fi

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
    list-deps)      do_list_deps ;;
    install-deps)   do_install_deps ;;
esac
