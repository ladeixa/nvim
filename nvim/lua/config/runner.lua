-- lua/config/runner.lua
-- Asynchronous multi-language execution and terminal/process lifecycle manager.
-- Uses module-local state (zero vim.g globals), direct argv arrays (zero `sh -c`),
-- and Neovim's non-deprecated jobstart(argv, { term = true }) PTY API.
local build = require("config.build")
local languages = require("config.languages")

local M = {}

local state = {
    win = nil,
    buf = nil,
    job_id = nil,
    run_id = 0,
    running = false,
    last_exit_code = nil,
    last_label = nil,
}

local function is_job_running(job_id)
    return job_id ~= nil and job_id > 0 and vim.fn.jobwait({ job_id }, 0)[1] == -1
end

--- Update the runner window's winbar with current status.
---@param text string
local function set_winbar(text)
    if state.win and vim.api.nvim_win_is_valid(state.win) then
        pcall(vim.api.nvim_set_option_value, "winbar", " " .. text, { win = state.win })
    end
end

--- Ensure the source buffer is a normal file on disk with no unsaved modifications.
---@param bufnr integer
---@return boolean ok
---@return string|nil err
function M.ensure_saved(bufnr)
    if vim.bo[bufnr].buftype ~= "" then
        return false, "Current buffer is not a normal file."
    end

    local name = vim.api.nvim_buf_get_name(bufnr)
    if name == "" then
        return false, "Buffer has no file path. Save it with `:w <filename>` before running."
    end

    if vim.bo[bufnr].modified then
        if not vim.bo[bufnr].modifiable or vim.bo[bufnr].readonly then
            return false, "Buffer is modified and readonly; cannot save before running."
        end
        local ok, err = pcall(vim.api.nvim_buf_call, bufnr, function()
            vim.cmd("silent update")
        end)
        if not ok or vim.bo[bufnr].modified then
            return false, "Failed to save modified buffer before running: " .. tostring(err or "unknown error")
        end
    end

    return true, nil
end

--- Stop the currently running job (if any) and invalidate any pending multi-step continuation.
function M.stop()
    state.run_id = state.run_id + 1
    if is_job_running(state.job_id) then
        pcall(vim.fn.jobstop, state.job_id)
    end
    state.running = false
    if state.last_label then
        set_winbar(state.last_label .. " [stopped]")
    end
end

--- Stop any running job, close the runner split, and wipe its terminal buffer.
function M.close()
    M.stop()
    local win, buf = state.win, state.buf
    state.win = nil
    state.buf = nil
    state.job_id = nil

    if win and vim.api.nvim_win_is_valid(win) then
        pcall(vim.api.nvim_win_close, win, true)
    end
    if buf and vim.api.nvim_buf_is_valid(buf) then
        pcall(vim.api.nvim_buf_delete, buf, { force = true })
    end
end

--- Toggle focus between the active source window and the runner terminal split.
function M.toggle_focus()
    if state.win and vim.api.nvim_win_is_valid(state.win) then
        if vim.api.nvim_get_current_win() == state.win then
            vim.cmd("wincmd p")
        else
            vim.api.nvim_set_current_win(state.win)
        end
    else
        vim.notify("[runner] No runner terminal open — press <F5> or <leader>rr first.", vim.log.levels.WARN)
    end
end

--- Read-only snapshot of runner state (useful for diagnostics and tests).
---@return table
function M.status()
    return {
        win = state.win,
        buf = state.buf,
        job_id = state.job_id,
        running = state.running or is_job_running(state.job_id),
        last_exit_code = state.last_exit_code,
        last_label = state.last_label,
    }
end

--- Normalize a step descriptor to `{ argv: string[], require_executable?: string }`.
---@param step string[] | { argv: string[], require_executable?: string }
---@return { argv: string[], require_executable?: string }
local function normalize_step(step)
    if type(step.argv) == "table" then
        return step
    end
    return { argv = step }
end

--- Launch step `step_idx` of `plan.steps` inside the runner split window without invoking a shell.
---@param plan table
---@param step_idx integer
---@param run_id integer
---@param src_win integer
---@return integer job_id
---@return integer|nil buf
local function launch_step(plan, step_idx, run_id, src_win)
    local step = normalize_step(plan.steps[step_idx])
    if step.require_executable and not build.is_executable(step.require_executable) then
        state.running = false
        state.last_exit_code = 0
        set_winbar(plan.label .. " [build complete]")
        return 0, state.buf
    end

    local old_buf = state.buf
    local new_buf = vim.api.nvim_create_buf(false, true)
    vim.bo[new_buf].bufhidden = "wipe"

    if state.win and vim.api.nvim_win_is_valid(state.win) then
        vim.api.nvim_win_set_buf(state.win, new_buf)
    else
        vim.cmd("botright 12split")
        state.win = vim.api.nvim_get_current_win()
        vim.api.nvim_win_set_buf(state.win, new_buf)
    end

    if old_buf and old_buf ~= new_buf and vim.api.nvim_buf_is_valid(old_buf) then
        pcall(vim.api.nvim_buf_delete, old_buf, { force = true })
    end

    state.buf = new_buf

    local total_steps = #plan.steps
    local step_tag = total_steps > 1 and (" [" .. step_idx .. "/" .. total_steps .. "]") or ""
    local job_id = -1
    local spawn_err = nil

    vim.api.nvim_win_call(state.win, function()
        vim.wo[state.win].number = false
        vim.wo[state.win].relativenumber = false
        vim.wo[state.win].signcolumn = "no"
        vim.wo[state.win].winfixheight = true

        local ok_start, res = pcall(vim.fn.jobstart, step.argv, {
            term = true,
            cwd = plan.cwd,
            on_exit = function(id, code)
                vim.schedule(function()
                    if state.run_id ~= run_id or state.job_id ~= id then
                        return
                    end

                    if code == 0 and step_idx < total_steps then
                        local next_step = normalize_step(plan.steps[step_idx + 1])
                        if next_step.require_executable and not build.is_executable(next_step.require_executable) then
                            state.running = false
                            state.last_exit_code = 0
                            set_winbar(plan.label .. " [exit 0]")
                            return
                        end
                        launch_step(plan, step_idx + 1, run_id, src_win)
                        return
                    end

                    state.running = false
                    state.last_exit_code = code
                    local status_str = code == 0 and "[exit 0]" or ("[exit " .. code .. "]")
                    set_winbar(plan.label .. " " .. status_str)
                end)
            end,
        })
        if ok_start then
            job_id = res
        else
            spawn_err = tostring(res)
        end
    end)

    if vim.api.nvim_win_is_valid(src_win) and src_win ~= state.win then
        vim.api.nvim_set_current_win(src_win)
    end

    if job_id <= 0 then
        state.running = false
        state.last_exit_code = 1
        local msg = "Failed to start process for " .. plan.label .. (spawn_err and (": " .. spawn_err) or "")
        vim.notify("[runner] " .. msg, vim.log.levels.ERROR)
        set_winbar(plan.label .. " [failed]")
        return job_id, new_buf
    end

    state.job_id = job_id
    state.running = true
    set_winbar(plan.label .. step_tag .. " [running]")
    return job_id, new_buf
end

--- Run the current file or project asynchronously in the dedicated runner split.
---@param opts? { single_file?: boolean, choice?: string, bufnr?: integer, non_interactive?: boolean }
---@return table result
function M.run(opts)
    opts = opts or {}

    -- Normalize mode if triggered from insert or terminal mode
    local mode = vim.api.nvim_get_mode().mode
    if mode:sub(1, 1) == "i" or mode:sub(1, 1) == "t" then
        vim.cmd("stopinsert")
    end

    -- If invoked while focused on the runner terminal, jump back to the code window first
    if not opts.bufnr and state.win and vim.api.nvim_get_current_win() == state.win then
        vim.cmd("wincmd p")
    end

    local src_win = vim.api.nvim_get_current_win()
    local src_buf = opts.bufnr or vim.api.nvim_get_current_buf()

    local saved, save_err = M.ensure_saved(src_buf)
    if not saved then
        vim.notify("[runner] " .. save_err, vim.log.levels.ERROR)
        return { ok = false, err = save_err }
    end

    local abs_file = vim.api.nvim_buf_get_name(src_buf)
    local plan = languages.resolve({
        file = abs_file,
        dir = vim.fs.dirname(abs_file),
        ft = vim.bo[src_buf].filetype,
        bufnr = src_buf,
        single_file = opts.single_file == true,
        choice = opts.choice,
    })

    if plan.ambiguous then
        vim.notify("[runner] " .. plan.message, vim.log.levels.WARN)
        if not opts.non_interactive then
            vim.ui.select(plan.options, { prompt = plan.message }, function(choice)
                if choice then
                    M.run(vim.tbl_extend("force", opts, { choice = choice }))
                end
            end)
        end
        return plan
    end

    if not plan.ok then
        vim.notify("[runner] " .. plan.err, vim.log.levels.ERROR)
        return plan
    end

    -- Terminate previous process and remove stale single-file artifacts in pure Lua
    M.stop()
    if type(plan.clean_paths) == "table" then
        for _, p in ipairs(plan.clean_paths) do
            build.remove_stale(p)
        end
    end

    local run_id = state.run_id
    state.last_label = plan.label
    state.last_exit_code = nil

    local job_id, buf = launch_step(plan, 1, run_id, src_win)
    if job_id <= 0 then
        return { ok = false, err = "Failed to start process for " .. plan.label }
    end

    return {
        ok = true,
        job_id = job_id,
        buf = buf,
        win = state.win,
        plan = plan,
    }
end

return M
