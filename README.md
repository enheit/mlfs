# MLFS - My Lovely File Selector

A fast, fuzzy file finder for Neovim with smart filtering and beautiful highlighting.

[![asciicast](https://asciinema.org/a/fcLCb3bhb3iXWmIB2tfXvDNmU.svg)](https://asciinema.org/a/fcLCb3bhb3iXWmIB2tfXvDNmU)

## Features

- **Blazingly fast, native fuzzy matching** using Neovim's built-in matcher
  (`matchfuzzypos`) — in-process, no external process per keystroke
- **Filename-first matching**: true filename matches rank above matches inside
  directory names
- **Project-root aware**: searches from the root of the git repository you are
  in, so a picker opened deep inside a monorepo still finds every file in it
- **Accurate match highlighting**: highlighted characters are exactly the ones
  the ranker matched
- **Smart filtering**: Excludes `node_modules` and other build directories by default
- **Shows hidden files**: Includes `.env`, `.gitignore`, and other dotfiles
- **Bottom split interface**: Clean, non-intrusive UI with an on-screen selection
  that always stays in view
- **Colorscheme integration**: Automatically adapts to your current theme
- **Lightweight**: No preview window, focuses on speed

## Dependencies

**Required:**
- Neovim **0.10+** (fuzzy matching is built in — no external fuzzy finder needed)

**Optional:**
- `fd` - Faster file listing (falls back to `find` if not available)

> Note: `fzf` is **no longer required**. Matching now runs in-process via
> Neovim's native `matchfuzzypos`, which is faster (no subprocess or temp files
> per keystroke) and returns exact match positions for highlighting.

### Installing optional dependencies

```bash
# Ubuntu/Debian
sudo apt install fd-find

# Arch Linux
sudo pacman -S fd

# macOS
brew install fd
```

## Installation

### Using [lazy.nvim](https://github.com/folke/lazy.nvim)

```lua
{
  'enheit/mlfs',
  config = function()
    require('mlfs').setup({
      -- Optional: customize configuration
      exclude_patterns = {
        'node_modules',
        '.git',
        'dist',
        'build',
      },
      show_hidden = true,
      window_height = 15,
    })

    -- Set keybinding
    vim.keymap.set('n', '<leader><leader>', ':MLFSFind<CR>', { desc = 'Find Files' })
  end,
}
```

### Using [packer.nvim](https://github.com/wbthomason/packer.nvim)

```lua
use {
  'enheit/mlfs',
  config = function()
    require('mlfs').setup()
  end,
}
```

### Using [vim-plug](https://github.com/junegunn/vim-plug)

```vim
Plug 'enheit/mlfs'

" In your init.vim or after plug#end()
lua require('mlfs').setup()
```

## Usage

### Default keybinding

Press `<leader><leader>` to open the file selector.

### Commands

```vim
:MLFSFind    " Open file selector
```

The file list rescans automatically every time the picker opens, so newly
created files always show up.

### In the picker

Type on the prompt line to filter. Results appear below and update as you type.

| Key | Action |
| --- | --- |
| `Enter` | Open the selected file |
| `Ctrl-n` / `Down` | Move selection down |
| `Ctrl-p` / `Up` | Move selection up |
| `Esc` | Switch to normal mode |
| `Ctrl-c` | Close without selecting |

Press `Esc` to leave the prompt: in normal mode `j` / `k` move the selection,
`Enter` opens the file, `i` / `a` resume typing, and `q` / `Esc` close the
picker.

## Configuration

### Default configuration

```lua
require('mlfs').setup({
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
})

-- Set keybinding
vim.keymap.set('n', '<leader><leader>', ':MLFSFind<CR>', { desc = 'Find Files' })
```

### Custom keybinding example

```lua
require('mlfs').setup({
  -- your config here
})

-- Use any keybinding you prefer
vim.keymap.set('n', '<C-p>', ':MLFSFind<CR>', { desc = 'Find files' })
```

### Exclude additional patterns

```lua
require('mlfs').setup({
  exclude_patterns = {
    'node_modules',
    '.git',
    'vendor',        -- Add vendor directory
    '*.pyc',         -- Add Python bytecode
    '__pycache__',   -- Add Python cache
  },
})
```

## How it works

1. **Project root**: The search is rooted at the top of the git repository
   containing your current directory (or the cwd outside git), so a monorepo is
   always searched from its real root — never from `~/Downloads` or wherever
   you happen to have wandered.
2. **File listing**: Uses `fd` (or `find` as fallback) to list all files in the
   project. The listing is spawned as an argument list (never a shell string),
   so directory and file names can't be interpreted as commands, and it runs
   asynchronously so the picker opens instantly. The list is rescanned on every
   open.
3. **Smart filtering**: Automatically excludes common build/dependency directories
4. **Includes hidden files**: Shows `.env`, `.gitignore`, etc. (configurable)
5. **Fuzzy search**: Uses Neovim's native `matchfuzzypos` for fast, in-process
   fuzzy matching. Match positions come straight from the ranker, so highlights
   are always the characters that actually matched, and a filename-first bonus
   ranks true filename matches above directory-name matches.
6. **Path display**: Shows relative paths from project root

## Integration with other plugins

MLFS is designed to work alongside:
- [MLTS](https://github.com/enheit/mlts) - My Lovely Theme Selector
- [MLTB](https://github.com/enheit/mltb) - My Lovely Theme Builder

All plugins follow the same naming convention and code style.

## License

MIT

## Credits

- Fuzzy matching powered by Neovim's built-in `matchfuzzypos`
- Inspired by telescope.nvim, fzf-lua, and mini.pick
