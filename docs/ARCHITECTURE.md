# Architecture Overview

## Design Principles

1. **LazyVim as the maintained foundation**: Official LazyVim extras (`lazyvim.json`) own upstream LSP, Treesitter, and DAP plumbing. Personal overrides in `lua/plugins/` only merge `opts` or `keys` — never replacing upstream `config()` functions.
2. **Non-deprecated Neovim 0.11–0.13+ APIs only**: Uses `vim.fn.jobstart(cmd, { term = true })`, `vim.system()`, `vim.uv`, `vim.fs`, and `vim.json.decode()`. Zero uses of deprecated `termopen()`, `vim.loop`, or legacy `lspconfig.<server>.setup()`.
3. **Zero global mutable state**: Runner window, buffer, and job state live strictly inside `lua/config/runner.lua` module locals (no `vim.g.*` globals).
4. **Pure Lua for manifest/root parsing**: Zero synchronous shell-outs (`grep`/`awk`/`sed`) for reading `Makefile`, `CMakeLists.txt`, `Cargo.toml`, or `package.json`.
5. **Single source of truth for builds**: Both `runner.lua` and `debugging.lua` consume `config.build` so project detection, compiler lookup, ambiguity checks, and cache paths never diverge.

---

## Directory Layout

```text
nvim/
├── init.lua                        # Entry point -> require("config.lazy")
├── lazyvim.json                    # Official LazyVim extras declaration
├── lazy-lock.json                  # Reproducible plugin commit lockfile
├── stylua.toml                     # Lua formatting rules (4 spaces, 120 cols)
├── colors/
│   └── end4-material.lua           # Native Neovim colorscheme entry point for End4Dots Material You
└── lua/
    ├── config/
    │   ├── lazy.lua                # lazy.nvim bootstrap + performance rtp disables
    │   ├── options.lua             # Global options (4-space indent, BasedPyright/Ruff selection, guicursor)
    │   ├── autocmds.lua            # Guarded relativenumber toggle, C/C++ 4-space indent, Material You watcher
    │   ├── keymaps.lua             # Consolidated personal keymaps layered cleanly on LazyVim
    │   ├── quotes.lua              # Dashboard quotes (920 curated developer/Linux/Neovim jokes)
    │   ├── material_you.lua        # End4Dots Material You parser, contrast mapper, and libuv live watcher
    │   ├── build.lua               # Project detection, manifest parsing, async vim.system() builds
    │   ├── languages.lua           # Declarative per-language execution strategy table (13+ languages)
    │   └── runner.lua              # Async PTY terminal & process lifecycle manager
    └── plugins/
        ├── colorscheme.lua         # Active `end4-material` default + passive lazy `catppuccin-mocha` fallback
        ├── dashboard.lua           # Snacks dashboard header + startup quote
        ├── ui.lua                  # Bufferline ordinal numbers + which-key groups
        ├── lsp.lua                 # Thin LSP overrides (BasedPyright mode + Mason ruff)
        ├── conform.lua             # Python formatter override (ruff_format)
        ├── debugging.lua           # Thin DAP extension over dap.core (async C/C++/Rust auto-build)
        └── vim-highlighter.lua     # Persistent multi-word highlighting (preserved)
```

---

## Key Modules Explained

### `lua/config/build.lua`
Shared project-resolution and asynchronous compilation layer:
- **Git-bounded root detection** (`find_project_root`): Walks upward only up to the enclosing `.git` root; outside Git repositories, inspects **only** the file's directory so unrelated parent directories are never mistaken for build roots.
- **Ambiguity detection**: Explicitly reports `{ kind = "ambiguous", options = ... }` when both `Makefile` and `CMakeLists.txt` (excluding in-source CMake builds with `CMakeCache.txt`), or both `pom.xml` and `build.gradle*`, coexist in the same root.
- **Compiler & runtime resolution**: Supports GCC & Clang (`$CC`/`gcc`/`clang`/`cc`, `$CXX`/`g++`/`clang++`/`c++`), active/project Python virtualenvs (`$VIRTUAL_ENV`, `.venv`, `venv`), Cargo workspaces (`Cargo.toml` `[workspace]` + `[package]`), and Node lockfile package managers (`pnpm`, `yarn`, `bun`, `npm`).
- **Direct `argv` process execution (zero `sh -c`)**: Every build, compile, and run command is passed as an explicit argument array to `vim.fn.jobstart(argv, { term = true })` or `vim.system(argv)`. Multi-step workflows (`make` -> `make run`, `cmake` -> `cmake --build` -> binary, `gcc`/`g++`/`rustc`/`kotlinc` -> run) are chained natively in `runner.lua` with zero shell command-string construction, making execution independent of Bash, Fish, Zsh, and path quoting.
- **Artifact hygiene**: Scratch single-file executables are placed under `stdpath("cache")/nvim-runner/bin/` and unlinked before each compile so stale binaries can never run after a failed build.
- **Asynchronous builds** (`run_steps_async`): Runs multi-step builds (`cmake` configure -> build, `make`, `cargo build --message-format=json`, `gcc`/`g++`/`rustc`) via `vim.system()` without freezing the UI, feeding full diagnostics to the quickfix list on error.

### `lua/config/languages.lua`
Declarative table `M.strategies[filetype] = function(ctx) -> plan`.
- Adding a new language requires adding a single self-contained entry to `M.strategies` with zero changes to `runner.lua`, `keymaps.lua`, or `build.lua`.
- Each strategy returns either `{ ok = true, cmd, cwd, label }`, `{ ok = false, err }`, or `{ ok = false, ambiguous = true, options, message }`.

### `lua/config/runner.lua`
Process and terminal split lifecycle manager:
- Saves modified buffers via `ensure_saved()` before running; refuses unnamed or unsaveable readonly buffers with a clear message.
- Reuses a single bottom split (`botright 12split`), stops any active job via `jobstop()`, wipes the previous scratch terminal buffer (`force = true`, closing the PTY master fd so child process groups receive `SIGHUP` with zero orphan processes), and starts the new command directly with `vim.fn.jobstart(cmd, { term = true, cwd = cwd })`.
- Displays live job status and exit code in the runner split's `winbar` and returns focus deterministically to the source window.

### `lua/plugins/debugging.lua`
Thin extension on top of `lazyvim.plugins.extras.dap.core`:
- Uses `opts = function(_, opts)` so LazyVim's `dap.core` `config()`, signs, virtual text, `.vscode/launch.json` JSONC support, and `<leader>d*` keymaps remain intact and upgrade cleanly.
- Separate `dap.configurations.c`, `dap.configurations.cpp`, and `dap.configurations.rust` using `coroutine.create` + `build.run_steps_async` + `dap.ABORT`.
- No cross-session executable caching; every launch saves modified buffers and performs an incremental async build.
