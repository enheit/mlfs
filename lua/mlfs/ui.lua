-- UI management for the custom picker.
--
-- Layout: line 0 is the prompt (the user types here); lines 1.. are a *window*
-- into the ranked results. The buffer never holds more result lines than fit on
-- screen -- we "scroll" by re-rendering a different slice -- so the selection is
-- always visible and the cursor can stay pinned to the prompt line.

local M = {}

local ns = vim.api.nvim_create_namespace('mlfs')
local AUGROUP = 'MLFSUi'

-- Width of the selection caret / leading padding on each result line.
local PREFIX = '  '
local SEL_PREFIX = '> '
local PREFIX_W = #PREFIX

local state = {
  buf = nil,
  win = nil,
  height = 15,
  selected_index = 1,
  top = 1, -- index of the first result currently rendered
  results = {},
  positions = {},
  total = 0,
  status = nil, -- transient status line (e.g. "Scanning...") shown when no results
}

-- Reset the view to a fresh (or given) result set.
local function reset_view(results, positions, total, status)
  state.results = results or {}
  state.positions = positions or {}
  state.total = total or 0
  state.status = status
  state.selected_index = 1
  state.top = 1
end

-- Get a color from a highlight group.
local function get_hl_color(group, attr)
  local ok, hl = pcall(vim.api.nvim_get_hl, 0, { name = group, link = false })
  if ok and hl[attr] then
    return string.format('#%06x', hl[attr])
  end
  return nil
end

-- Define highlight groups from the current theme. Called on open and whenever
-- the colorscheme changes while the picker is open, so this is the single
-- source of truth for MLFS highlight groups.
local function setup_highlights()
  vim.api.nvim_set_hl(0, 'MLFSPrompt', {
    fg = get_hl_color('Question', 'fg') or get_hl_color('Title', 'fg'),
    bold = true,
  })

  local selection_bg = get_hl_color('PmenuSel', 'bg')
    or get_hl_color('Visual', 'bg')
    or get_hl_color('CursorLine', 'bg')
  local selection_fg = get_hl_color('PmenuSel', 'fg')
    or get_hl_color('Normal', 'fg')
  if selection_bg then
    vim.api.nvim_set_hl(0, 'MLFSSelection', { bg = selection_bg, fg = selection_fg, bold = true })
  else
    vim.api.nvim_set_hl(0, 'MLFSSelection', { link = 'CursorLine' })
  end

  vim.api.nvim_set_hl(0, 'MLFSMatch', {
    fg = get_hl_color('IncSearch', 'fg') or get_hl_color('String', 'fg'),
    bg = get_hl_color('IncSearch', 'bg'),
    bold = true,
  })

  vim.api.nvim_set_hl(0, 'MLFSCount', { link = 'Comment' })
end

-- Byte range [start, stop) of the p-th character (0-indexed) of text.
local function char_byte_range(text, p)
  if not text:find('[\128-\255]') then
    if p < 0 or p >= #text then
      return nil
    end
    return p, p + 1 -- pure ASCII: byte index == char index
  end
  local nchars = vim.fn.strchars(text)
  if p < 0 or p >= nchars then
    return nil
  end
  return vim.str_byteindex(text, p), vim.str_byteindex(text, p + 1)
end

-- Draw result lines (lines 1..) and all decorations from current state.
-- Never touches line 0 (the prompt), so it can't fight the typist.
local function render()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return
  end

  local nres = #state.results
  local visible = math.max(1, state.height - 1)

  -- Clamp selection into range.
  if state.selected_index < 1 then
    state.selected_index = 1
  end
  if state.selected_index > nres then
    state.selected_index = math.max(1, nres)
  end

  -- Scroll the window slice so the selection stays visible.
  if state.selected_index < state.top then
    state.top = state.selected_index
  elseif state.selected_index > state.top + visible - 1 then
    state.top = state.selected_index - visible + 1
  end
  if state.top < 1 then
    state.top = 1
  end

  local lines = {}
  local first = state.top
  local last = math.min(nres, state.top + visible - 1)
  if nres == 0 then
    lines[1] = PREFIX .. (state.status or 'No matches found')
  else
    for i = first, last do
      local caret = (i == state.selected_index) and SEL_PREFIX or PREFIX
      lines[#lines + 1] = caret .. state.results[i]
    end
  end

  vim.bo[state.buf].modifiable = true
  vim.api.nvim_buf_set_lines(state.buf, 1, -1, false, lines)

  vim.api.nvim_buf_clear_namespace(state.buf, ns, 0, -1)

  -- Prompt decorations: "> " prefix and match count, drawn as virtual text so
  -- they are never part of the typed query.
  vim.api.nvim_buf_set_extmark(state.buf, ns, 0, 0, {
    virt_text = { { SEL_PREFIX, 'MLFSPrompt' } },
    virt_text_pos = 'inline',
    right_gravity = false,
  })
  vim.api.nvim_buf_set_extmark(state.buf, ns, 0, 0, {
    virt_text = { { string.format('%d/%d ', nres, state.total), 'MLFSCount' } },
    virt_text_pos = 'right_align',
  })

  if nres > 0 then
    for i = first, last do
      local bufline = i - state.top + 1 -- line 0 is the prompt
      local text = state.results[i]

      if i == state.selected_index then
        vim.api.nvim_buf_set_extmark(state.buf, ns, bufline, 0, {
          end_row = bufline,
          end_col = #SEL_PREFIX + #text,
          hl_group = 'MLFSSelection',
          hl_eol = true,
          priority = 100,
        })
      end

      local pos = state.positions[i]
      if pos then
        for _, p in ipairs(pos) do
          local sb, eb = char_byte_range(text, p)
          if sb then
            vim.api.nvim_buf_set_extmark(state.buf, ns, bufline, sb + PREFIX_W, {
              end_row = bufline,
              end_col = eb + PREFIX_W,
              hl_group = 'MLFSMatch',
              priority = 200,
            })
          end
        end
      end
    end
  end
end

-- Autocmds owning the picker's layout invariants. Registered on open and
-- removed on close, so their lifetime always matches the picker's.
local function setup_autocmds()
  local augroup = vim.api.nvim_create_augroup(AUGROUP, { clear = true })

  -- Keep the cursor on the prompt line (the results are drawn below it and
  -- navigated via the selection highlight, not the cursor).
  vim.api.nvim_create_autocmd({ 'CursorMoved', 'CursorMovedI' }, {
    group = augroup,
    buffer = state.buf,
    callback = function()
      local cursor = vim.api.nvim_win_get_cursor(0)
      if cursor[1] ~= 1 then
        vim.api.nvim_win_set_cursor(0, { 1, cursor[2] })
      end
    end,
  })

  -- Re-derive highlight colors if the colorscheme changes mid-pick.
  vim.api.nvim_create_autocmd('ColorScheme', {
    group = augroup,
    pattern = '*',
    callback = function()
      setup_highlights()
      render()
    end,
  })

  -- Wiping the buffer (e.g. :bwipeout) tears the picker down.
  vim.api.nvim_create_autocmd('BufWipeout', {
    group = augroup,
    buffer = state.buf,
    callback = function()
      M.close()
    end,
  })
end

-- Open the picker window.
function M.open(height)
  state.height = tonumber(height) or 15
  reset_view()

  setup_highlights()

  state.buf = vim.api.nvim_create_buf(false, true)
  vim.bo[state.buf].buftype = 'nofile'
  vim.bo[state.buf].bufhidden = 'wipe'
  vim.bo[state.buf].swapfile = false
  vim.bo[state.buf].filetype = 'mlfs'

  vim.cmd('botright split')
  state.win = vim.api.nvim_get_current_win()
  vim.api.nvim_win_set_buf(state.win, state.buf)
  vim.api.nvim_win_set_height(state.win, state.height)

  vim.wo[state.win].number = false
  vim.wo[state.win].relativenumber = false
  vim.wo[state.win].cursorline = false
  vim.wo[state.win].wrap = false
  vim.wo[state.win].spell = false

  vim.api.nvim_buf_set_lines(state.buf, 0, -1, false, { '' })
  vim.api.nvim_win_set_cursor(state.win, { 1, 0 })

  setup_autocmds()

  render()
  return state.buf, state.win
end

-- Replace the result set (called on query change). Resets selection to the top,
-- matching telescope's "jump to best match on every keystroke" behavior.
function M.set_results(results, positions, total)
  reset_view(results, positions, total or (results and #results))
  render()
end

-- Show a transient status line (e.g. while scanning) with no results.
function M.set_status(msg)
  reset_view(nil, nil, nil, msg)
  render()
end

-- Current query: the prompt line verbatim (the "> " prefix is virtual text).
function M.get_query()
  if not state.buf or not vim.api.nvim_buf_is_valid(state.buf) then
    return ''
  end
  return vim.api.nvim_buf_get_lines(state.buf, 0, 1, false)[1] or ''
end

-- Currently selected result, or nil when there are no results.
function M.get_selected()
  if state.selected_index > 0 and state.selected_index <= #state.results then
    return state.results[state.selected_index]
  end
  return nil
end

function M.select_prev()
  if #state.results == 0 then
    return
  end
  state.selected_index = state.selected_index - 1
  render()
end

function M.select_next()
  if #state.results == 0 then
    return
  end
  state.selected_index = state.selected_index + 1
  render()
end

function M.close()
  pcall(vim.api.nvim_del_augroup_by_name, AUGROUP)
  if state.win and vim.api.nvim_win_is_valid(state.win) then
    vim.api.nvim_win_close(state.win, true)
  end
  state.buf = nil
  state.win = nil
  reset_view()
end

function M.is_open()
  return state.win ~= nil and vim.api.nvim_win_is_valid(state.win)
end

function M.get_state()
  return state
end

return M
