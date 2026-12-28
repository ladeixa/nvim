-- lua/config/languages.lua
-- Declarative per-language execution strategies for config.runner.
-- Every command is constructed as a direct argv array (zero `sh -c` / shell-string invocations),
-- making execution 100% independent of Bash, Fish, Zsh, vim.o.shell, and path quoting.
--
-- Adding a new language requires adding a single self-contained entry to M.strategies.
--
-- Each strategy receives:
--   ctx = { file: string, dir: string, ft: string, bufnr: integer, single_file: boolean, choice?: string }
-- And returns one of:
--   {
--     ok = true,
--     steps = (string[] | { argv: string[], require_executable?: string })[],
--     cwd = string,
--     label = string,
--     clean_paths?: string[],
--   }
--   { ok = false, err = string }
--   { ok = false, ambiguous = true, root = string, options = string[], message = string }
local build = require("config.build")

local M = {}

---@param kind "c"|"cpp"
---@param ctx table
---@return table
local function c_or_cpp_strategy(kind, ctx)
    local is_cpp = kind == "cpp"
    local std_flag = is_cpp and "-std=c++20" or "-std=c17"
    local label_lang = is_cpp and "C++" or "C"

    local project = ctx.single_file and { kind = "single_file", root = ctx.dir } or build.detect_c_cpp_project(ctx.dir)
    local mode = project.kind

    if mode == "ambiguous" then
        if ctx.choice and vim.tbl_contains(project.options, ctx.choice) then
            mode = ctx.choice
        else
            return {
                ok = false,
                ambiguous = true,
                root = project.root,
                options = project.options,
                message = ("Multiple build systems found in %s (Makefile and CMakeLists.txt). Choose one:"):format(
                    project.root
                ),
            }
        end
    end

    if mode == "make" then
        if not build.is_executable("make") then
            return { ok = false, err = "Makefile detected, but `make` is not installed or not in PATH." }
        end
        if build.makefile_has_run_target(project.root) then
            return {
                ok = true,
                steps = {
                    { "make" },
                    { "make", "run" },
                },
                cwd = project.root,
                label = label_lang .. " (make run)",
            }
        end
        local target = build.makefile_target(project.root)
        if target then
            local target_path = target:sub(1, 1) == "/" and target or vim.fs.joinpath(project.root, target)
            return {
                ok = true,
                steps = {
                    { "make" },
                    { argv = { target_path }, require_executable = target_path },
                },
                cwd = project.root,
                label = label_lang .. " (make -> " .. target .. ")",
            }
        end
        return {
            ok = true,
            steps = { { "make" } },
            cwd = project.root,
            label = label_lang .. " (make)",
        }
    end

    if mode == "cmake" then
        if not build.is_executable("cmake") then
            return { ok = false, err = "CMakeLists.txt detected, but `cmake` is not installed or not in PATH." }
        end
        local exe = build.cmake_executable(project.root)
        local steps = {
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
        }
        if exe then
            local exe_path = vim.fs.joinpath(project.root, "build", exe)
            steps[#steps + 1] = { argv = { exe_path }, require_executable = exe_path }
        end
        return {
            ok = true,
            steps = steps,
            cwd = project.root,
            label = label_lang .. (exe and (" (cmake -> " .. exe .. ")") or " (cmake build)"),
        }
    end

    -- Standalone single-file compilation: strictly current file only, binary in cache dir
    local compiler = is_cpp and build.resolve_cpp_compiler() or build.resolve_c_compiler()
    if not compiler then
        local wanted = is_cpp and "g++ or clang++" or "gcc or clang"
        return { ok = false, err = ("No %s compiler found in PATH (tried %s)."):format(label_lang, wanted) }
    end

    local out = build.single_file_output(ctx.file)
    return {
        ok = true,
        clean_paths = { out },
        steps = {
            { compiler, std_flag, "-g", "-O0", "-Wall", "-Wextra", ctx.file, "-o", out },
            { out },
        },
        cwd = ctx.dir,
        label = ("%s (%s)"):format(label_lang, compiler),
    }
end

local function python_strategy(ctx)
    local py = build.resolve_python(ctx.dir)
    if not py then
        return { ok = false, err = "Python interpreter not found in PATH (tried active venv, .venv, python3, python)." }
    end
    return {
        ok = true,
        steps = { { py, ctx.file } },
        cwd = ctx.dir,
        label = "Python (" .. vim.fn.fnamemodify(py, ":t") .. ")",
    }
end

local function rust_strategy(ctx)
    local cargo = not ctx.single_file and build.detect_cargo(ctx.dir) or nil
    if cargo then
        if not build.is_executable("cargo") then
            return { ok = false, err = "Cargo.toml detected, but `cargo` is not installed or not in PATH." }
        end
        local cmd = { "cargo", "run" }
        local label = "Rust (cargo run)"
        if cargo.is_workspace and cargo.package and cargo.crate_root ~= cargo.workspace_root then
            cmd = { "cargo", "run", "-p", cargo.package }
            label = "Rust (cargo run -p " .. cargo.package .. ")"
        end
        return {
            ok = true,
            steps = { cmd },
            cwd = cargo.workspace_root,
            label = label,
        }
    end

    if not build.is_executable("rustc") then
        return { ok = false, err = "No Rust compiler (`rustc`) found in PATH." }
    end
    local out = build.single_file_output(ctx.file)
    return {
        ok = true,
        clean_paths = { out },
        steps = {
            { "rustc", "-g", ctx.file, "-o", out },
            { out },
        },
        cwd = ctx.dir,
        label = "Rust (rustc)",
    }
end

local function java_strategy(ctx)
    local project = ctx.single_file and { kind = "single_file", root = ctx.dir } or build.detect_java_project(ctx.dir)
    local mode = project.kind

    if mode == "ambiguous" then
        if ctx.choice and vim.tbl_contains(project.options, ctx.choice) then
            mode = ctx.choice
        else
            return {
                ok = false,
                ambiguous = true,
                root = project.root,
                options = project.options,
                message = ("Multiple Java build systems found in %s (Maven and Gradle). Choose one:"):format(
                    project.root
                ),
            }
        end
    end

    if mode == "maven" then
        local mvnw = vim.fs.joinpath(project.root, "mvnw")
        local mvn = build.is_executable(mvnw) and mvnw or build.find_executable({ "mvn" })
        if not mvn then
            return { ok = false, err = "pom.xml detected, but neither `./mvnw` nor `mvn` is available." }
        end
        return {
            ok = true,
            steps = { { mvn, "-q", "compile", "exec:java" } },
            cwd = project.root,
            label = "Java (Maven)",
        }
    end

    if mode == "gradle" then
        local gradlew = vim.fs.joinpath(project.root, "gradlew")
        local gradle = build.is_executable(gradlew) and gradlew or build.find_executable({ "gradle" })
        if not gradle then
            return { ok = false, err = "Gradle build detected, but neither `./gradlew` nor `gradle` is available." }
        end
        return {
            ok = true,
            steps = { { gradle, "run" } },
            cwd = project.root,
            label = "Java (Gradle)",
        }
    end

    if not build.is_executable("java") then
        return { ok = false, err = "Java runtime (`java`) not found in PATH." }
    end
    -- JDK 11+ launches single source files directly without writing .class files to the source dir
    return {
        ok = true,
        steps = { { "java", ctx.file } },
        cwd = ctx.dir,
        label = "Java (java)",
    }
end

local function javascript_strategy(ctx)
    local project = not ctx.single_file and build.detect_node_project(ctx.dir) or nil
    if project and (project.scripts.start or project.scripts.dev) then
        if not build.is_executable(project.pm) then
            return {
                ok = false,
                err = ("package.json detected (%s), but `%s` is not installed or not in PATH."):format(
                    project.root,
                    project.pm
                ),
            }
        end
        local script = project.scripts.start and "start" or "dev"
        return {
            ok = true,
            steps = { { project.pm, "run", script } },
            cwd = project.root,
            label = ("JavaScript (%s run %s)"):format(project.pm, script),
        }
    end

    local runtime = build.find_executable({ "node", "bun", "deno" })
    if not runtime then
        return { ok = false, err = "No JavaScript runtime found in PATH (tried node, bun, deno)." }
    end
    local cmd = runtime == "deno" and { "deno", "run", ctx.file } or { runtime, ctx.file }
    return {
        ok = true,
        steps = { cmd },
        cwd = ctx.dir,
        label = "JavaScript (" .. runtime .. ")",
    }
end

local function typescript_strategy(ctx)
    local project = not ctx.single_file and build.detect_node_project(ctx.dir) or nil
    if project and (project.scripts.start or project.scripts.dev) then
        if not build.is_executable(project.pm) then
            return {
                ok = false,
                err = ("package.json detected (%s), but `%s` is not installed or not in PATH."):format(
                    project.root,
                    project.pm
                ),
            }
        end
        local script = project.scripts.dev and "dev" or "start"
        return {
            ok = true,
            steps = { { project.pm, "run", script } },
            cwd = project.root,
            label = ("TypeScript (%s run %s)"):format(project.pm, script),
        }
    end

    local runtime = build.find_executable({ "tsx", "bun", "deno", "node" })
    if not runtime then
        return { ok = false, err = "No TypeScript runtime found in PATH (tried tsx, bun, deno, node)." }
    end
    local cmd
    if runtime == "deno" then
        cmd = { "deno", "run", ctx.file }
    elseif runtime == "bun" then
        cmd = { "bun", "run", ctx.file }
    else
        cmd = { runtime, ctx.file }
    end
    return {
        ok = true,
        steps = { cmd },
        cwd = ctx.dir,
        label = "TypeScript (" .. runtime .. ")",
    }
end

local function go_strategy(ctx)
    if not build.is_executable("go") then
        return { ok = false, err = "Go toolchain (`go`) not found in PATH." }
    end
    local mod_root = not ctx.single_file and build.find_project_root(ctx.dir, { "go.mod", "go.work" }) or nil
    if mod_root then
        return {
            ok = true,
            steps = { { "go", "run", "." } },
            cwd = mod_root,
            label = "Go (go run .)",
        }
    end
    return {
        ok = true,
        steps = { { "go", "run", ctx.file } },
        cwd = ctx.dir,
        label = "Go (go run)",
    }
end

local function csharp_strategy(ctx)
    if not build.is_executable("dotnet") then
        return { ok = false, err = ".NET SDK (`dotnet`) not found in PATH." }
    end
    local proj_root = build.find_project_root(ctx.dir, { "*.csproj", "*.sln" })
    if not proj_root then
        return {
            ok = false,
            err = "No .csproj or .sln project found for this C# file (run `dotnet new console` to create one).",
        }
    end
    return {
        ok = true,
        steps = { { "dotnet", "run" } },
        cwd = proj_root,
        label = "C# (dotnet run)",
    }
end

local function kotlin_strategy(ctx)
    local gradle_root = not ctx.single_file
            and build.find_project_root(
                ctx.dir,
                { "build.gradle.kts", "build.gradle", "settings.gradle.kts", "settings.gradle" }
            )
        or nil
    if gradle_root then
        local gradlew = vim.fs.joinpath(gradle_root, "gradlew")
        local gradle = build.is_executable(gradlew) and gradlew or build.find_executable({ "gradle" })
        if not gradle then
            return { ok = false, err = "Gradle project detected, but neither `./gradlew` nor `gradle` is available." }
        end
        return {
            ok = true,
            steps = { { gradle, "run" } },
            cwd = gradle_root,
            label = "Kotlin (Gradle)",
        }
    end

    if not build.is_executable("kotlinc") then
        return { ok = false, err = "Kotlin compiler (`kotlinc`) not found in PATH." }
    end
    if not build.is_executable("java") then
        return { ok = false, err = "Java runtime (`java`) is required to run compiled Kotlin JARs." }
    end
    local out_jar = build.single_file_output(ctx.file, ".jar")
    return {
        ok = true,
        clean_paths = { out_jar },
        steps = {
            { "kotlinc", ctx.file, "-include-runtime", "-d", out_jar },
            { "java", "-jar", out_jar },
        },
        cwd = ctx.dir,
        label = "Kotlin (kotlinc)",
    }
end

local function php_strategy(ctx)
    if not build.is_executable("php") then
        return { ok = false, err = "PHP runtime (`php`) not found in PATH." }
    end
    return {
        ok = true,
        steps = { { "php", ctx.file } },
        cwd = ctx.dir,
        label = "PHP (php)",
    }
end

local function ruby_strategy(ctx)
    if not build.is_executable("ruby") then
        return { ok = false, err = "Ruby runtime (`ruby`) not found in PATH." }
    end
    local gem_root = not ctx.single_file and build.find_project_root(ctx.dir, { "Gemfile" }) or nil
    if gem_root and build.is_executable("bundle") then
        return {
            ok = true,
            steps = { { "bundle", "exec", "ruby", ctx.file } },
            cwd = gem_root,
            label = "Ruby (bundle exec ruby)",
        }
    end
    return {
        ok = true,
        steps = { { "ruby", ctx.file } },
        cwd = ctx.dir,
        label = "Ruby (ruby)",
    }
end

local function bash_strategy(ctx)
    local is_bash = ctx.ft == "bash"
        or ctx.file:match("%.bash$") ~= nil
        or (ctx.bufnr and vim.b[ctx.bufnr].is_bash == 1)
    if not is_bash then
        local lines = build.read_lines(ctx.file)
        if lines and lines[1] and lines[1]:match("^#!.*bash") then
            is_bash = true
        end
    end

    local shell = is_bash and build.find_executable({ "bash" }) or build.find_executable({ "bash", "sh" })
    if not shell then
        return { ok = false, err = "No POSIX/Bash shell (`bash` or `sh`) found in PATH." }
    end
    return {
        ok = true,
        steps = { { shell, ctx.file } },
        cwd = ctx.dir,
        label = shell == "bash" and "Bash" or "Shell (sh)",
    }
end

local function fish_strategy(ctx)
    if not build.is_executable("fish") then
        return { ok = false, err = "Fish shell (`fish`) not found in PATH." }
    end
    return {
        ok = true,
        steps = { { "fish", ctx.file } },
        cwd = ctx.dir,
        label = "Fish",
    }
end

local function zsh_strategy(ctx)
    if not build.is_executable("zsh") then
        return { ok = false, err = "Zsh shell (`zsh`) not found in PATH." }
    end
    return {
        ok = true,
        steps = { { "zsh", ctx.file } },
        cwd = ctx.dir,
        label = "Zsh",
    }
end

local function lua_strategy(ctx)
    local nvim = vim.v.progpath ~= "" and vim.v.progpath or "nvim"
    return {
        ok = true,
        steps = { { nvim, "-l", ctx.file } },
        cwd = ctx.dir,
        label = "Lua (nvim -l)",
    }
end

---@type table<string, fun(ctx: table): table>
M.strategies = {
    c = function(ctx)
        return c_or_cpp_strategy("c", ctx)
    end,
    cpp = function(ctx)
        return c_or_cpp_strategy("cpp", ctx)
    end,
    python = python_strategy,
    rust = rust_strategy,
    java = java_strategy,
    javascript = javascript_strategy,
    javascriptreact = javascript_strategy,
    typescript = typescript_strategy,
    typescriptreact = typescript_strategy,
    go = go_strategy,
    cs = csharp_strategy,
    kotlin = kotlin_strategy,
    php = php_strategy,
    ruby = ruby_strategy,
    sh = bash_strategy,
    bash = bash_strategy,
    fish = fish_strategy,
    zsh = zsh_strategy,
    lua = lua_strategy,
}

--- Resolve the execution plan for a buffer context.
---@param ctx { file: string, dir: string, ft: string, bufnr?: integer, single_file?: boolean, choice?: string }
---@return table
function M.resolve(ctx)
    local strategy = M.strategies[ctx.ft]
    if not strategy then
        return {
            ok = false,
            err = ("No runner configured for filetype `%s`."):format(ctx.ft ~= "" and ctx.ft or "<none>"),
        }
    end
    return strategy(ctx)
end

return M
