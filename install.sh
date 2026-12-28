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
ROLLBACK_SRC=""

# Dependency-installer CLI state
DEP_SELECT_ALL=0
DEP_SELECTED_GROUPS=""

# Ordered canonical dependency group IDs
ALL_DEP_GROUPS="core cpp python rust go javascript typescript java csharp kotlin php ruby lua shell"

# Detected distribution / package manager state (populated by detect_distro)
DISTRO_ID=""
DISTRO_LIKE=""
DISTRO_NAME="Unknown"
DISTRO_FAMILY="unsupported"
PKG_MANAGER=""

# ─── Helpers ──────────────────────────────────────────────────────────────
info()  { printf '[info] %s\n' "$1"; }
ok()    { printf '[ ok ] %s\n' "$1"; }
warn()  { printf '[warn] %s\n' "$1" >&2; }
err()   { printf '[err ] %s\n' "$1" >&2; }

has_cmd() {
    command -v "$1" >/dev/null 2>&1
}

is_interactive() {
    [ -t 0 ] && [ -t 1 ]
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
    _prompt="$1"
    if [ "$AUTO_YES" -eq 1 ]; then
        info "$_prompt -> auto-confirmed (--yes)"
        return 0
    fi
    if [ "$DRY_RUN" -eq 1 ]; then
        info "[dry-run] Would prompt: $_prompt"
        return 0
    fi
    printf '%s [y/N]: ' "$_prompt"
    if ! IFS= read -r _answer; then
        printf '\n'
        return 1
    fi
    case "$_answer" in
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
        err "neovim (nvim >= 0.11.2) — NOT FOUND"
        _missing_req=1
    fi

    if has_cmd git; then
        ok "git ($(git --version 2>/dev/null | head -n 1))"
    else
        err "git — NOT FOUND (required by lazy.nvim)"
        _missing_req=1
    fi

    if has_cmd cc || has_cmd gcc || has_cmd clang; then
        ok "C compiler (available for Treesitter parser builds)"
    else
        warn "C compiler (gcc/clang/cc) — NOT FOUND (recommended for nvim-treesitter)"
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
        info "End4Dots palette not found ($_m3_file) — Neovim will fall back cleanly to Catppuccin Mocha"
    fi
    printf '\n'

    return "$_missing_req"
}

# Check pipe-separated alternative command names (e.g. "fd|fdfind")
has_any_cmd() {
    _alts="$1"
    _old_ifs=$IFS
    IFS='|'
    for _c in $_alts; do
        if has_cmd "$_c"; then
            IFS=$_old_ifs
            return 0
        fi
    done
    IFS=$_old_ifs
    return 1
}

# ─── Distribution & Package Manager Detection ─────────────────────────────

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
# Never guesses or includes unavailable packages; unavailable tools are reported
# separately by dep_group_unavailable().
dep_group_packages() {
    _fam="$1"
    _grp="$2"
    case "$_fam:$_grp" in
        # Core tools (fzf excluded intentionally: LazyVim uses snacks.picker)
        arch:core)        printf 'git ripgrep fd curl unzip wl-clipboard xclip' ;;
        debian:core)      printf 'git ripgrep fd-find curl unzip wl-clipboard xclip' ;;
        fedora:core)      printf 'git ripgrep fd-find curl unzip wl-clipboard xclip' ;;

        # C / C++ (clangd & codelldb are Mason-managed; gdb is not used by DAP)
        arch:cpp)         printf 'gcc clang make cmake ninja' ;;
        debian:cpp)       printf 'gcc g++ clang make cmake ninja-build' ;;
        fedora:cpp)       printf 'gcc gcc-c++ clang make cmake ninja-build' ;;

        # Python (basedpyright, ruff, debugpy are Mason-managed)
        arch:python)      printf 'python python-pip' ;;
        debian:python)    printf 'python3 python3-pip python3-venv' ;;
        fedora:python)    printf 'python3 python3-pip' ;;

        # Rust (rust-analyzer & codelldb are Mason-managed)
        arch:rust)        printf 'rust rust-src' ;;
        debian:rust)      printf 'rustc cargo rustfmt rust-clippy rust-src' ;;
        fedora:rust)      printf 'rust cargo rustfmt clippy rust-src' ;;

        # Go
        arch:go)          printf 'go' ;;
        debian:go)        printf 'golang-go' ;;
        fedora:go)        printf 'golang' ;;

        # JavaScript
        arch:javascript)   printf 'nodejs npm' ;;
        debian:javascript) printf 'nodejs npm' ;;
        fedora:javascript) printf 'nodejs npm' ;;

        # TypeScript (tsx is distributed via npm, not native distro repos)
        arch:typescript)   printf 'nodejs npm' ;;
        debian:typescript) printf 'nodejs npm' ;;
        fedora:typescript) printf 'nodejs npm' ;;

        # Java (gradle retired from Fedora official repos)
        arch:java)        printf 'jdk-openjdk maven gradle' ;;
        debian:java)      printf 'default-jdk maven gradle' ;;
        fedora:java)      printf 'java-latest-openjdk-devel maven' ;;

        # C# (.NET SDK not in default Debian/Ubuntu standard repos without Microsoft feed)
        arch:csharp)      printf 'dotnet-sdk' ;;
        debian:csharp)    printf '' ;;
        fedora:csharp)    printf 'dotnet-sdk-8.0' ;;

        # Kotlin (kotlin & gradle not in Fedora official DNF repos)
        arch:kotlin)      printf 'kotlin jdk-openjdk gradle' ;;
        debian:kotlin)    printf 'kotlin default-jdk gradle' ;;
        fedora:kotlin)    printf 'java-latest-openjdk-devel' ;;

        # PHP
        arch:php)         printf 'php composer' ;;
        debian:php)       printf 'php-cli composer' ;;
        fedora:php)       printf 'php-cli composer' ;;

        # Ruby
        arch:ruby)        printf 'ruby ruby-bundler' ;;
        debian:ruby)      printf 'ruby bundler' ;;
        fedora:ruby)      printf 'ruby rubygem-bundler' ;;

        # Lua (optional: runner uses nvim -l; lua_ls & stylua are Mason-managed)
        arch:lua)         printf 'lua' ;;
        debian:lua)       printf 'lua5.4' ;;
        fedora:lua)       printf 'lua' ;;

        # Shell (shfmt is Mason-managed via LazyVim)
        arch:shell)       printf 'bash fish shellcheck' ;;
        debian:shell)     printf 'bash fish shellcheck' ;;
        fedora:shell)     printf 'bash fish ShellCheck' ;;

        *)                printf '' ;;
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

# Print explicit unavailability notices + manual installation hints (no silent substitution).
dep_group_unavailable() {
    _fam="$1"
    _grp="$2"
    _fam_label=$(distro_family_label "$_fam")
    case "$_fam:$_grp" in
        *:typescript)
            printf "tsx: not packaged in official %s repos. Manual hint: install Node.js 22.6+ (native TS) or run 'npm install -g tsx' (or install bun/deno).\n" "$_fam_label"
            ;;
        fedora:java)
            printf "gradle: retired from official Fedora DNF repos. Manual hint: use your project's './gradlew' wrapper or install from https://gradle.org/install/ (or SDKMAN!).\n"
            ;;
        debian:csharp)
            printf "dotnet-sdk: not available in default Debian/Ubuntu standard repos without Microsoft's apt feed. Manual hint: see https://learn.microsoft.com/dotnet/core/install/linux\n"
            ;;
        fedora:kotlin)
            printf "kotlin, gradle: not packaged in official Fedora DNF repos. Manual hint: install via https://kotlinlang.org/docs/command-line.html and https://gradle.org/install/ (or SDKMAN!).\n"
            ;;
    esac
}

# Informational notes clarifying Mason / Neovim overlap.
dep_group_notes() {
    _fam="$1"
    _grp="$2"
    case "$_grp" in
        core)
            if [ "$_fam" = "debian" ]; then
                printf "Note: Debian/Ubuntu 'fd-find' installs the binary as 'fdfind'.\n"
            fi
            printf "Note: 'fzf' is not installed because LazyVim uses snacks.picker by default.\n"
            ;;
        cpp)
            printf "Note: 'clangd' (LSP) and 'codelldb' (DAP) are installed automatically by Mason; 'gdb' is not required.\n"
            ;;
        python)
            printf "Note: 'basedpyright', 'ruff', and 'debugpy' are installed automatically by Mason.\n"
            ;;
        rust)
            printf "Note: 'rust-analyzer' and 'codelldb' are installed automatically by Mason.\n"
            ;;
        lua)
            printf "Note: <F5> runs Lua via 'nvim -l' (no system Lua required); 'lua-language-server' and 'stylua' are Mason-managed.\n"
            ;;
        shell)
            printf "Note: 'shfmt' is already installed automatically by Mason.\n"
            ;;
    esac
}

# Commands verified after installing a group (space-separated; pipe means alternatives).
dep_group_verify_cmds() {
    _fam="$1"
    _grp="$2"
    case "$_fam:$_grp" in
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

# Helper: test if space-delimited list $1 contains word $2
list_contains() {
    case " $1 " in
        *" $2 "*) return 0 ;;
        *) return 1 ;;
    esac
}

# Helper: toggle word $2 in space-delimited list $1, printing updated list
list_toggle() {
    _list="$1"
    _item="$2"
    if list_contains "$_list" "$_item"; then
        _out=""
        for _w in $_list; do
            if [ "$_w" != "$_item" ]; then
                _out="${_out:+$_out }$_w"
            fi
        done
        printf '%s' "$_out"
    else
        printf '%s' "${_list:+$_list }$_item"
    fi
}

# Helper: append word $2 to list $1 only if not already present
list_add_unique() {
    _list="$1"
    _item="$2"
    if list_contains "$_list" "$_item"; then
        printf '%s' "$_list"
    else
        printf '%s' "${_list:+$_list }$_item"
    fi
}

# Helper: map menu index (1-14) to canonical group ID
group_by_index() {
    _target_idx="$1"
    _i=1
    for _g in $ALL_DEP_GROUPS; do
        if [ "$_i" -eq "$_target_idx" ]; then
            printf '%s' "$_g"
            return 0
        fi
        _i=$((_i + 1))
    done
    return 1
}

# ─── List Dependency Profiles (--list-deps) ───────────────────────────────
do_list_deps() {
    detect_distro
    printf '\n=== ladeixa/nvim — System Dependency Profiles ===\n'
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
        _sum=$(dep_group_summary "$_g")
        printf '%-12s %s\n' "$_g" "$_title — $_sum"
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

# ─── Interactive Selection Menu ───────────────────────────────────────────
run_interactive_dep_menu() {
    _sel="$DEP_SELECTED_GROUPS"

    while true; do
        printf '\n============================================================\n'
        printf '  ladeixa/nvim — Dependency Setup\n'
        printf '============================================================\n'
        if [ "$DISTRO_FAMILY" != "unsupported" ] && [ -n "$PKG_MANAGER" ]; then
            printf 'Detected system: %s (%s)\n\n' "$DISTRO_NAME" "$PKG_MANAGER"
        else
            printf 'Detected system: %s (unsupported or missing package manager)\n\n' "$DISTRO_NAME"
        fi
        printf 'Select the language toolchains you want to install:\n\n'

        _idx=1
        for _g in $ALL_DEP_GROUPS; do
            if list_contains "$_sel" "$_g"; then
                _mark="x"
            else
                _mark=" "
            fi
            _title=$(dep_group_title "$_g")
            _sum=$(dep_group_summary "$_g")
            printf '  %2d) [%s] %-26s %s\n' "$_idx" "$_mark" "$_title" "$_sum"
            _idx=$((_idx + 1))
        done

        printf '\nActions:\n'
        printf '  1-14   Toggle one or more numbers (e.g. "2 3 4" or "2,3,4")\n'
        printf '  a      Select all\n'
        printf '  n      Select none\n'
        printf '  i      Install selected\n'
        printf '  s / q  Skip dependency installation\n\n'
        printf 'Selection: '

        if ! IFS= read -r _input; then
            printf '\n'
            info "Input closed; skipping dependency installation."
            DEP_SELECTED_GROUPS=""
            return 1
        fi

        # Normalize commas to spaces (disable globbing so '*' cannot expand filenames)
        _cleaned=$(printf '%s' "$_input" | tr ',' ' ')
        _action_done=0
        _bad_token=0

        set -f
        for _tok in $_cleaned; do
            _ltok=$(printf '%s' "$_tok" | tr '[:upper:]' '[:lower:]')
            case "$_ltok" in
                a|all)
                    _sel="$ALL_DEP_GROUPS"
                    ;;
                n|none)
                    _sel=""
                    ;;
                i|install)
                    if [ -z "$_sel" ]; then
                        warn "No categories selected. Choose 1-14, 'a' for all, or 's' to skip."
                    else
                        set +f
                        DEP_SELECTED_GROUPS="$_sel"
                        return 0
                    fi
                    _action_done=1
                    ;;
                s|skip|q|quit)
                    set +f
                    info "Skipping dependency installation."
                    DEP_SELECTED_GROUPS=""
                    return 1
                    ;;
                [0-9]|[0-9][0-9])
                    if _grp=$(group_by_index "$_ltok"); then
                        _sel=$(list_toggle "$_sel" "$_grp")
                    else
                        warn "Invalid selection number: $_tok (valid range: 1-14)"
                        _bad_token=1
                    fi
                    ;;
                *)
                    if _grp=$(normalize_dep_group "$_ltok"); then
                        _sel=$(list_toggle "$_sel" "$_grp")
                    else
                        warn "Unknown menu option: $_tok"
                        _bad_token=1
                    fi
                    ;;
            esac
        done
        set +f

        if [ "$_action_done" -eq 0 ] && [ "$_bad_token" -eq 0 ] && [ -z "$_cleaned" ]; then
            info "Enter 1-14 to toggle, 'a' (all), 'n' (none), 'i' (install), or 's' (skip)."
        fi
    done
}

# ─── Post-Install Command Verification ────────────────────────────────────
verify_installed_deps() {
    _fam="$1"
    _groups="$2"
    _all_present=1

    printf '\n=== Verification of Selected Toolchains ===\n'
    _checked_cmds=""
    for _g in $_groups; do
        _cmds=$(dep_group_verify_cmds "$_fam" "$_g")
        for _spec in $_cmds; do
            if list_contains "$_checked_cmds" "$_spec"; then
                continue
            fi
            _checked_cmds=$(list_add_unique "$_checked_cmds" "$_spec")
            if has_any_cmd "$_spec"; then
                ok "available: $_spec"
            else
                warn "not found in PATH: $_spec"
                _all_present=0
            fi
        done
    done

    if [ "$_all_present" -eq 1 ]; then
        ok "All expected commands for selected native packages are available in PATH."
    else
        warn "Some commands were not found in PATH (check package manager output or open a new shell)."
    fi
}

# ─── Execute Dependency Installation Plan ─────────────────────────────────
do_install_deps() {
    detect_distro

    if [ "$DEP_SELECT_ALL" -eq 1 ]; then
        DEP_SELECTED_GROUPS="$ALL_DEP_GROUPS"
    fi

    # If no explicit selection was passed via CLI flags, use interactive menu when TTY exists
    if [ -z "$DEP_SELECTED_GROUPS" ]; then
        if is_interactive; then
            if ! run_interactive_dep_menu; then
                return 0
            fi
        else
            info "Interactive terminal unavailable; skipping interactive dependency menu."
            info "Run explicitly with one of:"
            info "  ./install.sh --list-deps"
            info "  ./install.sh --install-deps --language cpp --language python"
            info "  ./install.sh --install-deps --all"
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
            arch)   _expected_pm="pacman" ;;
            debian) _expected_pm="apt-get" ;;
            fedora) _expected_pm="dnf" ;;
            *)      _expected_pm="package manager" ;;
        esac
        err "Detected $DISTRO_NAME ($DISTRO_FAMILY), but expected package manager '$_expected_pm' was not found in PATH."
        info "Install the required toolchains manually (see docs/DEPENDENCIES.md)."
        return 1
    fi

    # Build deduplicated package list in canonical group order and collect notices
    _ordered_groups=""
    for _g in $ALL_DEP_GROUPS; do
        if list_contains "$DEP_SELECTED_GROUPS" "$_g"; then
            _ordered_groups="${_ordered_groups:+$_ordered_groups }$_g"
        fi
    done
    DEP_SELECTED_GROUPS="$_ordered_groups"

    _pkg_list=""
    _unavail_msgs=""
    _note_msgs=""

    for _g in $DEP_SELECTED_GROUPS; do
        _g_pkgs=$(dep_group_packages "$DISTRO_FAMILY" "$_g")
        for _p in $_g_pkgs; do
            _pkg_list=$(list_add_unique "$_pkg_list" "$_p")
        done

        _u=$(dep_group_unavailable "$DISTRO_FAMILY" "$_g")
        if [ -n "$_u" ]; then
            _unavail_msgs="${_unavail_msgs}${_u}
"
        fi

        _n=$(dep_group_notes "$DISTRO_FAMILY" "$_g")
        if [ -n "$_n" ]; then
            _note_msgs="${_note_msgs}${_n}
"
        fi
    done

    printf '\n=== Dependency Installation Plan ===\n'
    info "System          : $DISTRO_NAME ($PKG_MANAGER)"
    info "Selected groups : $DEP_SELECTED_GROUPS"

    if [ -n "$_unavail_msgs" ]; then
        printf '\n=== Unavailable in Official %s Repositories ===\n' "$DISTRO_FAMILY"
        printf '%s' "$_unavail_msgs" | while IFS= read -r _line; do
            [ -n "$_line" ] && warn "$_line"
        done
    fi

    if [ -n "$_note_msgs" ]; then
        printf '\n=== Notes (Mason & Tooling Scope) ===\n'
        printf '%s' "$_note_msgs" | while IFS= read -r _line; do
            [ -n "$_line" ] && info "$_line"
        done
    fi

    if [ -z "$_pkg_list" ]; then
        warn "No native $PKG_MANAGER packages are available for the selected profile(s)."
        info "Follow the manual installation hints shown above."
        return 0
    fi

    # Determine privilege prefix (never invoke sudo silently)
    _uid=$(id -u 2>/dev/null || printf '1000')
    _priv=""
    _needs_sudo=0
    if [ "$_uid" -ne 0 ]; then
        _needs_sudo=1
        if has_cmd sudo; then
            _priv="sudo"
        else
            _priv=""
        fi
    fi

    # Build human-readable command summary (word-split safely over vetted package tokens)
    case "$PKG_MANAGER" in
        pacman)
            _cmd_display="${_priv:+$_priv }pacman -S --needed $_pkg_list"
            ;;
        apt)
            _cmd_display="${_priv:+$_priv }apt-get update && ${_priv:+$_priv }apt-get install $_pkg_list"
            ;;
        dnf)
            _cmd_display="${_priv:+$_priv }dnf install $_pkg_list"
            ;;
    esac

    printf '\nPackages to install (%s):\n  %s\n\n' "$PKG_MANAGER" "$_pkg_list"
    info "Planned command: $_cmd_display"

    if [ "$DRY_RUN" -eq 1 ]; then
        ok "[dry-run] No system packages were installed."
        return 0
    fi

    if [ "$_needs_sudo" -eq 1 ] && [ -z "$_priv" ]; then
        err "Root privileges or 'sudo' are required to install system packages, but 'sudo' was not found in PATH."
        info "Run the following command manually as root:"
        case "$PKG_MANAGER" in
            pacman) printf '  pacman -S --needed %s\n' "$_pkg_list" ;;
            apt)    printf '  apt-get update && apt-get install %s\n' "$_pkg_list" ;;
            dnf)    printf '  dnf install %s\n' "$_pkg_list" ;;
        esac
        return 1
    fi

    if [ "$_needs_sudo" -eq 1 ]; then
        info "Administrator privileges (sudo) will be requested, and $PKG_MANAGER will display its own confirmation prompt."
    else
        info "$PKG_MANAGER will display its own confirmation prompt."
    fi

    if [ "$AUTO_YES" -eq 0 ] && ! [ -t 0 ]; then
        warn "Non-interactive stdin detected; refusing to invoke privileged package manager without confirmation."
        info "Run interactively, preview with --dry-run, or pass --yes to confirm the installer prompt."
        return 1
    fi

    if ! confirm "Proceed with running the package manager command above?"; then
        info "Dependency installation cancelled. No system packages were modified."
        return 0
    fi

    # Trap interruptions so Ctrl-C reports cleanly instead of claiming success
    _interrupted=0
    trap '_interrupted=1; printf "\n"; warn "Package installation interrupted by user."' INT TERM

    _pm_rc=0
    # Package names in $_pkg_list are strictly hardcoded repository identifiers from dep_group_packages()
    # shellcheck disable=SC2086
    case "$PKG_MANAGER" in
        pacman)
            if [ -n "$_priv" ]; then
                "$_priv" pacman -S --needed $_pkg_list || _pm_rc=$?
            else
                pacman -S --needed $_pkg_list || _pm_rc=$?
            fi
            ;;
        apt)
            if [ -n "$_priv" ]; then
                "$_priv" apt-get update || _pm_rc=$?
                if [ "$_pm_rc" -eq 0 ] && [ "$_interrupted" -eq 0 ]; then
                    "$_priv" apt-get install $_pkg_list || _pm_rc=$?
                fi
            else
                apt-get update || _pm_rc=$?
                if [ "$_pm_rc" -eq 0 ] && [ "$_interrupted" -eq 0 ]; then
                    apt-get install $_pkg_list || _pm_rc=$?
                fi
            fi
            ;;
        dnf)
            if [ -n "$_priv" ]; then
                "$_priv" dnf install $_pkg_list || _pm_rc=$?
            else
                dnf install $_pkg_list || _pm_rc=$?
            fi
            ;;
    esac

    trap - INT TERM

    if [ "$_interrupted" -eq 1 ]; then
        err "Package installation was interrupted before completion. No tools are assumed installed."
        verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
        return 130
    fi

    if [ "$_pm_rc" -ne 0 ]; then
        err "Package manager '$PKG_MANAGER' exited with status $_pm_rc."
        warn "Possible causes: prompt declined, missing sudo privileges, network offline, or unavailable package in mirrors."
        verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
        return "$_pm_rc"
    fi

    ok "Package manager '$PKG_MANAGER' completed successfully."
    verify_installed_deps "$DISTRO_FAMILY" "$DEP_SELECTED_GROUPS"
    return 0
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
    _arg="$1"
    _old_ifs=$IFS
    set -f
    IFS=','
    for _part in $_arg; do
        IFS=$_old_ifs
        set +f
        if [ -z "$_part" ]; then
            set -f
            IFS=','
            continue
        fi
        if _norm=$(normalize_dep_group "$_part"); then
            DEP_SELECTED_GROUPS=$(list_add_unique "$DEP_SELECTED_GROUPS" "$_norm")
        else
            err "Unknown language/dependency profile: $_part"
            info "Valid profiles: $ALL_DEP_GROUPS"
            exit 1
        fi
        set -f
        IFS=','
    done
    IFS=$_old_ifs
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
