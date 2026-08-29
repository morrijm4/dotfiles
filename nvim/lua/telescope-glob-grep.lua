-- Adds a persistent include/exclude glob field to live_grep and find_files.
--
-- The globs render on the prompt window's top border (Telescope's own reserved
-- space) rather than a floating box, so nothing overlaps the results list and
-- Telescope handles all resize/layout. Press <C-g> in the picker to edit them;
-- editing re-runs the picker scoped to the new globs.
--
-- Each picker keeps its own glob set, persisted to disk (unlike
-- telescope-session's in-memory prompt) so it survives nvim restarts. rg globs
-- use ! to negate, e.g.
--   *.lua        include only lua files
--   !*_test.lua  exclude test files
-- Separate patterns with commas or spaces.

local builtin = require('telescope.builtin')
local actions = require('telescope.actions')
local action_state = require('telescope.actions.state')

local function read_store(path)
    local f = io.open(path, 'r')
    if not f then return '' end
    local line = (f:read('*l') or ''):gsub('%s+$', '')
    f:close()
    return line
end

-- Build a glob-aware wrapper around a telescope.builtin picker. `apply` injects
-- the glob tokens into opts in whatever form that picker's command expects.
local function make(name, label, apply)
    local store = vim.fn.stdpath('data') .. '/mm-grep-globs-' .. name .. '.txt'
    local globs = read_store(store)
    local reopen -- the outermost wrapped picker, set from init.lua

    local function save(value)
        globs = (value or ''):gsub('%s+$', '')
        local f = io.open(store, 'w')
        if f then
            f:write(globs .. '\n')
            f:close()
        end
    end

    local function tokens()
        local t = {}
        for tok in globs:gmatch('[^%s,]+') do
            t[#t + 1] = tok
        end
        return t
    end

    local function picker(opts)
        opts = opts or {}
        apply(opts, tokens())
        opts.prompt_title = globs == ''
            and (label .. ' — <C-g> to set globs')
            or (label .. ' — globs: ' .. globs)

        local prev_attach = opts.attach_mappings
        opts.attach_mappings = function(prompt_bufnr, map)
            map({ 'i', 'n' }, '<C-g>', function()
                local p = action_state.get_current_picker(prompt_bufnr)
                local prompt = p and p:_get_prompt() or ''
                actions.close(prompt_bufnr)
                vim.ui.input({ prompt = 'Globs (comma-sep, ! to exclude): ', default = globs }, function(input)
                    if input == nil then return end
                    save(input)
                    ;(reopen or picker)({ default_text = prompt })
                end)
            end)

            if prev_attach then
                return prev_attach(prompt_bufnr, map)
            end
            return true
        end

        return builtin[name](opts)
    end

    return {
        picker = picker,
        set_reopen = function(fn) reopen = fn end,
    }
end

-- live_grep scopes its rg via additional_args.
local live = make('live_grep', 'Live grep', function(opts, toks)
    local args = {}
    for _, tok in ipairs(toks) do
        args[#args + 1] = '--glob'
        args[#args + 1] = tok
    end
    opts.additional_args = function() return args end
end)

-- find_files has no additional_args, so when globs are set we drive it with
-- `rg --files -g <tok>` (same !-negation semantics as live_grep). With no
-- globs, leave find_command unset so it uses its stock backend.
local files = make('find_files', 'Find files', function(opts, toks)
    if #toks == 0 then return end
    local cmd = { 'rg', '--files', '--color', 'never', '--hidden', '--glob', '!**/.git/*' }
    for _, tok in ipairs(toks) do
        cmd[#cmd + 1] = '-g'
        cmd[#cmd + 1] = tok
    end
    opts.find_command = cmd
end)

return {
    live_grep = live.picker,
    find_files = files.picker,
    -- Point <C-g>'s reopen at the outermost wrapper (e.g. the remember() one)
    -- so re-runs preserve session behavior. find_files isn't remember-wrapped,
    -- so its reopen defaults to the inner picker (prompt preserved via default_text).
    set_reopen = live.set_reopen,
}
