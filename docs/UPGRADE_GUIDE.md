# LazyVim Long-Term Upgrade & Regression Guide

No Neovim configuration can guarantee that future upstream breaking changes will never affect it. Instead, this configuration minimizes breakage surface by relying strictly on **documented LazyVim extension points**, avoiding internal APIs, and pairing a lockfile workflow with a repeatable regression check before adopting updates.

---

## 1. Upgrade-Resilience Audit of Generated Files

Every file in `nvim/` was inspected against [LazyVim Configuration](https://www.lazyvim.org/configuration) and [LazyVim Plugins](https://www.lazyvim.org/configuration/plugins) conventions:

| Audit Question | Finding | Details |
|---|---|---|
| **LazyVim internal API dependencies (`LazyVim.*`, `lazy.core.*`)** | **None (0)** | Zero calls to `LazyVim.*` or `lazy.core.*` anywhere in `nvim/init.lua`, `lua/config/*`, or `lua/plugins/*`. |
| **Documented LazyVim mechanisms used** | **All standard** | `lazyvim.json` for extras (`dap.core`, `lang.clangd`, `lang.python`, `lang.rust`); documented globals `vim.g.lazyvim_python_lsp` & `vim.g.lazyvim_python_ruff` in `options.lua`; `lua/plugins/*.lua` spec merging. |
| **Plugin overrides preserve upstream defaults?** | **Yes** | Every file in `lua/plugins/` only merges `opts` (or `opts = function(_, opts) ... return opts end`). Zero files replace an upstream plugin's `config()` function. |
| **Deprecated or unsupported Neovim/plugin APIs** | **None (0)** | Zero uses of `termopen()`, `vim.loop`, `nvim_buf_get_option()`, `nvim_win_get_option()`, or legacy `lspconfig.<server>.setup()`. |
| **Third-party public API coupling** | **1 minimal, guarded call** | `<leader>tc` in `lua/config/keymaps.lua` calls documented `Snacks.bufdelete()`, guarded with `if type(_G.Snacks) == "table" and type(_G.Snacks.bufdelete) == "function"` and a safe `:confirm bdelete` fallback. |
| **Keymap conflicts with LazyVim defaults** | **None** | Official `dap.core` defaults (`<leader>d*`) are untouched; `<Esc>` uses LazyVim's default; `n`/`N` preserve LazyVim's `v:searchforward` direction; `<leader>r*` is an unused LazyVim prefix. *(Note: if you later enable `lang.java`, its buffer-local test maps use `<leader>tt` on Java buffers.)* |
| **Can be updated without major rewrites?** | **Yes** | Custom runner/build logic (`build.lua`, `languages.lua`, `runner.lua`) depends only on Neovim core APIs (`vim.uv`, `vim.fs`, `vim.system`, `vim.fn.jobstart`, `vim.json`), completely decoupled from LazyVim internals. |

---

## 2. Remaining Upstream Risks (Honest Assessment)

Even with clean separation, future updates can still introduce changes in these areas:

1. **LazyVim major version releases**: Option names or extra names in `lazyvim.json` can occasionally be renamed (e.g., `vim.g.lazyvim_python_lsp` or `lang.*` extra names). Always read LazyVim `NEWS.md` / release notes before updating.
2. **Plugin breaking changes**:
   - `mfussenegger/nvim-dap`: `debugging.lua` depends on `dap.adapters`, `dap.configurations`, `dap.ABORT`, and coroutine `program` functions (all long-standing public APIs).
   - `folke/snacks.nvim`: `dashboard.lua` extends `opts.dashboard.preset.header` and `opts.dashboard.sections`; if Snacks changes dashboard section schema, only the 30-line `dashboard.lua` file is affected.
   - `akinsho/bufferline.nvim` / `folke/which-key.nvim`: minimal `opts` merges in `ui.lua`.
3. **Neovim core upgrades (0.13 -> 0.14+)**: Treesitter (`nvim-treesitter` `main` branch) and native `vim.lsp.config` continue to evolve quickly; keeping `LazyVim` up to date via `lazy-lock.json` absorbs those upstream changes for you.

---

## 3. Repeatable Update & Regression Procedure

Never update blindly in your active `~/.config/nvim` without a rollback point.

### Step 1 — Inspect Current Versions
```sh
# Inside your active or isolated config directory:
cat ~/.config/nvim/lazyvim.json
git -C ~/.config/nvim status
nvim --version | head -n 3
```
Inside Neovim, open `:Lazy` to inspect current commits and `:LazyVimNews` (or `<leader>L`) to review recent LazyVim release notes and migration notices.

### Step 2 — Clone into an Isolated Staging Environment
```sh
rm -rf /tmp/nvim-upgrade-test /tmp/nvim-upgrade-data /tmp/nvim-upgrade-state /tmp/nvim-upgrade-cache
mkdir -p /tmp/nvim-upgrade-test
cp -a ~/.config/nvim /tmp/nvim-upgrade-test/nvim
cp -a ~/.local/share/nvim /tmp/nvim-upgrade-data/nvim
```

### Step 3 — Run Plugin Update in Isolation
```sh
env \
  XDG_CONFIG_HOME=/tmp/nvim-upgrade-test \
  XDG_DATA_HOME=/tmp/nvim-upgrade-data \
  XDG_STATE_HOME=/tmp/nvim-upgrade-state \
  XDG_CACHE_HOME=/tmp/nvim-upgrade-cache \
  NVIM_APPNAME=nvim \
  nvim --headless "+Lazy! update" "+Lazy! clean" +qa
```
Review the diff between your old and new `lazy-lock.json`:
```sh
diff -u ~/.config/nvim/lazy-lock.json /tmp/nvim-upgrade-test/nvim/lazy-lock.json
```

### Step 4 — Static, Formatting & Startup Verification
```sh
# 1. Clean startup check (zero errors)
env \
  XDG_CONFIG_HOME=/tmp/nvim-upgrade-test \
  XDG_DATA_HOME=/tmp/nvim-upgrade-data \
  XDG_STATE_HOME=/tmp/nvim-upgrade-state \
  XDG_CACHE_HOME=/tmp/nvim-upgrade-cache \
  NVIM_APPNAME=nvim \
  nvim --headless -c 'lua vim.api.nvim_exec_autocmds("User", { pattern = "VeryLazy" }); print("OK")' -c 'qa!'

# 2. Lua formatting check (if stylua is installed)
stylua --check --config-path /tmp/nvim-upgrade-test/nvim/stylua.toml /tmp/nvim-upgrade-test/nvim/init.lua /tmp/nvim-upgrade-test/nvim/lua/

# 3. Checkhealth for deprecations or plugin warnings
env \
  XDG_CONFIG_HOME=/tmp/nvim-upgrade-test \
  XDG_DATA_HOME=/tmp/nvim-upgrade-data \
  XDG_STATE_HOME=/tmp/nvim-upgrade-state \
  XDG_CACHE_HOME=/tmp/nvim-upgrade-cache \
  NVIM_APPNAME=nvim \
  nvim -c 'checkhealth lazy lazyvim'
```

### Step 5 — Functional & Shell Regression Check
In the isolated Neovim instance launched from **Fish** (and **Bash** / **Zsh** if used):
1. Open a standalone `.cpp` file and press `<F5>` (verifies compilation, PTY output, exit code).
2. Open a `.py` file and press `<F5>` (verifies interpreter/venv detection).
3. Open a `.cpp` file, set a breakpoint with `<leader>db`, launch with `<leader>dc`, verify variable inspection (`<leader>du`), step over (`<leader>dO`), and terminate (`<leader>dt`).
4. Verify LSP attachment (`:LspInfo` / `<leader>cl`) and formatting (`<leader>cf`).

### Step 6 — Adopt or Roll Back Cleanly
- **If all checks pass:** Copy the verified `lazy-lock.json` (and any needed config edits) into `~/.config/nvim`, commit to Git, and run `:Lazy restore` in your active Neovim so active plugins match the tested lockfile exactly.
- **If a regression appears:** Discard `/tmp/nvim-upgrade-*` — your active `~/.config/nvim` and `lazy-lock.json` remain completely untouched. Or, if already adopted, revert `lazy-lock.json` via `git checkout` and run `:Lazy restore`.
