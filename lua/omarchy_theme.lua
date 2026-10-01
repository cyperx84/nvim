-- Follow the active Omarchy theme.
--
-- Omarchy's own neovim hook (current/theme/neovim.lua) is a LazyVim spec: it only
-- works in a lazy.nvim config. This config doesn't use lazy, so instead it reads
-- the theme's colors.toml - the plain palette every Omarchy theme is generated
-- from - and paints it over the base colorscheme. No Omarchy code runs here, and
-- if the file is missing (macOS, other distros) every function is a no-op.
--
-- Opt out with `vim.g.omarchy_theme = false` before setup().
local M = {}

local uv = vim.uv or vim.loop

local state = (vim.env.XDG_STATE_HOME and vim.env.XDG_STATE_HOME ~= '') and vim.env.XDG_STATE_HOME
  or (vim.env.HOME .. '/.local/state')
local current_dir = state .. '/omarchy/current'
-- Older Omarchy releases kept `current` under ~/.config; try it second.
local candidates = {
  current_dir .. '/theme/colors.toml',
  vim.env.HOME .. '/.config/omarchy/current/theme/colors.toml',
}

local function read_palette()
  for _, path in ipairs(candidates) do
    local f = io.open(path, 'r')
    if f then
      local p = {}
      for line in f:lines() do
        local k, v = line:match '^%s*([%w_]+)%s*=%s*"([^"]*)"'
        if k then
          p[k] = v
        end
      end
      f:close()
      if p.background and p.foreground then
        return p
      end
    end
  end
end

-- Only the semantic groups: treesitter (@...), LSP and plugin groups link to these.
local function apply(p)
  local function hl(group, spec)
    vim.api.nvim_set_hl(0, group, spec)
  end
  local fg, bg = p.foreground, p.background
  local c = {
    red = p.red,
    green = p.green,
    yellow = p.yellow,
    blue = p.blue,
    magenta = p.magenta,
    cyan = p.cyan,
    orange = p.orange or p.yellow,
  }
  vim.o.background = p.mode == 'light' and 'light' or 'dark'

  hl('Normal', { fg = fg, bg = bg })
  hl('NormalNC', { fg = fg, bg = bg })
  hl('NormalFloat', { fg = fg, bg = p.dark_background or bg })
  hl('Comment', { fg = p.dark_foreground or p.muted, italic = true })
  hl('NonText', { fg = p.muted })
  hl('Whitespace', { fg = p.muted })
  hl('LineNr', { fg = p.muted, bg = bg })
  hl('CursorLineNr', { fg = p.accent, bg = bg, bold = true })
  hl('CursorLine', { bg = p.lighter_background })
  hl('ColorColumn', { bg = p.lighter_background })
  hl('Visual', { bg = p.selection })
  hl('Search', { fg = bg, bg = c.yellow })
  hl('IncSearch', { fg = bg, bg = c.orange })
  hl('MatchParen', { fg = c.orange, bold = true })
  hl('Pmenu', { fg = fg, bg = p.lighter_background })
  hl('PmenuSel', { fg = p.bright_foreground or fg, bg = p.selection })
  hl('StatusLine', { fg = fg, bg = p.dark_background or bg })
  hl('StatusLineNC', { fg = p.muted, bg = p.dark_background or bg })
  hl('VertSplit', { fg = p.muted })
  hl('WinSeparator', { fg = p.muted })
  hl('FloatBorder', { fg = p.accent, bg = p.dark_background or bg })
  hl('Folded', { fg = p.dark_foreground, bg = p.lighter_background })
  hl('SignColumn', { bg = bg })

  hl('Constant', { fg = c.orange })
  hl('String', { fg = c.green })
  hl('Character', { fg = c.green })
  hl('Number', { fg = c.orange })
  hl('Boolean', { fg = c.orange })
  hl('Identifier', { fg = fg })
  hl('Function', { fg = c.blue })
  hl('Statement', { fg = c.magenta })
  hl('Keyword', { fg = c.magenta })
  hl('Operator', { fg = p.light_foreground or fg })
  hl('PreProc', { fg = c.cyan })
  hl('Type', { fg = c.yellow })
  hl('Special', { fg = p.bright_cyan or c.cyan })
  hl('Delimiter', { fg = p.light_foreground or fg })
  hl('Title', { fg = c.blue, bold = true })
  hl('Error', { fg = c.red })

  for sev, color in pairs { Error = c.red, Warn = c.yellow, Info = c.blue, Hint = c.cyan, Ok = c.green } do
    hl('Diagnostic' .. sev, { fg = color })
    hl('DiagnosticUnderline' .. sev, { undercurl = true, sp = color })
  end
  hl('DiffAdd', { bg = p.lighter_background, fg = c.green })
  hl('DiffChange', { bg = p.lighter_background, fg = c.yellow })
  hl('DiffDelete', { bg = p.lighter_background, fg = c.red })
  hl('DiffText', { bg = p.selection, fg = c.blue })
  hl('Added', { fg = c.green })
  hl('Changed', { fg = c.yellow })
  hl('Removed', { fg = c.red })
end

local base
local applying = false

local function refresh()
  if applying then
    return
  end
  local p = read_palette()
  if not p then
    return
  end
  applying = true
  -- Re-run the base colorscheme so stale groups from the old theme are cleared,
  -- then paint the palette. The ColorScheme autocmd below repaints on that event,
  -- so guard against recursing into ourselves.
  if base then
    pcall(vim.cmd.colorscheme, base)
  end
  apply(p)
  applying = false
  -- apply() just repainted opaque backgrounds over whatever the other
  -- ColorScheme handlers (transparency, float/border overrides) set while we
  -- were guarded. Fire the event again so they run after us.
  vim.api.nvim_exec_autocmds('ColorScheme', { modeline = false })
end

function M.setup()
  if vim.g.omarchy_theme == false or not read_palette() then
    return
  end
  base = vim.g.colors_name

  local group = vim.api.nvim_create_augroup('OmarchyTheme', { clear = true })

  -- Paint on every colorscheme load (registered before later ColorScheme
  -- autocmds, so user overrides added afterwards still win).
  vim.api.nvim_create_autocmd('ColorScheme', {
    group = group,
    callback = function()
      if applying then
        return
      end
      local p = read_palette()
      if p then
        apply(p)
      end
    end,
  })
  apply(read_palette())

  -- Live switch: `omarchy theme set` swaps files under current/, so watch that
  -- directory (not colors.toml, which is replaced rather than edited), debounced.
  -- FocusGained is a fallback for filesystems where fs_event is unreliable.
  local timer = uv.new_timer()
  local function schedule()
    timer:stop()
    timer:start(150, 0, vim.schedule_wrap(refresh))
  end
  local watcher = uv.new_fs_event()
  if watcher and uv.fs_stat(current_dir) then
    watcher:start(current_dir, {}, function(err)
      if not err then
        schedule()
      end
    end)
  end
  vim.api.nvim_create_autocmd('FocusGained', { group = group, callback = refresh })
  vim.api.nvim_create_autocmd('VimLeavePre', {
    group = group,
    callback = function()
      timer:stop()
      timer:close()
      if watcher then
        watcher:stop()
      end
    end,
  })
end

return M
