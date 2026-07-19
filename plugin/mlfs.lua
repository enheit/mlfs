-- MLFS plugin initialization
-- This file is automatically loaded by Neovim.

-- Prevent loading twice
if vim.g.loaded_mlfs then
  return
end
vim.g.loaded_mlfs = 1

-- Highlight groups (MLFSPrompt, MLFSSelection, MLFSMatch, MLFSCount) are defined
-- from the active theme by the UI module each time the picker opens, and are
-- refreshed on ColorScheme while it is open. Nothing to set up here.
