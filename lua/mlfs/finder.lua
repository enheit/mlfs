-- File finder with a custom bottom-split UI.
--
-- Listing runs as an argv-list spawn (no shell), so hostile directory or file
-- names can never be interpreted as commands. Matching runs in-process via the
-- native matcher on each (debounced) keystroke -- no per-keystroke subprocess.

local ui = require('mlfs.ui')
local fuzzy = require('mlfs.fuzzy')

local M = {}

M.config = {}

local uv = vim.uv or vim.loop

local DEBOUNCE_MS = 50

local file_cache = {
  files = {},
  root = nil,
}

-- Last filter run. Extending the previous query can only narrow its result
-- set, so those results become the candidate list for the next keystroke
-- (scores are per-item, so ranking is identical to a full-list match).
-- Invalidated whenever file_cache.files is replaced.
local last = { query = nil, strs = nil }

local scan_gen = 0

-- Project root: the top of the git repository containing the current working
-- directory, so opening the picker anywhere inside a monorepo always searches
-- from the repo root. Falls back to the cwd outside of a git repo.
local function get_project_root()
  local cwd = vim.fn.getcwd()
  return vim.fs.root(cwd, '.git') or cwd
end

-- Build the file-listing command as an argv list (never a shell string).
-- Each exclude pattern is its own argument, so it cannot break out into a shell.
local function build_file_list_argv()
  local excludes = M.config.exclude_patterns or {}

  if vim.fn.executable('fd') == 1 then
    local argv = { 'fd', '--type', 'f', '--color', 'never' }
    if M.config.show_hidden then
      argv[#argv + 1] = '--hidden'
    end
    for _, pattern in ipairs(excludes) do
      argv[#argv + 1] = '--exclude'
      argv[#argv + 1] = pattern
    end
    return argv
  end

  -- Fallback: find. Prune excluded directories by name so their trees are
  -- never traversed at all.
  local argv = { 'find', '.' }
  if #excludes > 0 then
    argv[#argv + 1] = '-type'
    argv[#argv + 1] = 'd'
    argv[#argv + 1] = '('
    for i, pattern in ipairs(excludes) do
      if i > 1 then
        argv[#argv + 1] = '-o'
      end
      argv[#argv + 1] = '-name'
      argv[#argv + 1] = pattern
    end
    argv[#argv + 1] = ')'
    argv[#argv + 1] = '-prune'
    argv[#argv + 1] = '-o'
  end
  argv[#argv + 1] = '-type'
  argv[#argv + 1] = 'f'
  argv[#argv + 1] = '-print'
  return argv
end

-- Strip the './' prefix that find produces, in place.
local function normalize(lines)
  for i, line in ipairs(lines) do
    if line:sub(1, 2) == './' then
      lines[i] = line:sub(3)
    end
  end
  return lines
end

-- Scan the project asynchronously; the picker opens instantly and results
-- stream in when the scan finishes. A newer scan supersedes an in-flight one.
local function scan(root, on_done)
  scan_gen = scan_gen + 1
  local gen = scan_gen
  local argv = build_file_list_argv()
  vim.system(argv, { text = true, cwd = root }, function(obj)
    local files = normalize(vim.split(obj.stdout or '', '\n', { plain = true, trimempty = true }))
    vim.schedule(function()
      if gen ~= scan_gen then
        return
      end
      file_cache.files = files
      file_cache.root = root
      last.query, last.strs = nil, nil
      on_done(files)
    end)
  end)
end

-- Run the matcher against the current query and render (no debounce).
local function do_update()
  if not ui.is_open() then
    return
  end
  local query = ui.get_query()
  local candidates = file_cache.files
  if last.strs and last.query and last.query ~= ''
      and query:sub(1, #last.query) == last.query then
    candidates = last.strs
  end
  local results, positions = fuzzy.filter(query, candidates)
  last.query, last.strs = query, results
  ui.set_results(results, positions, #file_cache.files)
end

-- Debounced update: a burst of keystrokes collapses to a single filter after a
-- short pause, scheduled off the input path so typing never blocks. One timer
-- lives for the module's lifetime; restarting it is the debounce.
local debounce_timer = uv.new_timer()
local debounce_pending = false

local on_debounce = vim.schedule_wrap(function()
  if debounce_pending then
    debounce_pending = false
    do_update()
  end
end)

local function update_results()
  -- Renders modify the buffer and re-fire TextChanged; only an actual edit of
  -- the prompt line warrants a re-filter (this also keeps j/k selection moves
  -- from scheduling a filter that would snap the selection back to the top).
  if ui.get_query() == last.query then
    return
  end
  debounce_pending = true
  debounce_timer:stop()
  debounce_timer:start(DEBOUNCE_MS, 0, on_debounce)
end

-- Apply any pending debounced update immediately (used before selecting).
local function flush()
  if debounce_pending then
    debounce_pending = false
    do_update()
  end
end

-- Open the selected file. Listed paths are relative to the scanned project
-- root (which may differ from the cwd), so join them back onto that root.
local function open_selected()
  flush()
  local selected = ui.get_selected()
  if not selected then
    return -- no results: keep the picker open (no-op), matching telescope
  end
  local root = file_cache.root
  ui.close()
  local path = root and vim.fs.joinpath(root, selected) or selected
  vim.cmd('edit ' .. vim.fn.fnameescape(vim.fn.fnamemodify(path, ':.')))
end

local function setup_keymaps(buf)
  local opts = { noremap = true, silent = true, buffer = buf }

  -- Insert mode: type the query. Esc drops to normal mode for j/k navigation.
  vim.keymap.set('i', '<Esc>', function() vim.cmd('stopinsert') end, opts)
  vim.keymap.set('i', '<C-c>', function()
    ui.close()
    vim.cmd('stopinsert')
  end, opts)
  vim.keymap.set('i', '<CR>', function()
    vim.cmd('stopinsert')
    open_selected()
  end, opts)
  vim.keymap.set('i', '<C-n>', ui.select_next, opts)
  vim.keymap.set('i', '<C-p>', ui.select_prev, opts)
  vim.keymap.set('i', '<Down>', ui.select_next, opts)
  vim.keymap.set('i', '<Up>', ui.select_prev, opts)

  -- Normal mode: j/k navigate, Enter opens, q/Esc close, i/a resume typing.
  vim.keymap.set('n', 'j', ui.select_next, opts)
  vim.keymap.set('n', 'k', ui.select_prev, opts)
  vim.keymap.set('n', '<Down>', ui.select_next, opts)
  vim.keymap.set('n', '<Up>', ui.select_prev, opts)
  vim.keymap.set('n', '<CR>', open_selected, opts)
  vim.keymap.set('n', 'q', ui.close, opts)
  vim.keymap.set('n', '<Esc>', ui.close, opts)
end

local function setup_autocmds(buf)
  local augroup = vim.api.nvim_create_augroup('MLFSPicker', { clear = true })

  vim.api.nvim_create_autocmd({ 'TextChangedI', 'TextChanged' }, {
    group = augroup,
    buffer = buf,
    callback = update_results,
  })
end

function M.open()
  if vim.fn.has('nvim-0.10') ~= 1 then
    vim.notify('MLFS requires Neovim 0.10+', vim.log.levels.ERROR)
    return
  end

  local root = get_project_root()

  local buf, win = ui.open(M.config.window_height)
  if not buf or not win then
    vim.notify('MLFS: failed to open picker', vim.log.levels.ERROR)
    return
  end

  setup_keymaps(buf)
  setup_autocmds(buf)

  -- A stale refinement cache must never leak into this session.
  last.query, last.strs = nil, nil

  -- Render cached results instantly when we have them for this root; a fresh
  -- scan always runs in the background so newly created files show up without
  -- any manual refresh step.
  if file_cache.root == root and #file_cache.files > 0 then
    do_update()
  else
    file_cache.files = {}
    file_cache.root = nil
    ui.set_status('Scanning files...')
  end

  scan(root, function(files)
    if not ui.is_open() then
      return
    end
    if #files == 0 then
      vim.notify('MLFS: no files found in ' .. root, vim.log.levels.WARN)
    end
    -- Re-filter against whatever the user has typed while the scan ran.
    do_update()
  end)

  vim.cmd('startinsert!')
end

return M
