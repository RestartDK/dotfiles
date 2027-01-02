local opt = vim.opt
opt.number = true
opt.relativenumber = true
opt.tabstop = 2
opt.shiftwidth = 2
opt.expandtab = true
opt.autoindent = true
opt.wrap = false
opt.ignorecase = true
opt.smartcase = true
opt.cursorline = true
opt.signcolumn = "yes"
opt.winborder = "rounded"
opt.clipboard:append("unnamedplus")
opt.splitright = true
opt.splitbelow = true
opt.laststatus = 2
opt.statusline = " %f %h%m%r%=%{v:lua.vim.diagnostic.status()}  %y  %l:%c  %p%% "
opt.sessionoptions:remove("terminal")
if vim.g.neorex then
  opt.sessionoptions:remove({ "tabpages", "winsize" })
end

local language = vim.treesitter.language
language.register("bash", "sh")
language.register("javascript", "javascriptreact")
language.register("tsx", "typescriptreact")
language.register("json", "jsonc")
vim.api.nvim_create_autocmd("FileType", {
  callback = function(ev)
    local lang = language.get_lang(ev.match)
    if lang and language.add(lang) then
      vim.treesitter.start(ev.buf, lang)
    end
  end,
})
