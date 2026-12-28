# Keybinding Reference

`<leader>` is `<Space>`. All LazyVim defaults remain active unless explicitly extended below.

## 1. Execution & Runner (`lua/config/keymaps.lua`)

| Key | Mode | Action | Notes |
|---|---|---|---|
| `<F5>` | `n`, `i`, `t` | Run current file / project | Saves modified buffer; detects project build system or compiles/runs single file |
| `<leader>rr` | `n` | Run current file / project | Same as `<F5>` |
| `<leader>rR` | `n` | Run current file (standalone) | Bypasses project build system and runs only the open file |
| `<leader>rx` | `n` | Stop running process | Sends stop signal to active runner job |
| `<leader>rc` | `n` | Close runner terminal | Stops job, closes bottom split, wipes terminal buffer |
| `<leader>k` | `n` | Focus runner terminal | Normal mode only (removed from `"t"` mode to eliminate spacebar lag) |
| `<A-t>` | `n`, `t` | Toggle code / runner terminal focus | Works from both code and runner terminal without spacebar delay |

*(LazyVim also provides `<C-/>` and `<leader>ft` for a general-purpose `Snacks.terminal`.)*

---

## 2. Debugging — Official LazyVim DAP Core Defaults (`dap.core`)

Provided directly by `lazyvim.plugins.extras.dap.core` (no custom duplicates):

| Key | Mode | Action |
|---|---|---|
| `<leader>db` | `n` | Toggle Breakpoint |
| `<leader>dB` | `n` | Breakpoint Condition |
| `<leader>dc` | `n` | Run / Continue (launches async build + debugger for C, C++, Rust) |
| `<leader>da` | `n` | Run with Args |
| `<leader>dC` | `n` | Run to Cursor |
| `<leader>di` | `n` | Step Into |
| `<leader>dO` | `n` | Step Over |
| `<leader>do` | `n` | Step Out |
| `<leader>dj` | `n` | Stack Frame Down |
| `<leader>dk` | `n` | Stack Frame Up |
| `<leader>dg` | `n` | Go to Line (No Execute) |
| `<leader>dl` | `n` | Run Last |
| `<leader>dP` | `n` | Pause |
| `<leader>dr` | `n` | Toggle REPL *(in Rust buffers, `rustaceanvim` maps `<leader>dr` to Rust Debuggables)* |
| `<leader>ds` | `n` | Session |
| `<leader>dt` | `n` | Terminate |
| `<leader>dw` | `n` | Widgets Hover |
| `<leader>du` | `n` | Toggle DAP UI |
| `<leader>de` | `n`, `x` | Eval Expression |

Language-specific debug extras:
- **Python (`lang.python`)**: `<leader>dPt` (Debug Method), `<leader>dPc` (Debug Class), `<leader>cv` (Select VirtualEnv)
- **C/C++ (`lang.clangd`)**: `<leader>ch` (Switch Source/Header)

---

## 3. Personal Navigation, Buffers, Tabs & Insert Ergonomics

| Key | Mode | Action | Notes |
|---|---|---|---|
| `jk` | `i` | Exit insert mode (`<Esc>`) | Works reliably regardless of preceding character |
| `<C-l>` | `i` | Jump past closing pair (`)`, `]`, `}`, `>`, `"`, `'`, `;`) | Complements `mini.pairs` |
| `<C-BS>` | `i` | Delete previous word (`<C-w>`) | Standard word-delete ergonomics |
| `<A-h>` / `<A-l>` | `n` | Prev / Next Buffer (`BufferLineCyclePrev/Next`) | Follows visual bufferline order (complements LazyVim `H`/`L`) |
| `<leader>1`–`<leader>9` | `n` | Go to Buffer 1–9 | Ordinal jump; hidden from root `which-key` popup |
| `<leader>tc` | `n` | Smart close buffer (`Snacks.bufdelete()`) | Preserves window splits & explorer; falls back to `:confirm bdelete` |
| `<leader>tt` / `<leader>to` | `n` | New Tab / Only This Tab | Complements LazyVim `<leader><tab>*` |
| `J` / `K` | `v` | Move visual selection down / up | Re-indents moved block cleanly |
| `<C-d>` / `<C-u>` | `n` | Half-page down / up (centered) | Keeps cursor vertically centered |
| `n` / `N` | `n` | Next / Prev search result (centered) | Preserves LazyVim's consistent forward/backward search direction |
| `<leader>p` | `v` | Paste without overwriting yank register | Replaces visual selection cleanly |
| `<leader>mh` / `<leader>mr` / `<leader>mc` | `n` | `vim-highlighter`: Highlight / Remove / Clear | Multi-word persistent highlighting (complements `snacks.words`) |

*(LazyVim's built-in `<Esc>` `:noh` + snippet-stop mapping and default `clipboard = "unnamedplus"` remain active.)*
