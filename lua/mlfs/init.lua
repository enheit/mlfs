-- MLFS - My Lovely File Selector
-- Main plugin entry point

local finder = require('mlfs.finder')

local M = {}

-- Plugin configuration
M.config = {
  -- Directories/patterns to exclude from search
  exclude_patterns = {
    'node_modules',
    '.git',
    'dist',
    'build',
    'target',
    '.next',
    'coverage',
  },
  -- Whether to show hidden files (files starting with .)
  show_hidden = true,
  -- Height of the picker window (in lines)
  window_height = 15,
}

-- Wire the defaults immediately so the finder works even if setup() is never
-- called; setup() only merges user overrides on top.
finder.config = M.config

-- Setup function
function M.setup(opts)
  M.config = vim.tbl_extend('force', M.config, opts or {})
  finder.config = M.config
end

-- Open file finder
function M.find()
  finder.open()
end

-- Create user commands
vim.api.nvim_create_user_command('MLFSFind', function()
  M.find()
end, {
  desc = 'Open MLFS file selector',
})

return M
