vim.g.mapleader = " "
vim.g.maplocalleader = " "

if vim.g.neorex then
  vim.g.neorex_config = { ui = { select = "rex", input = "rex" } }
end

require("daniel.core.options")
require("daniel.core.theme")
require("daniel.core.keymaps")
if not vim.g.neorex then
  require("daniel.core.terminal_nav")
end
require("daniel.lsp")
require("daniel.formatting")
