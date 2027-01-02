local api, diagnostic = vim.api, vim.diagnostic
local ns = api.nvim_create_namespace("daniel.lint")
local pending = {}
local levels = {
  error = diagnostic.severity.ERROR,
  warning = diagnostic.severity.WARN,
  info = diagnostic.severity.INFO,
  style = diagnostic.severity.HINT,
}

local function parse(tool, result)
  local diagnostics = {}
  if tool == "shellcheck" then
    for _, item in ipairs(vim.json.decode(result.stdout).comments) do
      table.insert(diagnostics, {
        source = tool,
        code = "SC" .. item.code,
        message = item.message,
        severity = levels[item.level],
        lnum = item.line - 1,
        col = item.column - 1,
        end_lnum = item.endLine - 1,
        end_col = item.endColumn - 1,
      })
    end
  else
    local output = tool == "djlint" and result.stdout .. result.stderr or result.stdout
    for line in output:gmatch("[^\n]+") do
      local row, col, code, message = line:match("^(%d+):(%d+):(%w+): (.+)")
      if row then
        table.insert(diagnostics, {
          source = tool,
          code = code,
          message = message,
          severity = tool == "djlint" and levels.info or levels.warning,
          lnum = tonumber(row) - 1,
          col = tonumber(col) - (tool == "djlint" and 0 or 1),
        })
      end
    end
  end
  return diagnostics
end

local function lint(buf)
  local ft = vim.bo[buf].filetype
  if vim.bo[buf].buftype ~= "" then
    return
  end
  local path = api.nvim_buf_get_name(buf)
  local cmd
  if ft == "sh" then
    cmd = { "shellcheck", "--format=json1", "-" }
  elseif ft == "python" then
    cmd =
      { "flake8", "--format=%(row)d:%(col)d:%(code)s: %(text)s", "--no-show-source", "--stdin-display-name", path, "-" }
  elseif ft == "htmldjango" then
    cmd = { "djlint", "--linter-output-format", "{line}:{code}: {message}", "--stdin-filename", path, "-" }
  else
    return
  end
  if vim.fn.executable(cmd[1]) == 0 then
    vim.notify_once("Missing linter: " .. cmd[1], vim.log.levels.WARN)
    return
  end
  if pending[buf] then
    pending[buf]:close()
  end
  local tick = api.nvim_buf_get_changedtick(buf)
  local job
  local dir = vim.fs.dirname(path)
  job = vim.system(
    cmd,
    {
      cwd = vim.fn.isdirectory(dir) == 1 and dir or nil,
      stdin = table.concat(api.nvim_buf_get_lines(buf, 0, -1, false), "\n") .. "\n",
      text = true,
      timeout = 5000,
    },
    vim.schedule_wrap(function(result)
      if pending[buf] ~= job then
        return
      end
      pending[buf] = nil
      if not api.nvim_buf_is_loaded(buf) or tick ~= api.nvim_buf_get_changedtick(buf) or vim.bo[buf].filetype ~= ft then
        return
      end
      if result.code > 1 or result.signal ~= 0 then
        local reason = result.code == 124 and "timed out" or vim.trim(result.stderr)
        vim.notify(cmd[1] .. ": " .. (reason ~= "" and reason or "lint failed"), vim.log.levels.WARN)
        return
      end
      diagnostic.set(ns, buf, parse(cmd[1], result))
    end)
  )
  pending[buf] = job
end

api.nvim_create_autocmd({ "BufEnter", "BufWritePost", "InsertLeave" }, {
  callback = function(ev)
    lint(ev.buf)
  end,
})

vim.keymap.set("n", "<leader>l", function()
  local buf = api.nvim_get_current_buf()
  lint(buf)
  -- Oxlint runs as a language server so unsaved edits are linted too.
  for _, client in ipairs(vim.lsp.get_clients({ bufnr = buf, method = "textDocument/diagnostic" })) do
    client:request("textDocument/diagnostic", {
      identifier = vim.tbl_get(client.server_capabilities, "diagnosticProvider", "identifier"),
      textDocument = vim.lsp.util.make_text_document_params(buf),
    }, nil, buf)
  end
end, { desc = "Lint current buffer" })
