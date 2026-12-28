-- lua/plugins/debugging.lua
-- Thin DAP extension layered on top of official `lazyvim.plugins.extras.dap.core`.
-- Uses official LazyVim DAP default keymaps (<leader>d*) with zero duplicate bindings.
-- Shares project/build detection with runner.lua via config.build.
--
-- Key guarantees:
--   - Separate C (gcc/clang -std=c17) and C++ (g++/clang++ -std=c++20) builds
--   - Strictly single-file compilation when not in a Make/CMake project
--   - Asynchronous compilation via vim.system() inside nvim-dap coroutines (no UI freeze)
--   - Always saves modified buffers before compiling; never reuses stale cached binaries
--   - Full compiler diagnostics reported to quickfix list on build failure + dap.ABORT
--   - Cargo workspace support via `cargo build --message-format=json` + single-file rustc fallback
return {
    {
        "mfussenegger/nvim-dap",
        opts = function(_, opts)
            local dap = require("dap")
            local build = require("config.build")
            local runner = require("config.runner")

            -- Ensure codelldb adapter resolves from PATH (covers both Mason and system installs)
            local codelldb_bin = vim.fn.exepath("codelldb")
            if codelldb_bin == "" then
                codelldb_bin = "codelldb"
            end
            dap.adapters.codelldb = {
                type = "server",
                port = "${port}",
                executable = {
                    command = codelldb_bin,
                    args = { "--port", "${port}" },
                },
            }

            --- Safely abort an nvim-dap coroutine even when called synchronously before dap yields.
            ---@param co thread
            local function abort_dap(co)
                vim.schedule(function()
                    if coroutine.status(co) == "suspended" then
                        coroutine.resume(co, dap.ABORT)
                    end
                end)
            end

            --- Prompt user to pick an executable path if build metadata cannot determine it statically.
            ---@param default_dir string
            ---@param co thread
            local function prompt_executable(default_dir, co)
                vim.ui.input({
                    prompt = "Path to executable: ",
                    default = default_dir .. "/",
                    completion = "file",
                }, function(path)
                    if not path or path == "" then
                        abort_dap(co)
                    else
                        coroutine.resume(co, path)
                    end
                end)
            end

            --- Build a C or C++ target asynchronously and resume the nvim-dap coroutine.
            ---@param lang "c"|"cpp"
            ---@param single_file boolean
            ---@return thread
            local function build_c_cpp_program(lang, single_file)
                return coroutine.create(function(co)
                    if not build.is_executable(codelldb_bin) then
                        vim.notify(
                            "[dap] `codelldb` not found in PATH. Install via `:MasonInstall codelldb`.",
                            vim.log.levels.ERROR
                        )
                        abort_dap(co)
                        return
                    end

                    local bufnr = vim.api.nvim_get_current_buf()
                    local saved, save_err = runner.ensure_saved(bufnr)
                    if not saved then
                        vim.notify("[dap] " .. save_err, vim.log.levels.ERROR)
                        abort_dap(co)
                        return
                    end

                    local abs_file = vim.api.nvim_buf_get_name(bufnr)
                    local dir = vim.fs.dirname(abs_file)
                    local is_cpp = lang == "cpp"
                    local label_lang = is_cpp and "C++" or "C"
                    local project = single_file and { kind = "single_file", root = dir }
                        or build.detect_c_cpp_project(dir)

                    local function run_mode(mode)
                        if mode == "make" then
                            if not build.is_executable("make") then
                                vim.notify("[dap] `make` not found in PATH.", vim.log.levels.ERROR)
                                abort_dap(co)
                                return
                            end
                            local target = build.makefile_target(project.root)
                            vim.notify("[dap] Building with make…", vim.log.levels.INFO)
                            build.run_steps_async({
                                label = label_lang .. " (make)",
                                cwd = project.root,
                                steps = { { "make" } },
                                on_success = function()
                                    if target then
                                        local p = target:sub(1, 1) == "/" and target
                                            or vim.fs.joinpath(project.root, target)
                                        if build.is_file(p) then
                                            return p
                                        end
                                    end
                                    return nil
                                end,
                            }, function(ok, exe)
                                if not ok then
                                    abort_dap(co)
                                elseif exe then
                                    coroutine.resume(co, exe)
                                else
                                    prompt_executable(project.root, co)
                                end
                            end)
                            return
                        end

                        if mode == "cmake" then
                            if not build.is_executable("cmake") then
                                vim.notify("[dap] `cmake` not found in PATH.", vim.log.levels.ERROR)
                                abort_dap(co)
                                return
                            end
                            local exe_name = build.cmake_executable(project.root)
                            vim.notify("[dap] Building with CMake…", vim.log.levels.INFO)
                            build.run_steps_async({
                                label = label_lang .. " (cmake)",
                                cwd = project.root,
                                steps = {
                                    {
                                        "cmake",
                                        "-B",
                                        "build",
                                        "-S",
                                        ".",
                                        "-DCMAKE_BUILD_TYPE=Debug",
                                        "-DCMAKE_EXPORT_COMPILE_COMMANDS=ON",
                                        "-Wno-dev",
                                    },
                                    { "cmake", "--build", "build" },
                                },
                                on_success = function()
                                    if exe_name then
                                        local p = vim.fs.joinpath(project.root, "build", exe_name)
                                        if build.is_file(p) then
                                            return p
                                        end
                                    end
                                    return nil
                                end,
                            }, function(ok, exe)
                                if not ok then
                                    abort_dap(co)
                                elseif exe then
                                    coroutine.resume(co, exe)
                                else
                                    prompt_executable(vim.fs.joinpath(project.root, "build"), co)
                                end
                            end)
                            return
                        end

                        -- Single-file compilation: strictly current file only; unlink stale artifact first
                        local compiler = is_cpp and build.resolve_cpp_compiler() or build.resolve_c_compiler()
                        if not compiler then
                            local wanted = is_cpp and "g++ or clang++" or "gcc or clang"
                            vim.notify(
                                ("[dap] No %s compiler found in PATH (tried %s)."):format(label_lang, wanted),
                                vim.log.levels.ERROR
                            )
                            abort_dap(co)
                            return
                        end

                        local std_flag = is_cpp and "-std=c++20" or "-std=c17"
                        local out = build.single_file_output(abs_file, "_dap")
                        build.remove_stale(out)

                        vim.notify(("[dap] Compiling %s with %s…"):format(label_lang, compiler), vim.log.levels.INFO)
                        build.run_steps_async({
                            label = ("%s (%s)"):format(label_lang, compiler),
                            cwd = dir,
                            steps = {
                                { compiler, std_flag, "-g", "-O0", "-Wall", "-Wextra", abs_file, "-o", out },
                            },
                            on_success = function()
                                return out
                            end,
                        }, function(ok, exe)
                            if not ok or not exe then
                                abort_dap(co)
                            else
                                coroutine.resume(co, exe)
                            end
                        end)
                    end

                    if project.kind == "ambiguous" then
                        vim.ui.select(project.options, {
                            prompt = ("Multiple build systems in %s — choose one for debugging:"):format(
                                project.root
                            ),
                        }, function(choice)
                            if not choice then
                                abort_dap(co)
                            else
                                run_mode(choice)
                            end
                        end)
                    else
                        run_mode(project.kind)
                    end
                end)
            end

            --- Build Rust target asynchronously (Cargo crate/workspace JSON or single-file rustc).
            ---@return thread
            local function build_rust_program()
                return coroutine.create(function(co)
                    if not build.is_executable(codelldb_bin) then
                        vim.notify(
                            "[dap] `codelldb` not found in PATH. Install via `:MasonInstall codelldb`.",
                            vim.log.levels.ERROR
                        )
                        abort_dap(co)
                        return
                    end

                    local bufnr = vim.api.nvim_get_current_buf()
                    local saved, save_err = runner.ensure_saved(bufnr)
                    if not saved then
                        vim.notify("[dap] " .. save_err, vim.log.levels.ERROR)
                        abort_dap(co)
                        return
                    end

                    local abs_file = vim.api.nvim_buf_get_name(bufnr)
                    local dir = vim.fs.dirname(abs_file)
                    local cargo = build.detect_cargo(dir)

                    if cargo then
                        if not build.is_executable("cargo") then
                            vim.notify("[dap] `cargo` not found in PATH.", vim.log.levels.ERROR)
                            abort_dap(co)
                            return
                        end
                        local argv = { "cargo", "build", "--message-format=json" }
                        if cargo.is_workspace and cargo.package and cargo.crate_root ~= cargo.workspace_root then
                            argv = { "cargo", "build", "-p", cargo.package, "--message-format=json" }
                        end
                        vim.notify("[dap] Building Rust target with cargo…", vim.log.levels.INFO)
                        build.run_steps_async({
                            label = "Rust (cargo build)",
                            cwd = cargo.workspace_root,
                            steps = { argv },
                            on_success = function(res)
                                return build.parse_cargo_executables(res.stdout)
                            end,
                        }, function(ok, bins)
                            if not ok then
                                abort_dap(co)
                            elseif type(bins) == "table" and #bins == 1 then
                                coroutine.resume(co, bins[1])
                            elseif type(bins) == "table" and #bins > 1 then
                                vim.ui.select(bins, { prompt = "Select Rust executable to debug:" }, function(choice)
                                    if choice then
                                        coroutine.resume(co, choice)
                                    else
                                        abort_dap(co)
                                    end
                                end)
                            else
                                prompt_executable(vim.fs.joinpath(cargo.workspace_root, "target", "debug"), co)
                            end
                        end)
                        return
                    end

                    -- Standalone single-file Rust
                    if not build.is_executable("rustc") then
                        vim.notify("[dap] `rustc` not found in PATH.", vim.log.levels.ERROR)
                        abort_dap(co)
                        return
                    end
                    local out = build.single_file_output(abs_file, "_dap")
                    build.remove_stale(out)
                    vim.notify("[dap] Compiling standalone Rust file with rustc…", vim.log.levels.INFO)
                    build.run_steps_async({
                        label = "Rust (rustc)",
                        cwd = dir,
                        steps = { { "rustc", "-g", abs_file, "-o", out } },
                        on_success = function()
                            return out
                        end,
                    }, function(ok, exe)
                        if not ok or not exe then
                            abort_dap(co)
                        else
                            coroutine.resume(co, exe)
                        end
                    end)
                end)
            end

            local function resolve_c_cpp_cwd(single_file)
                local abs_file = vim.api.nvim_buf_get_name(0)
                local dir = abs_file ~= "" and vim.fs.dirname(abs_file) or vim.uv.cwd()
                if single_file then
                    return dir
                end
                local project = build.detect_c_cpp_project(dir)
                return project.root or dir
            end

            local function make_c_cpp_configs(lang)
                local title = lang == "cpp" and "C++" or "C"
                return {
                    {
                        name = title .. ": Build & Launch (Auto / Project)",
                        type = "codelldb",
                        request = "launch",
                        program = function()
                            return build_c_cpp_program(lang, false)
                        end,
                        cwd = function()
                            return resolve_c_cpp_cwd(false)
                        end,
                        stopOnEntry = false,
                    },
                    {
                        name = title .. ": Build & Launch (Single File)",
                        type = "codelldb",
                        request = "launch",
                        program = function()
                            return build_c_cpp_program(lang, true)
                        end,
                        cwd = function()
                            return resolve_c_cpp_cwd(true)
                        end,
                        stopOnEntry = false,
                    },
                    {
                        name = title .. ": Launch existing executable",
                        type = "codelldb",
                        request = "launch",
                        program = function()
                            return vim.fn.input("Path to executable: ", vim.uv.cwd() .. "/", "file")
                        end,
                        cwd = "${workspaceFolder}",
                        stopOnEntry = false,
                    },
                    {
                        name = title .. ": Attach to process",
                        type = "codelldb",
                        request = "attach",
                        pid = require("dap.utils").pick_process,
                        cwd = "${workspaceFolder}",
                    },
                }
            end

            dap.configurations.c = make_c_cpp_configs("c")
            dap.configurations.cpp = make_c_cpp_configs("cpp")
            dap.configurations.rust = {
                {
                    name = "Rust: Build & Launch (Cargo / Single File)",
                    type = "codelldb",
                    request = "launch",
                    program = build_rust_program,
                    cwd = function()
                        local abs_file = vim.api.nvim_buf_get_name(0)
                        local dir = abs_file ~= "" and vim.fs.dirname(abs_file) or vim.uv.cwd()
                        local cargo = build.detect_cargo(dir)
                        return cargo and cargo.workspace_root or dir
                    end,
                    stopOnEntry = false,
                },
                {
                    name = "Rust: Launch existing executable",
                    type = "codelldb",
                    request = "launch",
                    program = function()
                        return vim.fn.input("Path to executable: ", vim.uv.cwd() .. "/target/debug/", "file")
                    end,
                    cwd = "${workspaceFolder}",
                    stopOnEntry = false,
                },
                {
                    name = "Rust: Attach to process",
                    type = "codelldb",
                    request = "attach",
                    pid = require("dap.utils").pick_process,
                    cwd = "${workspaceFolder}",
                },
            }
            return opts
        end,
    },
}
