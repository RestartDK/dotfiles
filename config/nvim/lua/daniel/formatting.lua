local api = vim.api
local web =
  { "javascript", "javascriptreact", "typescript", "typescriptreact", "vue", "css", "html", "json", "markdown" }

local function commands(buf, path, range)
  local ft = vim.bo[buf].filetype
  if vim.list_contains(web, ft) then
    return { { "oxfmt", "--stdin-filepath", path } }
  elseif ft == "nix" then
    return { { "nixfmt", "-" } }
  elseif ft == "sh" then
    local cmd = { "shfmt", "-filename", path }
    if vim.bo[buf].expandtab and not vim.fs.root(buf, ".editorconfig") then
      vim.list_extend(cmd, { "-i", tostring(vim.fn.shiftwidth()) })
    end
    return { cmd }
  elseif ft == "toml" then
    return { { "taplo", "format", "--stdin-filepath", path, "-" } }
  elseif ft == "htmldjango" then
    return { { "djlint", "--reformat", "--stdin-filename", path, "-" } }
  elseif ft == "lua" then
    local cmd = { "stylua", "--search-parent-directories", "--respect-ignores", "--stdin-filepath", path }
    if range then
      vim.list_extend(cmd, {
        "--range-start",
        tostring(api.nvim_buf_get_offset(buf, range.start[1] - 1)),
        "--range-end",
        tostring(api.nvim_buf_get_offset(buf, range["end"][1]) - 1),
      })
    end
    table.insert(cmd, "-")
    return { cmd }
  elseif ft == "python" then
    local black = { "black", "--stdin-filename", path, "--quiet" }
    if range then
      return { vim.list_extend(black, { "--line-ranges", range.start[1] .. "-" .. range["end"][1], "-" }) }
    end
    table.insert(black, "-")
    return { { "isort", "--stdout", "--filename", path, "-" }, black }
  elseif ft == "rust" then
    -- rust-analyzer passes the crate's edition to rustfmt, including workspace inheritance.
    if
      range or not vim.lsp.get_clients({ bufnr = buf, name = "rust_analyzer", method = "textDocument/formatting" })[1]
    then
      return { { "rustfmt", "--emit=stdout", "--edition=2021" } }
    end
  end
end

-- Keep unchanged lines and marks intact. For tools without range support, only
-- take edits within the selection, splitting adjacent line replacements at its edges.
local function apply(buf, input, output, range)
  if output == input then
    return
  end
  local lines = vim.split(output, "\n", { plain = true })
  local hunks = vim.text.diff(input, output, { result_type = "indices", algorithm = "histogram", linematch = 60 })
  for i = #hunks, 1, -1 do
    local a, removed, b, added = unpack(hunks[i])
    local first = removed == 0 and a or a - 1
    local last = first + removed
    if range and removed == added then
      local skip = math.max(0, range.start[1] - 1 - first)
      first, b = first + skip, b + skip
      last = math.min(last, range["end"][1])
      added = last - first
    end
    if not range or (added >= 0 and first >= range.start[1] - 1 and last <= range["end"][1]) then
      api.nvim_buf_set_lines(buf, first, last, true, added == 0 and {} or vim.list_slice(lines, b, b + added - 1))
    end
  end
end

local function format(buf, range, manual)
  if vim.bo[buf].buftype ~= "" or not vim.bo[buf].modifiable then
    return
  end
  local path = api.nvim_buf_get_name(buf)
  local pipeline = commands(buf, path, range)
  local timeout = manual and 1000 or 2500
  if not pipeline or vim.fn.executable(pipeline[1][1]) == 0 then
    local method = range and "textDocument/rangeFormatting" or "textDocument/formatting"
    for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = method })) do
      if client.name ~= "ts_ls" or vim.bo[buf].filetype ~= "vue" then
        vim.lsp.buf.format({ bufnr = buf, id = client.id, range = range, timeout_ms = timeout })
        return
      end
    end
    if manual then
      vim.notify("No formatter for " .. vim.bo[buf].filetype, vim.log.levels.WARN)
    end
    return
  end

  local input = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n"
  local output = input
  local deadline = vim.uv.now() + timeout
  local cwd = vim.fs.dirname(path)
  if pipeline[1][1] == "oxfmt" then
    cwd = vim.fs.root(buf, { { ".oxfmtrc.json", ".oxfmtrc.jsonc", "oxfmt.config.ts", "oxfmt.config.mts" } }) or cwd
  end
  for _, cmd in ipairs(pipeline) do
    if cmd ~= pipeline[1] and vim.fn.executable(cmd[1]) == 0 then
      vim.notify("Missing formatter: " .. cmd[1], vim.log.levels.WARN)
      return
    end
    local result =
      vim.system(cmd, { cwd = cwd, text = true, stdin = output }):wait(math.max(1, deadline - vim.uv.now()))
    if result.code ~= 0 or result.signal ~= 0 or (result.stdout == "" and input:find("%S")) then
      local reason = result.code == 124 and "timed out" or vim.trim(result.stderr)
      vim.notify(cmd[1] .. ": " .. (reason ~= "" and reason or "formatting failed"), vim.log.levels.WARN)
      return
    end
    output = result.stdout
  end
  apply(buf, input, output, range)
end

api.nvim_create_autocmd("BufWritePre", {
  callback = function(ev)
    format(ev.buf)
  end,
})

api.nvim_create_user_command("Format", function(args)
  local range = args.range > 0 and { start = { args.line1, 0 }, ["end"] = { args.line2, -1 } } or nil
  format(api.nvim_get_current_buf(), range, true)
end, { range = true, desc = "Format file or selected lines" })
vim.keymap.set("n", "<leader>mp", "<cmd>Format<CR>", { desc = "Format file" })
vim.keymap.set("x", "<leader>mp", ":Format<CR>", { silent = true, desc = "Format selection" })

require("daniel.lint")
