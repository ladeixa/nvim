# Contributing

Thank you for your interest in improving this Neovim configuration!

## Design Principles

Before submitting a change, please keep these rules in mind:

1. **LazyVim upgradeability first:** Prefer official LazyVim extras (`nvim/lazyvim.json`) and thin `opts`/`keys` merges in `nvim/lua/plugins/`. Do not copy upstream LazyVim `config()` functions or call undocumented `LazyVim.*` / `lazy.core.*` internals.
2. **Modern Neovim APIs only:** Target Neovim `>= 0.11.2`. Avoid deprecated APIs (`termopen()`, `vim.loop`, `nvim_buf_get_option()`, legacy `lspconfig.<server>.setup()`).
3. **Shell independence:** Pass direct `argv` arrays to `vim.system()` and `vim.fn.jobstart()`. Do not add `sh -c`, `bash -c`, `fish -c`, or `zsh -c` wrappers unless genuinely unavoidable, and keep `install.sh` strictly POSIX `/bin/sh`.
4. **Preserve terminal transparency:** Never introduce opaque backgrounds on `Normal`, `NormalNC`, or `EndOfBuffer`.
5. **No machine-specific files or secrets:** Never commit personal paths, API keys, generated `material_colors.scss`, caches, or backups.

## Formatting & Verification Checklist

Before opening a pull request:

```sh
# 1. Check Lua formatting
stylua --check --config-path nvim/stylua.toml nvim/init.lua nvim/colors/ nvim/lua/

# 2. Check install.sh POSIX syntax
sh -n install.sh

# 3. Verify clean isolated startup
env \
  XDG_CONFIG_HOME="$PWD" \
  XDG_DATA_HOME="/tmp/nvim-pr-data" \
  XDG_STATE_HOME="/tmp/nvim-pr-state" \
  XDG_CACHE_HOME="/tmp/nvim-pr-cache" \
  NVIM_APPNAME="nvim" \
  nvim --headless -c 'qa!'
```

## Adding a New Language

- Add a single self-contained strategy function in `nvim/lua/config/languages.lua`.
- Document execution, project detection, and optional LazyVim extra support in `docs/LANGUAGE_SUPPORT.md` and `README.md`.
- Test both standalone execution and missing-runtime error reporting.
