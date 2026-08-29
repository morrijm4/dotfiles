-- Remembers each Telescope picker's last prompt text for the current Neovim
-- session and re-seeds it as default_text when that picker is reopened.
-- In-memory only: state is held in a Lua table and resets when nvim exits.
--
-- Why re-seed the prompt instead of telescope's cache_picker/resume: resume
-- also restores the cached result list, so find_files would keep showing a
-- stale file list and miss files created later in the session.

local M = {}

local saved = {}

-- Current visual selection as text, or nil if not in visual mode. Uses
-- getregion so it reads the live selection while the mapping is still in
-- visual mode (marks '< '> aren't set until visual mode is left).
local function visual_selection()
    local mode = vim.fn.mode()
    if mode ~= 'v' and mode ~= 'V' and mode ~= '\22' then
        return nil
    end
    local ok, region = pcall(vim.fn.getregion, vim.fn.getpos('v'), vim.fn.getpos('.'), { type = mode })
    if not ok then
        return nil
    end
    local text = table.concat(region, '\n')
    if text == '' then
        return nil
    end
    return text
end

-- Backslash-escape rg/rust-regex metacharacters so a raw selection is matched
-- literally. Only needed for pickers whose prompt is a regex (e.g. live_grep).
local function escape_regex(text)
    return (text:gsub('[%(%)%.%+%*%?%[%]%^%${}|\\]', '\\%0'))
end

-- Wrap a telescope.builtin picker so its prompt text persists for the session.
-- cfg.escape: escape regex metachars in a visual-mode seed (prompt is a regex).
function M.remember(name, picker, cfg)
    cfg = cfg or {}
    return function(opts)
        opts = opts or {}

        -- Opened from visual mode: seed the highlighted text and drop any
        -- remembered prompt so the selection wins over the stale value.
        local selection = visual_selection()
        if selection and opts.default_text == nil then
            saved[name] = nil
            opts.default_text = cfg.escape and escape_regex(selection) or selection
        end

        if saved[name] ~= nil and opts.default_text == nil then
            opts.default_text = saved[name]
        end

        local user_attach = opts.attach_mappings
        opts.attach_mappings = function(prompt_bufnr, map)
            vim.api.nvim_create_autocmd('BufLeave', {
                buffer = prompt_bufnr,
                once = true,
                callback = function()
                    local action_state = require('telescope.actions.state')
                    local ok, prompt = pcall(function()
                        return action_state.get_current_picker(prompt_bufnr):_get_prompt()
                    end)
                    if ok then
                        saved[name] = prompt
                    end
                end,
            })
            if user_attach then
                return user_attach(prompt_bufnr, map)
            end
            return true
        end

        return picker(opts)
    end
end

return M
