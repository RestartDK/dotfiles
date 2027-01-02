if vim.g.neorex then
  vim.cmd.colorscheme("neorex")
  return
end

-- The runtime theme command writes the active palette on Stylix-managed hosts.
local path = (vim.env.XDG_DATA_HOME or (vim.env.HOME .. "/.local/share")) .. "/theme/nvim.lua"
local scheme
local function sync()
  if vim.fn.filereadable(path) == 0 then
    return
  end
  local p = dofile(path)
  if not p.scheme or p.scheme == scheme then
    return
  end
  scheme = p.scheme
  vim.o.background = p.mode
  vim.cmd.colorscheme("default")
  local groups = {
    Normal = { fg = p.foreground, bg = p.background },
    NormalFloat = { fg = p.foreground, bg = p.surface },
    StatusLine = { fg = p.background, bg = p.accent, bold = true },
    StatusLineNC = { fg = p.foreground, bg = p.surface },
    CursorLine = { bg = p.surface },
    CursorLineNr = { fg = p.accent, bold = true },
    LineNr = { fg = p.muted },
    Visual = { bg = p.selection },
    Pmenu = { link = "NormalFloat" },
    PmenuSel = { link = "StatusLine" },
    Comment = { fg = p.muted, italic = true },
    String = { fg = p.green },
    Function = { fg = p.blue },
    Statement = { fg = p.magenta },
    Constant = { fg = p.orange },
    Identifier = { fg = p.foreground },
    Type = { fg = p.cyan },
    Special = { fg = p.yellow },
    DiagnosticError = { fg = p.red },
    DiagnosticWarn = { fg = p.yellow },
    DiagnosticInfo = { fg = p.blue },
    DiagnosticHint = { fg = p.cyan },
  }
  for name, attrs in pairs(groups) do
    vim.api.nvim_set_hl(0, name, attrs)
  end
end

sync()
vim.api.nvim_create_autocmd("FocusGained", { callback = sync })
