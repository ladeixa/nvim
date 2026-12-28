# Shell Compatibility (Bash, Fish, Zsh)

This configuration is designed to behave identically whether Neovim is launched from **Fish** (your primary interactive shell), **Bash**, or **Zsh** — without modifying your login shell, shell dotfiles, or `vim.o.shell`.

---

## 1. Shell Invocation Audit

Every custom Lua file under `nvim/` was audited for shell dependencies (`sh -c`, `bash -c`, `fish -c`, `zsh -c`, `vim.o.shell`, `vim.o.shellcmdflag`, `vim.fn.system`, `vim.system`, `jobstart`).

### Finding & Fix Applied
- **Initial implementation** used a helper `build.shell_chain()` (`sh -c <script> _ "$1" ...`) in 6 places in `lua/config/languages.lua` to chain multi-step compile-and-run commands (`make && make run`, `cmake`, single-file C/C++/Rust/Kotlin).
- **Correction applied:** Eliminated `build.shell_chain()` completely and upgraded `lua/config/runner.lua` to execute multi-step plans natively as ordered **direct `argv` arrays** via `vim.fn.jobstart(step.argv, { term = true, cwd = plan.cwd })` (and pure-Lua `vim.uv.fs_unlink()` for stale artifact cleanup).

### Complete Process-Execution Inventory (After Audit)

| File | API Used | Form | Invokes a Shell? |
|---|---|---|---|
| `lua/config/lazy.lua` | `vim.fn.system({ "git", "clone", ... })` | Argument array | **No** (direct `execvp`) |
| `lua/config/build.lua` | `vim.system(argv, { cwd = ..., text = true })` | Argument array | **No** (direct `execvp`) |
| `lua/config/runner.lua` | `vim.fn.jobstart(step.argv, { term = true, cwd = ... })` | Argument array | **No** (direct `execvp` in PTY) |
| `lua/config/languages.lua` | Returns `steps = { argv1, argv2, ... }` | Argument arrays only | **No** (`sh -c` count: **0**) |
| `lua/plugins/debugging.lua` | Uses `config.build.run_steps_async` (`vim.system`) + `codelldb` argv | Argument arrays only | **No** |

- **Zero** uses of `sh -c`, `bash -c`, `fish -c`, or `zsh -c`.
- **Zero** overrides of `vim.o.shell` or `vim.o.shellcmdflag` — your interactive shell (`fish`, `bash`, or `zsh`) is preserved untouched when you open `:terminal` or `Snacks.terminal`.
- **Zero** reliance on `$SHELL`, shell rc files, aliases, or functions for core runner/build/DAP operations.
- When running **shell script files** explicitly via `<F5>`, `lua/config/languages.lua` dispatches directly to the matching interpreter by filetype/shebang (`bash`/`sh` for `sh`/`bash`, `fish` for `fish`, `zsh` for `zsh`) using `{ interpreter, file }` — never cross-passing syntax between shells.

---

## 2. Launching Independently from Fish, Bash, or Zsh

From inside the cloned repository directory:

### Universal Command (Works Verbatim in Fish, Bash, and Zsh)

```sh
env \
  XDG_CONFIG_HOME="$PWD" \
  XDG_DATA_HOME="$HOME/.local/share/nvim-preview" \
  XDG_STATE_HOME="$HOME/.local/state/nvim-preview" \
  XDG_CACHE_HOME="$HOME/.cache/nvim-preview" \
  NVIM_APPNAME="nvim" \
  nvim
```

### Fish Convenience Function (Optional)

```fish
function nvim-preview
    env \
        XDG_CONFIG_HOME="$PWD" \
        XDG_DATA_HOME="$HOME/.local/share/nvim-preview" \
        XDG_STATE_HOME="$HOME/.local/state/nvim-preview" \
        XDG_CACHE_HOME="$HOME/.cache/nvim-preview" \
        NVIM_APPNAME="nvim" \
        nvim $argv
end
```

### Bash / Zsh Convenience Alias (Optional)

```bash
alias nvim-preview='XDG_CONFIG_HOME="$PWD" XDG_DATA_HOME="$HOME/.local/share/nvim-preview" XDG_STATE_HOME="$HOME/.local/state/nvim-preview" XDG_CACHE_HOME="$HOME/.cache/nvim-preview" NVIM_APPNAME="nvim" nvim'
```

---

## 3. Fish-Specific Notes in Neovim

When Neovim is launched from Fish (`SHELL=/usr/bin/fish`), Neovim sets `vim.o.shell = "/usr/bin/fish"`.

- **Custom config (`runner.lua`, `build.lua`, `languages.lua`, `debugging.lua`)**: Completely unaffected because every process call uses argument arrays (`execvp`), never `vim.o.shell`.
- **Interactive terminals (`:terminal`, `<C-/>` `Snacks.terminal`)**: Open your normal Fish shell untouched.
- **Manual `:!` ex-commands**: Inside Neovim, `:!echo $status` uses Fish syntax when `vim.o.shell` is Fish. Avoid pasting Bash-only `&&`/`$(...)` one-liners into `:!`; use Fish syntax or run commands in `:terminal`.
- **Third-party plugins**: All core LazyVim plugins tested under Fish (`SHELL=/usr/bin/fish`) loaded and functioned with zero errors. If you ever add a third-party plugin that passes POSIX shell strings to `vim.fn.system("...")` (string form), prefer replacing it or reporting upstream rather than globally overriding `vim.o.shell`.

---

## 4. Actual Shell Verification Results

| Shell | Version Installed | Startup | Plugins | F5 Runner | C/C++ Build | Terminal I/O | Stop / No Orphans | Spaces in Paths | DAP (`codelldb`) | Overall |
|---|---|---|---|---|---|---|---|---|---|---|
| **Fish** | `fish 4.10.0` | PASS (`vim.o.shell=/usr/bin/fish`) | PASS | PASS (Py + `.fish`) | PASS (C + C++) | PASS | PASS | PASS | PASS | **9/9 PASS** |
| **Bash** | `GNU bash 5.3.20` | PASS (`vim.o.shell=/usr/bin/bash`) | PASS | PASS (Py + `.fish`) | PASS (C + C++) | PASS | PASS | PASS | PASS | **9/9 PASS** |
| **Zsh** | *Not installed* | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | NOT TESTED | **NOT TESTED** |
