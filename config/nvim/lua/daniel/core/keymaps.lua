local map = vim.keymap.set
local function normal(lhs, rhs, desc)
  map("n", lhs, rhs, { desc = desc })
end

normal("<leader>nh", "<cmd>nohlsearch<CR>", "Clear search highlights")
normal("<leader>+", "<C-a>", "Increment number")
normal("<leader>-", "<C-x>", "Decrement number")
normal("J", "<cmd>move .+1<CR>==", "Move line down")
normal("K", "<cmd>move .-2<CR>==", "Move line up")
map("x", "J", ":move '>+1<CR>gv=gv", { desc = "Move selection down" })
map("x", "K", ":move '<-2<CR>gv=gv", { desc = "Move selection up" })

normal("<leader>sv", "<cmd>vsplit<CR>", "Split vertically")
normal("<leader>sh", "<cmd>split<CR>", "Split horizontally")
normal("<leader>sx", "<cmd>close<CR>", "Close split")
if not vim.g.neorex then
  normal("<leader>se", "<C-w>=", "Balance splits")
  normal("<leader>to", "<cmd>tabnew<CR>", "New tab")
  normal("<leader>tx", "<cmd>tabclose<CR>", "Close tab")
  normal("<leader>tn", "<cmd>tabnext<CR>", "Next tab")
  normal("<leader>tp", "<cmd>tabprevious<CR>", "Previous tab")
  normal("<leader>tf", "<cmd>tab split<CR>", "Open buffer in new tab")
end

normal("<leader>ee", "<cmd>edit .<CR>", "Browse working directory")
normal("<leader>ef", "<Plug>(nvim-dir-up)", "Browse containing directory")
local sessions = vim.fn.stdpath("state") .. "/sessions"
local function session()
  return sessions .. "/" .. vim.fn.sha256(vim.fn.getcwd()) .. ".vim"
end
normal("<leader>ws", function()
  vim.fn.mkdir(sessions, "p", 448)
  vim.cmd.mksession({ args = { session() }, bang = true })
end, "Save workspace")
normal("<leader>wr", function()
  vim.cmd.source(session())
end, "Restore workspace")

local pick = vim.g.neorex and require("neorex.pick") or {}
if not vim.g.neorex then
  vim.opt.wildoptions:append("fuzzy")
  vim.o.findfunc = function(query)
    local files = vim.fn.systemlist({ "rg", "--files" })
    return query == "" and files or vim.fn.matchfuzzy(files, query)
  end
end

local function search(query)
  if not query or query == "" then
    return
  end
  if pick.search then
    return pick.search(query)
  end
  vim.system(
    { "rg", "--vimgrep", "--smart-case", "--", query, vim.fn.getcwd() },
    { text = true },
    vim.schedule_wrap(function(result)
      if result.code > 1 then
        vim.notify(result.stderr, vim.log.levels.ERROR)
        return
      end
      vim.fn.setqflist({}, " ", {
        title = "Grep: " .. query,
        lines = vim.split(result.stdout, "\n", { trimempty = true }),
        efm = "%f:%l:%c:%m",
      })
      vim.cmd.cwindow()
      if result.code == 1 then
        vim.notify("No matches for " .. query)
      end
    end)
  )
end
local function todos()
  search([=[\b(TODO|FIXME|HACK|NOTE|WARN|BUG):]=])
end
normal("<leader>ff", pick.files or ":find ", "Find files")
normal("<leader>fr", pick.recent or "<cmd>browse oldfiles<CR>", "Recent files")
normal("<leader>fb", pick.buffers or ":buffer ", "Buffers")
normal("<leader>fs", pick.grep or function()
  vim.ui.input({ prompt = "Grep: " }, search)
end, "Search project")
normal("<leader>fc", pick.grep_word or function()
  search(vim.fn.expand("<cword>"))
end, "Search word under cursor")
normal("<leader>ft", todos, "Find todos")
normal("<leader>xt", todos, "Find todos")
normal("<leader>xq", pick.qflist or "<cmd>copen<CR>", "Quickfix")
normal("<leader>xl", pick.loclist or "<cmd>lopen<CR>", "Location list")
normal("<leader>xw", pick.diagnostics or vim.diagnostic.setqflist, "Workspace diagnostics")
normal("<leader>xd", pick.diagnostics_buffer or vim.diagnostic.setloclist, "Buffer diagnostics")
normal("<leader>D", pick.diagnostics_buffer or vim.diagnostic.setloclist, "Buffer diagnostics")
normal("<leader>d", vim.diagnostic.open_float, "Line diagnostics")

vim.api.nvim_create_autocmd("LspAttach", {
  callback = function(ev)
    local function bind(lhs, rhs, desc)
      map("n", lhs, rhs, { buffer = ev.buf, desc = desc })
    end
    local buf = vim.lsp.buf
    bind("gR", pick.lsp_references or buf.references, "References")
    bind("gD", pick.lsp_declarations or buf.declaration, "Declaration")
    bind("gd", pick.lsp_definitions or buf.definition, "Definition")
    bind("gi", pick.lsp_implementations or buf.implementation, "Implementations")
    bind("gt", pick.lsp_type_definitions or buf.type_definition, "Type definition")
    bind("<leader>rn", buf.rename, "Rename symbol")
    bind("<leader>rs", "<cmd>lsp restart<CR>", "Restart language servers")
    map({ "n", "x" }, "<leader>ca", buf.code_action, { buffer = ev.buf, desc = "Code actions" })
    bind("K", function()
      if not vim.diagnostic.open_float({ scope = "line", focus = false }) then
        buf.hover()
      end
    end, "Line diagnostics or documentation")
  end,
})

normal("<leader>g", function()
  vim.cmd.new()
  vim.bo.bufhidden = "wipe"
  vim.fn.jobstart({ "lazygit" }, { term = true })
  vim.cmd.startinsert()
end, "LazyGit")
normal("<leader>hd", function()
  local file = vim.api.nvim_buf_get_name(0)
  local head = vim
    .system({ "git", "-C", vim.fs.dirname(file), "show", "HEAD:./" .. vim.fs.basename(file) }, { text = true })
    :wait()
  if head.code ~= 0 then
    vim.notify(head.stderr, vim.log.levels.WARN)
    return
  end
  local ft = vim.bo.filetype
  vim.cmd.diffthis()
  vim.cmd.vnew()
  vim.bo.buftype = "nofile"
  vim.bo.bufhidden = "wipe"
  vim.api.nvim_buf_set_lines(0, 0, -1, false, vim.split(head.stdout:gsub("\n$", ""), "\n"))
  vim.bo.modifiable = false
  vim.bo.filetype = ft
  vim.cmd.diffthis()
end, "Diff buffer against HEAD")
normal("<leader>vc", "<cmd>diffoff!<CR>", "Stop diffing")
