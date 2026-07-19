-- Fuzzy matching using Neovim's built-in native matcher (matchfuzzypos).
--
-- matchfuzzypos is C-backed, in-process, and returns matched strings, the
-- per-character match positions, AND the scores in a single call. Using its
-- positions for highlighting means the highlighted characters are exactly the
-- ones the ranker matched (no separate, disagreeing scan). No external process,
-- no temp files, no shell.

local M = {}

-- Score boost when every matched char is in the basename, so true filename
-- matches rank above matches spread through directory names.
local BASENAME_BONUS = 100

-- Character index (0-based) at which the basename starts within a path.
-- Returns 0 when the path has no directory component.
local function basename_char_start(path)
  local last_slash = path:find('/[^/]*$')
  if not last_slash then
    return 0
  end
  if not path:find('[\128-\255]') then
    return last_slash -- pure ASCII: byte index == char index
  end
  return vim.fn.strchars(path:sub(1, last_slash))
end

-- True when every matched position falls inside the basename segment.
local function all_in_basename(path, positions)
  if not positions or #positions == 0 then
    return false
  end
  local start = basename_char_start(path)
  if start == 0 then
    return true -- no directory component: the whole path is the basename
  end
  for _, p in ipairs(positions) do
    if p < start then
      return false
    end
  end
  return true
end

-- Filter and rank items against a query.
-- @return table strings, table positions  (parallel arrays; positions[i] is a
--         list of 0-indexed character offsets into strings[i], or nil)
function M.filter(query, items)
  if not query or query == '' then
    -- Empty query: everything matches in listing order, no highlights. The
    -- caller treats results as read-only, so no defensive copy.
    return items, {}
  end

  local r = vim.fn.matchfuzzypos(items, query)
  local strs, positions, scores = r[1], r[2], r[3]
  local n = #strs

  -- When no item earns the bonus (or every item does) the matcher's order
  -- already stands -- skip the re-sort and its allocations.
  local boosted = {}
  local nboosted = 0
  for i = 1, n do
    if all_in_basename(strs[i], positions[i]) then
      boosted[i] = true
      nboosted = nboosted + 1
    end
  end
  if nboosted == 0 or nboosted == n then
    return strs, positions
  end

  local order = {}
  for i = 1, n do
    order[i] = i
    if boosted[i] then
      scores[i] = scores[i] + BASENAME_BONUS
    end
  end

  -- Stable sort by boosted score (descending), preserving matcher order on ties.
  table.sort(order, function(a, b)
    if scores[a] ~= scores[b] then
      return scores[a] > scores[b]
    end
    return a < b
  end)

  local out_strs, out_pos = {}, {}
  for k, idx in ipairs(order) do
    out_strs[k] = strs[idx]
    out_pos[k] = positions[idx]
  end
  return out_strs, out_pos
end

return M
