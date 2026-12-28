-- lua/config/build.lua
-- Shared project-root detection, manifest parsing, compiler/runtime lookup,
-- and asynchronous build execution for both runner.lua and debugging.lua.
-- Pure Lua for file parsing (zero synchronous shell calls).
local M = {}

local uv = vim.uv

--- Check whether a binary name or path is executable.
---@param bin string|nil
---@return boolean
function M.is_executable(bin)
    return type(bin) == "string" and bin ~= "" and vim.fn.executable(bin) == 1
end

--- Return the first executable binary from a candidate list.
---@param candidates (string|nil)[]
---@return string|nil
function M.find_executable(candidates)
    for _, bin in ipairs(candidates) do
        if M.is_executable(bin) then
            return bin
        end
    end
    return nil
end

--- Return true if `path` exists as a file or directory.
---@param path string
---@return boolean
function M.exists(path)
    return uv.fs_stat(path) ~= nil
end

--- Return true if `path` is a regular file (or symlink to one).
---@param path string
---@return boolean
function M.is_file(path)
    local st = uv.fs_stat(path)
    return st ~= nil and st.type == "file"
end

--- Read all lines from a text file in pure Lua.
---@param path string
---@return string[]|nil
function M.read_lines(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local lines = {}
    for line in f:lines() do
        lines[#lines + 1] = line
    end
    f:close()
    return lines
end

--- Read full file contents in pure Lua.
---@param path string
---@return string|nil
function M.read_file(path)
    local f = io.open(path, "r")
    if not f then
        return nil
    end
    local content = f:read("*a")
    f:close()
    return content
end

--- Return (and ensure) a dedicated cache directory outside source trees.
---@param subdir string
---@return string
function M.cache_dir(subdir)
    local dir = vim.fs.joinpath(vim.fn.stdpath("cache"), "nvim-runner", subdir)
    vim.fn.mkdir(dir, "p")
    return dir
end

--- Deterministic scratch output path in Neovim's cache directory.
---@param abs_file string
---@param ext? string
---@return string
function M.single_file_output(abs_file, ext)
    local stem = vim.fn.fnamemodify(abs_file, ":t:r"):gsub("[^%w_%-]", "_")
    local hash = vim.fn.sha256(abs_file):sub(1, 8)
    return vim.fs.joinpath(M.cache_dir("bin"), stem .. "_" .. hash .. (ext or ""))
end

--- Remove a stale single-file artifact if present.
---@param path string
function M.remove_stale(path)
    if path and M.exists(path) then
        pcall(uv.fs_unlink, path)
    end
end

-- ─── Root Detection (Git-bounded, never climbs into unrelated parents) ────

--- Find the enclosing `.git` root directory, if any.
---@param start_dir string
---@return string|nil
function M.find_git_root(start_dir)
    local cur = vim.fs.normalize(start_dir)
    while true do
        if M.exists(vim.fs.joinpath(cur, ".git")) then
            return cur
        end
        local parent = vim.fs.dirname(cur)
        if not parent or parent == cur then
            return nil
        end
        cur = parent
    end
end

--- Check if `dir` contains any marker (exact filename or `*.ext` suffix pattern).
---@param dir string
---@param markers string[]
---@return string|nil matched_name
local function dir_has_marker(dir, markers)
    for _, marker in ipairs(markers) do
        if marker:sub(1, 2) == "*." then
            local suffix = marker:sub(2) -- ".csproj"
            local handle = uv.fs_scandir(dir)
            if handle then
                while true do
                    local name = uv.fs_scandir_next(handle)
                    if not name then
                        break
                    end
                    if #name > #suffix and name:sub(-#suffix) == suffix then
                        return name
                    end
                end
            end
        elseif M.exists(vim.fs.joinpath(dir, marker)) then
            return marker
        end
    end
    return nil
end

--- Find the nearest project root containing any of `markers`.
--- If `start_dir` is inside a Git repo, searches upward up to (and including) the Git root.
--- If `start_dir` is NOT inside a Git repo, checks ONLY `start_dir` itself so unrelated
--- parent directories are never mistaken for a project root.
---@param start_dir string
---@param markers string[]
---@return string|nil root
---@return string|nil matched_marker
function M.find_project_root(start_dir, markers)
    local cur = vim.fs.normalize(start_dir)
    local git_root = M.find_git_root(cur)

    while true do
        local matched = dir_has_marker(cur, markers)
        if matched then
            return cur, matched
        end
        if not git_root or cur == git_root then
            return nil, nil
        end
        local parent = vim.fs.dirname(cur)
        if not parent or parent == cur then
            return nil, nil
        end
        cur = parent
    end
end

-- ─── C / C++ Project & Compiler Resolution ────────────────────────────────

local MAKE_MARKERS = { "Makefile", "makefile", "GNUmakefile" }
local CMAKE_MARKERS = { "CMakeLists.txt" }

---@return string|nil
function M.resolve_c_compiler()
    local candidates = {}
    if vim.env.CC and vim.env.CC ~= "" then
        candidates[#candidates + 1] = vim.env.CC
    end
    vim.list_extend(candidates, { "gcc", "clang", "cc" })
    return M.find_executable(candidates)
end

---@return string|nil
function M.resolve_cpp_compiler()
    local candidates = {}
    if vim.env.CXX and vim.env.CXX ~= "" then
        candidates[#candidates + 1] = vim.env.CXX
    end
    vim.list_extend(candidates, { "g++", "clang++", "c++" })
    return M.find_executable(candidates)
end

--- Detect C/C++ build system at or above `start_dir` (bounded by Git root).
--- Reports ambiguity if both Makefile and CMakeLists.txt exist in the same root
--- (excluding in-source CMake builds where CMakeCache.txt generated the Makefile).
---@param start_dir string
---@return { kind: "make"|"cmake"|"single_file"|"ambiguous", root: string, makefile?: string, options?: string[] }
function M.detect_c_cpp_project(start_dir)
    local make_root, make_file = M.find_project_root(start_dir, MAKE_MARKERS)
    local cmake_root = M.find_project_root(start_dir, CMAKE_MARKERS)

    if make_root and cmake_root then
        if make_root == cmake_root then
            if M.is_file(vim.fs.joinpath(cmake_root, "CMakeCache.txt")) then
                return { kind = "cmake", root = cmake_root }
            end
            return {
                kind = "ambiguous",
                root = make_root,
                makefile = make_file,
                options = { "make", "cmake" },
            }
        end
        -- Different depths in the same repository: prefer the more specific (deeper) root
        if #make_root > #cmake_root then
            return { kind = "make", root = make_root, makefile = make_file }
        end
        return { kind = "cmake", root = cmake_root }
    end

    if make_root then
        return { kind = "make", root = make_root, makefile = make_file }
    end
    if cmake_root then
        return { kind = "cmake", root = cmake_root }
    end
    return { kind = "single_file", root = vim.fs.normalize(start_dir) }
end

--- Find the Makefile path in `root`.
---@param root string
---@return string|nil
function M.find_makefile(root)
    for _, name in ipairs(MAKE_MARKERS) do
        local p = vim.fs.joinpath(root, name)
        if M.is_file(p) then
            return p
        end
    end
    return nil
end

--- Check whether the Makefile in `root` defines a `run:` target.
---@param root string
---@return boolean
function M.makefile_has_run_target(root)
    local path = M.find_makefile(root)
    local lines = path and M.read_lines(path) or nil
    if not lines then
        return false
    end
    for _, line in ipairs(lines) do
        if line:match("^run%s*:") then
            return true
        end
    end
    return false
end

--- Extract a static TARGET / BINARY / EXE name from a Makefile, if present.
---@param root string
---@return string|nil
function M.makefile_target(root)
    local path = M.find_makefile(root)
    local lines = path and M.read_lines(path) or nil
    if not lines then
        return nil
    end
    for _, line in ipairs(lines) do
        local name = line:match("^%s*TARGET%s*[:?]?=%s*([^#%s]+)")
            or line:match("^%s*BINARY%s*[:?]?=%s*([^#%s]+)")
            or line:match("^%s*EXE%s*[:?]?=%s*([^#%s]+)")
        if name and not name:find("%$[%({]") then
            return name
        end
    end
    return nil
end

--- Extract the primary executable target name from `CMakeLists.txt` in pure Lua.
--- Resolves `${PROJECT_NAME}` from `project(...)` when used.
---@param root string
---@return string|nil
function M.cmake_executable(root)
    local content = M.read_file(vim.fs.joinpath(root, "CMakeLists.txt"))
    if not content then
        return nil
    end
    -- Strip comments while preserving newlines
    local cleaned = content:gsub("#[^\n]*", "")
    local project_name = cleaned:match("[Pp][Rr][Oo][Jj][Ee][Cc][Tt]%s*%(%s*([%w_%-%.]+)")
    local target = cleaned:match("add_executable%s*%(%s*([^%s%)]+)")
    if not target then
        return nil
    end
    if target == "${PROJECT_NAME}" and project_name then
        return project_name
    end
    if target:find("%${") then
        return nil
    end
    return target
end

-- ─── Python Interpreter Resolution ────────────────────────────────────────

--- Resolve the best Python interpreter (active venv -> project .venv/venv -> system).
---@param start_dir string
---@return string|nil
function M.resolve_python(start_dir)
    if vim.env.VIRTUAL_ENV and vim.env.VIRTUAL_ENV ~= "" then
        local venv_py = vim.fs.joinpath(vim.env.VIRTUAL_ENV, "bin", "python")
        if M.is_executable(venv_py) then
            return venv_py
        end
    end

    local cur = vim.fs.normalize(start_dir)
    local git_root = M.find_git_root(cur)
    while true do
        for _, vdir in ipairs({ ".venv", "venv" }) do
            local candidate = vim.fs.joinpath(cur, vdir, "bin", "python")
            if M.is_executable(candidate) then
                return candidate
            end
        end
        if not git_root or cur == git_root then
            break
        end
        local parent = vim.fs.dirname(cur)
        if not parent or parent == cur then
            break
        end
        cur = parent
    end

    return M.find_executable({ "python3", "python" })
end

-- ─── Rust / Cargo Workspace Detection ─────────────────────────────────────

--- Parse `[package] name = "..."` from a Cargo.toml in pure Lua.
---@param cargo_toml string
---@return string|nil package_name
---@return boolean has_workspace
local function parse_cargo_toml(cargo_toml)
    local lines = M.read_lines(cargo_toml)
    if not lines then
        return nil, false
    end
    local section = nil
    local pkg_name = nil
    local has_workspace = false
    for _, raw in ipairs(lines) do
        local line = raw:gsub("#.*$", "")
        local header = line:match("^%s*%[([^%]]+)%]%s*$")
        if header then
            section = vim.trim(header)
            if section == "workspace" then
                has_workspace = true
            end
        elseif section == "package" and not pkg_name then
            local name = line:match('^%s*name%s*=%s*"([^"]+)"') or line:match("^%s*name%s*=%s*'([^']+)'")
            if name then
                pkg_name = name
            end
        end
    end
    return pkg_name, has_workspace
end

--- Detect Cargo crate and enclosing Cargo workspace (if any), bounded by Git root.
---@param start_dir string
---@return { crate_root: string, workspace_root: string, is_workspace: boolean, package: string|nil }|nil
function M.detect_cargo(start_dir)
    local crate_root = M.find_project_root(start_dir, { "Cargo.toml" })
    if not crate_root then
        return nil
    end

    local pkg_name, crate_is_ws = parse_cargo_toml(vim.fs.joinpath(crate_root, "Cargo.toml"))
    local ws_root = crate_is_ws and crate_root or nil

    -- Walk up to git_root to check for an enclosing workspace Cargo.toml
    local git_root = M.find_git_root(crate_root)
    local cur = crate_root
    while git_root and cur ~= git_root do
        local parent = vim.fs.dirname(cur)
        if not parent or parent == cur then
            break
        end
        cur = parent
        local toml = vim.fs.joinpath(cur, "Cargo.toml")
        if M.is_file(toml) then
            local _, is_ws = parse_cargo_toml(toml)
            if is_ws then
                ws_root = cur
            end
        end
    end

    return {
        crate_root = crate_root,
        workspace_root = ws_root or crate_root,
        is_workspace = ws_root ~= nil,
        package = pkg_name,
    }
end

-- ─── Java & Node Project Detection ────────────────────────────────────────

--- Detect Java project build system (Maven vs Gradle), reporting ambiguity if both exist.
---@param start_dir string
---@return { kind: "maven"|"gradle"|"single_file"|"ambiguous", root: string, options?: string[] }
function M.detect_java_project(start_dir)
    local mvn_root = M.find_project_root(start_dir, { "pom.xml" })
    local gradle_root =
        M.find_project_root(start_dir, { "build.gradle", "build.gradle.kts", "settings.gradle", "settings.gradle.kts" })

    if mvn_root and gradle_root then
        if mvn_root == gradle_root then
            return { kind = "ambiguous", root = mvn_root, options = { "maven", "gradle" } }
        end
        if #mvn_root > #gradle_root then
            return { kind = "maven", root = mvn_root }
        end
        return { kind = "gradle", root = gradle_root }
    end

    if mvn_root then
        return { kind = "maven", root = mvn_root }
    end
    if gradle_root then
        return { kind = "gradle", root = gradle_root }
    end
    return { kind = "single_file", root = vim.fs.normalize(start_dir) }
end

--- Detect Node/JS/TS project metadata (`package.json` + lockfile package manager).
---@param start_dir string
---@return { root: string, pm: string, scripts: table<string, string> }|nil
function M.detect_node_project(start_dir)
    local root = M.find_project_root(start_dir, { "package.json" })
    if not root then
        return nil
    end
    local raw = M.read_file(vim.fs.joinpath(root, "package.json"))
    if not raw then
        return nil
    end
    local ok, pkg = pcall(vim.json.decode, raw)
    if not ok or type(pkg) ~= "table" then
        return nil
    end

    local pm = "npm"
    if M.is_file(vim.fs.joinpath(root, "pnpm-lock.yaml")) then
        pm = "pnpm"
    elseif M.is_file(vim.fs.joinpath(root, "yarn.lock")) then
        pm = "yarn"
    elseif M.is_file(vim.fs.joinpath(root, "bun.lockb")) or M.is_file(vim.fs.joinpath(root, "bun.lock")) then
        pm = "bun"
    end

    return {
        root = root,
        pm = pm,
        scripts = type(pkg.scripts) == "table" and pkg.scripts or {},
    }
end

-- ─── Asynchronous Build Execution (Shared with DAP) ───────────────────────

--- Populate Neovim's quickfix list with build diagnostics and open it.
---@param title string
---@param output string
function M.report_build_error(title, output)
    local lines = vim.split(output or "", "\n", { trimempty = false })
    if #lines == 0 or (#lines == 1 and lines[1] == "") then
        lines = { title .. " failed with no compiler output." }
    end
    vim.fn.setqflist({}, " ", {
        title = title,
        lines = lines,
    })
    pcall(vim.cmd, "copen")
    vim.notify("[build] " .. title .. " failed — see quickfix list", vim.log.levels.ERROR)
end

--- Run one or more build steps sequentially without blocking Neovim (`vim.system`).
---@param spec { label: string, cwd: string, steps: string[][], on_success: fun(last_res: vim.SystemCompleted): any }
---@param callback fun(ok: boolean, result: any, output: string)
function M.run_steps_async(spec, callback)
    local idx = 1
    local accumulated = {}

    local function next_step()
        local argv = spec.steps[idx]
        if not argv then
            callback(true, nil, table.concat(accumulated, "\n"))
            return
        end

        local ok_spawn, err_spawn = pcall(vim.system, argv, { cwd = spec.cwd, text = true }, function(res)
            vim.schedule(function()
                if res.stdout and res.stdout ~= "" then
                    accumulated[#accumulated + 1] = res.stdout
                end
                if res.stderr and res.stderr ~= "" then
                    accumulated[#accumulated + 1] = res.stderr
                end

                if res.code ~= 0 then
                    local out = table.concat(accumulated, "\n")
                    M.report_build_error(spec.label, out)
                    callback(false, nil, out)
                    return
                end

                if idx == #spec.steps then
                    local val = spec.on_success and spec.on_success(res) or nil
                    callback(true, val, table.concat(accumulated, "\n"))
                else
                    idx = idx + 1
                    next_step()
                end
            end)
        end)

        if not ok_spawn then
            vim.schedule(function()
                local msg = tostring(err_spawn)
                M.report_build_error(spec.label, msg)
                callback(false, nil, msg)
            end)
        end
    end

    next_step()
end

--- Parse `cargo build --message-format=json` stdout into executable artifact paths.
---@param stdout string
---@return string[]
function M.parse_cargo_executables(stdout)
    local bins = {}
    local seen = {}
    for _, line in ipairs(vim.split(stdout or "", "\n", { trimempty = true })) do
        local ok, obj = pcall(vim.json.decode, line)
        if ok and type(obj) == "table" and obj.reason == "compiler-artifact" then
            local exe = obj.executable
            local is_test = type(obj.profile) == "table" and obj.profile.test == true
            if type(exe) == "string" and exe ~= "" and not is_test and not seen[exe] then
                seen[exe] = true
                bins[#bins + 1] = exe
            end
        end
    end
    return bins
end

return M
