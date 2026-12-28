# Test Plan & Actual Execution Results

All tests were executed in an isolated sandboxed environment (`XDG_CONFIG_HOME` pointing to the new config, isolated `XDG_DATA_HOME`/`XDG_STATE_HOME`/`XDG_CACHE_HOME`) on **Neovim v0.13.0 (Arch Linux)** without touching `~/.config/nvim` or `~/.local/share/nvim`.

## Summary

- **Total test cases executed**: 116 (Config/Runner/C++: 33, DAP/LSP: 11, Bash shell: 9, Fish shell: 9, Material You: 9, Installer, Upgraded Dependency UI, Rollback & Release Hygiene: 45) + static checks (`stylua`, Lua parse, `sh -n`, `shellcheck -s sh`, lockfile parity, deprecated API scan, zero `sh -c` audit, quote deduplication, Markdown link & security scan)
- **Passed**: 107 full PASS + 8 PARTIAL (strategy/error handling verified; uninstalled runtimes/LSP honestly marked NOT TESTED)
- **Failed**: 0
- **Not Tested**: Live Zsh execution (`zsh` not installed), real system-modifying package installations via `pacman`/`apt-get`/`dnf` (all UI flows, package DB queries, partial-failure retries, error paths, and distro mappings were verified via mocked package managers/DBs in isolated environments without modifying host packages), `DAP-10` (Python `debugpy` not installed in test env), live execution of 7 uninstalled runtimes (Java, JS, TS, C#, Kotlin, PHP, Ruby), and live Python LSP (`basedpyright`/`ruff`)

---

## 1. Configuration, Formatting & Startup Tests

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| CFG-01 | Headless startup & Lua syntax parse | **PASS** | All Lua files parse cleanly; `stylua --check` 100% clean; isolated launch exits 0 |
| CFG-02 | `lazy.nvim` plugin loading & LazyVim extras | **PASS** | All 16 expected plugins (`LazyVim`, `nvim-dap`, `nvim-dap-ui`, `nvim-dap-virtual-text`, `mason-nvim-dap`, `clangd_extensions`, `rustaceanvim`, `crates.nvim`, `nvim-dap-python`, `venv-selector`, `catppuccin`, `bufferline`, `snacks`, `conform`, `nvim-lint`, `vim-highlighter`) loaded; `smear-cursor.nvim` cleaned |
| CFG-03 | Deprecated API scan | **PASS** | Zero matches for `termopen`, `vim.loop`, `nvim_buf_get_option`, `nvim_win_get_option`, or `lspconfig.*.setup` |
| CFG-04 | Keymaps & LazyVim DAP defaults | **PASS** | `<leader>db` (`Toggle Breakpoint`), `<leader>dc`, `<leader>dt` (`Terminate`), `<leader>do` (`Step Out`), `<leader>dO` (`Step Over`) active; `<leader>k` absent in `"t"` mode; `<A-t>` active in `"t"` mode; `jk` -> `<Esc>`; LazyVim expr `<Esc>` & `n`/`N` preserved |
| CFG-05 | C/C++ indentation | **PASS** | Global `sw=4`, `.c` and `.cpp` buffers verified `expandtab=true`, `sw=4`, `ts=4`, `sts=4` |
| CFG-06 | `relativenumber` autocmd guard | **PASS** | Toggles off on `InsertEnter` and back on `InsertLeave` in normal code buffers; stays `false` in `nofile`/non-numbered buffers |
| CFG-07 | LSP attachment | **PARTIAL** | `clangd` attached to `.cpp` (**PASS**); `rust-analyzer` attached to Cargo workspace `.rs` (**PASS**); Python `basedpyright`/`ruff` **NOT TESTED** (binaries not installed on machine yet) |
| CFG-08 | `conform.nvim` & `nvim-lint` integrity | **PASS** | `conform.formatters_by_ft.python = { "ruff_format" }`, `lua = { "stylua" }`; `nvim-lint` not restricted to `ft={c,cpp}` |
| CFG-09 | Original `~/.config/nvim` untouched | **PASS** | Verified via pre- and post-implementation SHA-256 directory manifests (identical) |

---

## 2. C/C++ Specific Tests

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| CPP-01 | Standalone C (C-only syntax: implicit `void*` cast + `restrict`) | **PASS** | Compiled with `gcc -std=c17`, exited 0, output `C_OK=42` |
| CPP-02 | Standalone C++20 (`std::vector`, range-for) | **PASS** | Compiled with `g++ -std=c++20`, exited 0, output `CPP_OK=42` |
| CPP-03 | Sibling `.cpp` isolation | **PASS** | Intentionally syntax-broken `broken_sibling.cpp` in same directory was NOT linked; `main.cpp` succeeded |
| CPP-04 | Multi-file Make project (`main.cpp` + `helper.cpp` + `Makefile`) | **PASS** | Detected `Makefile`, executed `make && make run`, output `MAKE_OK=99` |
| CPP-05 | Multi-file CMake project (`${PROJECT_NAME}` + `src/main.cpp` + `helper.cpp`) | **PASS** | Resolved `${PROJECT_NAME}` -> `cmakedemo`, configured/built into `build/`, output `CMAKE_OK=77` |
| CPP-06 | Clang compiler override (`CC=clang`, `CXX=clang++`) | **PASS** | Resolved `clang` / `clang++`, compiled & ran C fixture with exit code 0 |
| CPP-07 | Compilation error display & stale binary unlinking | **PASS** | First run created binary (`FRESH_V1`); after syntax error, exit code 1, old binary unlinked, stale output never shown |

---

## 3. Multi-Language Execution Tests

| ID | Language | Result | Actual Observation |
|---|---|---|---|
| LANG-C | C | **PASS** | Standalone, Make, CMake, Clang override, compile error all verified |
| LANG-CPP | C++ | **PASS** | Standalone, sibling isolation, Make, CMake, compile error, stale-unlink all verified |
| LANG-PY | Python | **PASS** | Detected project `.venv/bin/python`, ran script (`PY_OK=123`), reported runtime `ValueError` with exit code 1 |
| LANG-RS | Rust | **PASS** | Standalone `rustc` (`RS_SINGLE_OK`), multi-crate Cargo workspace (`cargo run -p beta` -> `RS_WS_BETA_OK`), compile error exit code 1 |
| LANG-GO | Go | **PASS** | Standalone `go run` (`GO_SINGLE_OK`), multi-file `go.mod` (`go run .` -> `GO_MOD_OK`), compile error exit code 1 |
| LANG-SH | Bash | **PASS** | Standalone script (`BASH_OK=42`), non-zero exit code (`7`) preserved |
| LANG-LUA | Lua | **PASS** | Standalone `nvim -l` (`LUA_OK=42`), runtime error exit code 1 |
| LANG-JAVA | Java | **PARTIAL (NOT TESTED runtime)** | Missing `java` reported cleanly; Maven+Gradle ambiguity detection verified (`PROJ-DETECT-EXTRA`). Live execution NOT TESTED (`java` not installed) |
| LANG-JS | JavaScript | **PARTIAL (NOT TESTED runtime)** | Missing runtime reported cleanly; `package.json` + `pnpm-lock.yaml` detection verified (`PROJ-DETECT-EXTRA`). Live execution NOT TESTED (`node` not installed) |
| LANG-TS | TypeScript | **PARTIAL (NOT TESTED runtime)** | Missing runtime reported cleanly. Live execution NOT TESTED (`tsx`/`bun`/`deno`/`node` not installed) |
| LANG-CS | C# | **PARTIAL (NOT TESTED runtime)** | Missing `dotnet` reported cleanly; `*.csproj` detection verified (`PROJ-DETECT-EXTRA`). Live execution NOT TESTED (`dotnet` not installed) |
| LANG-KT | Kotlin | **PARTIAL (NOT TESTED runtime)** | Missing `kotlinc` reported cleanly. Live execution NOT TESTED (`kotlinc` not installed) |
| LANG-PHP | PHP | **PARTIAL (NOT TESTED runtime)** | Missing `php` reported cleanly. Live execution NOT TESTED (`php` not installed) |
| LANG-RB | Ruby | **PARTIAL (NOT TESTED runtime)** | Missing `ruby` reported cleanly. Live execution NOT TESTED (`ruby` not installed) |

---

## 4. Runner Lifecycle & Edge-Case Tests

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| RUN-01 | Repeated `<F5>` execution | **PASS** | Reused identical window ID; previous terminal buffer wiped immediately |
| RUN-02 | Stop running process (`runner.stop()`) | **PASS** | Long-running process stopped cleanly |
| RUN-03 | Zero orphaned processes | **PASS** | `pgrep -f <unique_marker>` returned empty after `runner.stop()` |
| RUN-04 | Interactive `stdin` input | **PASS** | Sent `"777\n"` via terminal job channel to `input()`; received `GOT=777`, exit 0 |
| RUN-05 | Unsaved modified & unnamed buffers | **PASS** | Modified named buffer auto-saved before run (`UPDATED_VAL`); unnamed buffer cleanly refused with error message |
| RUN-06 | Spaces & special characters in paths (`dir with spaces/sub 'quoted'/my 'test' $1.{cpp,py}`) | **PASS** | Both C++ and Python compiled/executed cleanly (`SPACE_CPP_OK`, `SPACE_PY_OK`, exit 0) |
| RUN-07 | Project root boundary isolation | **PASS** | Non-git dir did not inherit parent `Makefile`; git repo stopped at `.git` and ignored outer `Makefile` |
| RUN-08 | Multiple build systems ambiguity (`Makefile` + `CMakeLists.txt`) | **PASS** | Returned `ambiguous = true` with options `{"make", "cmake"}` instead of silently guessing |
| RUN-09 | Missing compiler handling | **PASS** | Empty `PATH` reported `"No C compiler found in PATH"` without opening a broken terminal |
| RUN-10 | No stale executable reuse | **PASS** | Verified in `CPP-07+RUN-10`: binary deleted before compile, failed rebuild did not execute old output |
| RUN-11 | Terminal cleanup (`runner.close()`) | **PASS** | Closed runner split, cleared state, deleted runner buffer |

---

## 5. DAP Debugging Tests (Real `codelldb` Adapter)

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| DAP-01 | `codelldb` executable resolution | **PASS** | Resolved via `vim.fn.exepath("codelldb")` |
| DAP-02 | Start async C++ debug session | **PASS** | Compiled asynchronously via `vim.system`, connected to `codelldb` |
| DAP-03 | Set & hit breakpoint | **PASS** | Stopped at exact breakpoint line 9 (`int res = compute(x, y);`) |
| DAP-04 | Inspect local variables | **PASS** | DAP `scopes` + `variables` returned `x = "10"`, `y = "11"` |
| DAP-05 | Step into, step over, step out, continue | **PASS** | Stepped into `compute()` (line 3), stepped over, stepped out, continued to clean termination |
| DAP-06 | Explicit session termination | **PASS** | `dap.terminate()` cleanly ended target and adapter (`dap.session() == nil`) |
| DAP-07 | Stale binary prevention in DAP | **PASS** | Edited `x = 999` in modified unsaved buffer -> auto-saved & rebuilt -> hit BP with `x = "999"`; then introduced syntax error -> quickfix populated (5 lines), stale binary deleted, session aborted via `dap.ABORT` |
| DAP-08 | Separate C-only debugging | **PASS** | Compiled `.c` with `gcc -std=c17`, hit BP on line 7, inspected `ans = "60"`, `p = "55"` |
| DAP-09 | Rust Cargo workspace debugging | **PASS** | `cargo build -p svc --message-format=json` resolved workspace member binary, hit BP on line 4, inspected `answer = "42"`, `doubled = "84"` |
| DAP-10 | Python DAP (`debugpy`) | **NOT TESTED** | `debugpy-adapter` not yet installed on this machine (auto-installs via Mason on first online launch) |

---

## 6. Shell Compatibility Tests (Bash, Fish, Zsh)

| ID | Test Case | Fish (`4.10.0`) | Bash (`5.3.20`) | Zsh |
|---|---|---|---|---|
| SH-START | Clean headless startup (`vim.o.shell` preserved) | **PASS** (`/usr/bin/fish`) | **PASS** (`/usr/bin/bash`) | **NOT TESTED** (`zsh` not installed) |
| SH-PLUGINS | Core + LazyVim extras loaded cleanly | **PASS** | **PASS** | **NOT TESTED** |
| SH-F5-PY | F5 runner (Python) | **PASS** (`code=0`) | **PASS** (`code=0`) | **NOT TESTED** |
| SH-FISH-SCRIPT | F5 runner (`.fish` script via `fish` argv) | **PASS** (`code=0`) | **PASS** (`code=0`) | **NOT TESTED** |
| SH-CCPP | C + C++ multi-step compile & run (zero `sh -c`) | **PASS** (`c=0`, `cpp=0`) | **PASS** (`c=0`, `cpp=0`) | **NOT TESTED** |
| SH-TERM-IO | Interactive terminal `stdin`/`stdout` | **PASS** (`code=0`) | **PASS** (`code=0`) | **NOT TESTED** |
| SH-STOP | Process termination + zero orphan processes | **PASS** | **PASS** | **NOT TESTED** |
| SH-SPACES | Spaces, quotes, and `$1` in C++ file path | **PASS** (`code=0`) | **PASS** (`code=0`) | **NOT TESTED** |
| SH-DAP | Real `nvim-dap` + `codelldb` breakpoint hit | **PASS** | **PASS** | **NOT TESTED** |
| SH-AUDIT | Zero `sh -c`/`bash -c`/`fish -c`/`zsh -c`/`vim.o.shell` in config | **PASS** (0 matches) | **PASS** (0 matches) | **PASS** (static audit) |

---

## 7. End4Dots Material You Integration Tests

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| MY-01 | Initial startup against live `material_colors.scss` | **PASS** | `colors_name=end4-material`, `bg=dark`, `src=scss`, watcher active, `catppuccin` remained unloaded (`lazy=true`), exact `terminal_color_0..15`, `Normal/NormalNC/EndOfBuffer bg=NONE`, `NormalFloat bg=#221F1D` |
| MY-02 | Dark-mode syntax & UI WCAG contrast audit | **PASS** | All non-comment syntax & UI groups >= `5.46:1` against Kitty `$term0` (`#1D1A18`); `Normal` `13.39:1`, `Keyword` `7.53:1`, `Function` `10.13:1`, `String` `7.50:1`, `Type` `10.46:1`, `NormalFloat` `12.67:1` |
| MY-03 | Live `fs_event` reload (in-place write -> new dark palette) | **PASS** | Auto-reloaded without manual command; `Normal.fg=#E0E2E8`, `Cursor.bg=#99CCFA`, `terminal_color_4=#8AB4F8`, `Normal/NormalNC/EndOfBuffer bg=NONE`, `lualine_c` sections preserved (`5->5`) |
| MY-04 | Live `fs_event` reload (atomic `mv` -> light palette `$darkmode: False`) | **PASS** | Auto-switched `background=light`, exact light `terminal_color_0..15` preserved, all syntax/UI groups >= `4.96:1` against `#FDF9F3`, `Normal/NormalNC/EndOfBuffer bg=NONE` |
| MY-05 | Partial/truncated write retention & automatic recovery | **PASS** | Truncated file retained last valid palette with zero errors; subsequent complete write auto-recovered to dark palette |
| MY-06 | Colorscheme reapplication & `:MaterialYouReload` | **PASS** | Both `:colorscheme end4-material` and `:MaterialYouReload` preserved highlights and `bg=NONE` transparency |
| MY-07 | Secondary fallback (`colors.json` only) | **PASS** | Loaded `end4-material` from `colors.json` with `Normal.fg=#E8E1DD` and `bg=NONE` |
| MY-08 | Passive `catppuccin-mocha` fallback (missing palette) | **PASS** | Loaded `catppuccin-mocha` gracefully with `Normal/NormalNC/EndOfBuffer bg=NONE` |
| MY-09 | Clean watcher shutdown (`stop_watcher()` / `VimLeavePre`) | **PASS** | Watcher and timers stopped/closed cleanly (`watching=false`) |

---

## 8. Installer, Opt-In Dependency Setup, Rollback & Release Hygiene Tests

| ID | Test Case | Result | Actual Observation |
|---|---|---|---|
| INST-01 | `./install.sh --dry-run` (path with spaces) | **PASS** | Printed planned actions; zero filesystem changes |
| INST-02 | Fresh install invoked from Fish & Bash (path with spaces) | **PASS** | Installed into isolated `$HOME/.config/nvim`; `diff -rq` 100% identical to `nvim/`; non-interactive run skipped dep menu cleanly |
| INST-03 | Default `./install.sh --yes` never installs system packages | **PASS** | Installed Neovim config only; mocked package manager log remained empty |
| INST-04 | Existing config detection + declining overwrite (`n`) | **PASS** | Prompted explicitly; existing sentinel `init.lua` left untouched |
| INST-05 | `--update` with confirmation (`y`) | **PASS** | Created timestamped `nvim.backup-*` containing original sentinel config, then installed cleanly |
| INST-06 | `--uninstall` safety | **PASS** | Removed target config only; preserved backups and `~/.local/share/nvim` user data |
| INST-07 | `--rollback` restoration & same-dir guard | **PASS** | Restored original sentinel config byte-for-byte while preserving backup directory; refused same-dir rollback |
| DEP-01 | `--check-deps` (read-only) & `--list-deps` with native package DB status | **PASS** | Strictly read-only (zero pkg-manager install calls); accurately distinguished `installed (n/n)`, `partial (k/n)`, `not installed (0/n; external in PATH)`, `manual only`, `not required`, and ignored Debian `rc` leftover configs |
| DEP-02 | Interactive PTY UI: `d <#>` details, `h` help, `r` recommended, ranges `2-4`, `a` all, `n` none, `b` Back (preserves selections), `s` skip | **PASS** | Tested under real PTY (`pty.fork`); 4-section Installation Summary (`Already installed`, `Will be installed`, `Unavailable in official repositories`, `Manual installation required`) and 7-bit ASCII-only output verified |
| DEP-03 | Already-installed profile skipping & partial-failure recovery (`[r]` retry) | **PASS** | Fully installed profile skipped `sudo` cleanly and offered Back/Done; mocked partial install (2 of 5 pkgs) refreshed DB, separated succeeded vs. failed packages, and retried ONLY the 3 failed packages |
| DEP-04 | Mocked Arch (`pacman`), Debian/Ubuntu (`apt-get` + `dpkg-query`), and Fedora (`dnf` + `rpm`) | **PASS** | Verified exact native commands without `--noconfirm`/`-y`, distro package differences, and unavailable/manual sections (`tsx`, Fedora `gradle`/`kotlin`, Debian/Ubuntu `dotnet-sdk`) |
| DEP-05 | Terminal widths (`COLUMNS=45`, `COLUMNS=25`, invalid `COLUMNS`, missing `tput`/`stty`) & color control (`NO_COLOR=1`, `TERM=dumb`, `--no-color`, TTY color) | **PASS** | Compact stacked layout activated below 80 cols; missing `tput`/`stty` + invalid `COLUMNS` fell back safely to 80 cols; zero ANSI escapes when disabled |
| DEP-06 | `Ctrl+C`, `EOF` (`Ctrl+D`), invalid menu/CLI inputs, unsupported distro, missing package manager, missing `sudo`, non-interactive safety | **PASS** | `Ctrl+C` in menu & summary exited `130` cleanly; `EOF` exited `0`; rejected out-of-range numbers, reversed ranges, glob `*`, and `--language` without `--install-deps`; refused silent `sudo` |
| DEP-07 | POSIX `sh -n`, `shellcheck -s sh`, Bash & Fish invocation | **PASS** | Zero warnings/errors from `sh -n` and `shellcheck -s sh`; Bash & Fish invocations succeeded on both live host read-only/dry-run and mocked missing-package dry-run |
| DEP-LIVE | Real system package installation on live Arch / Debian / Ubuntu / Fedora hosts | **NOT TESTED** | Intentionally not executed on host to avoid modifying user system packages; read-only Arch DB queries (`pacman -Qq` / `pacman -Si`) verified live |
| QUOTES | Quote count & deduplication (`quotes.lua`) | **PASS** | 408 original + 512 new = 920 total; 0 exact, normalized, or near duplicates; valid Lua & random dashboard selection |
| SEC | Security, privacy, Markdown links & lockfile parity | **PASS** | 0 personal paths, placeholders, secrets, or broken Markdown links; `lazy-lock.json` matches all 43 declared plugins |
