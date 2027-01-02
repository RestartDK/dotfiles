local api, lsp = vim.api, vim.lsp
local severity = vim.diagnostic.severity
vim.diagnostic.config({
  float = { border = "rounded", source = "if_many" },
  signs = {
    text = { [severity.ERROR] = "", [severity.WARN] = "", [severity.HINT] = "󰠠", [severity.INFO] = "" },
  },
})

vim.opt.completeopt = { "menu", "menuone", "noselect", "popup" }
vim.opt.complete = { ".", "w", "b" }
vim.opt.autocomplete = true
vim.opt.autocompletedelay = 120

api.nvim_create_autocmd("LspAttach", {
  callback = function(ev)
    local client = lsp.get_client_by_id(ev.data.client_id)
    if client:supports_method("textDocument/completion", ev.buf) then
      vim.bo[ev.buf].complete = "o,.,w,b"
      -- Native completion expands LSP snippets and provides Tab / Shift-Tab jumps.
      lsp.completion.enable(true, client.id, ev.buf, { autotrigger = true })
    end
  end,
})

local map = vim.keymap.set
map("i", "<C-Space>", function()
  if api.nvim_get_current_line():sub(1, vim.fn.col(".") - 1):match("/[^%s/]*$") then
    return "<C-x><C-f>"
  end
  return vim.bo.omnifunc ~= "" and "<C-x><C-o>" or "<C-n>"
end, { expr = true, desc = "Complete path, symbol or word" })
for key, action in pairs({ ["<C-j>"] = "<C-n>", ["<C-k>"] = "<C-p>" }) do
  map("i", key, function()
    return vim.fn.pumvisible() == 1 and action or key
  end, { expr = true })
end
map("i", "<CR>", function()
  return vim.fn.complete_info({ "selected" }).selected >= 0 and "<C-y>" or "<CR>"
end, { expr = true })
for key, scroll in pairs({ ["<C-b>"] = "<C-y>", ["<C-f>"] = "<C-e>" }) do
  map("i", key, function()
    local win = vim.fn.complete_info({ "preview_winid" }).preview_winid
    if win and win > 0 then
      api.nvim_win_call(win, function()
        vim.cmd.normal({ "4" .. vim.keycode(scroll), bang = true })
      end)
    else
      api.nvim_feedkeys(vim.keycode(key), "n", false)
    end
  end, { desc = "Scroll completion documentation" })
end

local web = { "javascript", "javascriptreact", "typescript", "typescriptreact", "vue" }
local vue_plugin = vim.env.NVIM_VUE_TS_PLUGIN

local function typescript_root(buf, start)
  local root = vim.fs.root(buf, {
    { "package-lock.json", "yarn.lock", "pnpm-lock.yaml", "bun.lock", "bun.lockb" },
    { "tsconfig.json", "jsconfig.json", "package.json" },
    ".git",
  })
  local deno = vim.fs.root(buf, { { "deno.json", "deno.jsonc", "deno.lock" } })
  if not deno or (root and #root > #deno) then
    start(root or vim.fs.dirname(api.nvim_buf_get_name(buf)))
  end
end

local function tailwind_root(buf, start)
  local markers = {
    "tailwind.config.js",
    "tailwind.config.ts",
    "tailwind.config.cjs",
    "tailwind.config.mjs",
    "postcss.config.js",
    "postcss.config.ts",
    "postcss.config.cjs",
    "postcss.config.mjs",
    "theme/static_src/tailwind.config.js",
    "package.json",
  }
  local path = api.nvim_buf_get_name(buf)
  for _, file in ipairs(vim.fs.find(markers, { path = path, upward = true, limit = math.huge })) do
    if vim.fs.basename(file) ~= "package.json" or vim.fn.match(vim.fn.readfile(file), '"tailwindcss"') >= 0 then
      start(vim.fs.dirname(file))
      return
    end
  end
end

-- Vue sends notifications without a buffer ID. Start it after TypeScript attaches
-- and route each request to the TS client for that same project, not the current tab.
local function vue_root(buf, start)
  local function ready()
    local ts = lsp.get_clients({ bufnr = buf, name = "ts_ls" })[1]
    if ts then
      start(ts.root_dir)
      return true
    end
  end
  if not ready() then
    api.nvim_create_autocmd("LspAttach", { buf = buf, callback = ready })
  end
end

local function vue_request(_, params, ctx)
  local vue = lsp.get_client_by_id(ctx.client_id)
  local id, command, payload = unpack(params[1])
  for _, ts in ipairs(lsp.get_clients({ name = "ts_ls" })) do
    if ts.root_dir == vue.root_dir then
      ts:exec_cmd({
        title = "Vue TypeScript request",
        command = "typescript.tsserverRequest",
        arguments = { command, payload },
      }, { bufnr = next(vue.attached_buffers) }, function(_, result)
        vue:notify("tsserver/response", { { id, result and result.body or vim.NIL } })
      end)
      return
    end
  end
  vue:notify("tsserver/response", { { id, vim.NIL } })
end

local function python_path(_, config)
  local env = vim.env.VIRTUAL_ENV
    or vim.fs.find(".venv", { path = config.root_dir, upward = true, type = "directory" })[1]
  local python = env and vim.fs.joinpath(env, "bin", "python")
  if not python or vim.fn.executable(python) == 0 then
    python = vim.fn.exepath("python3")
  end
  if python ~= "" then
    config.settings.python.pythonPath = python
  end
end

local servers = {
  ts_ls = {
    cmd = { "typescript-language-server", "--stdio" },
    filetypes = web,
    root_dir = typescript_root,
    init_options = {
      hostInfo = "neovim",
      tsserver = { fallbackPath = vim.env.NVIM_TSSERVER },
      plugins = vue_plugin and { { name = "@vue/typescript-plugin", location = vue_plugin, languages = { "vue" } } },
    },
  },
  vue_ls = {
    cmd = { "vue-language-server", "--stdio" },
    filetypes = { "vue" },
    root_dir = vue_root,
    handlers = { ["tsserver/request"] = vue_request },
  },
  oxlint = {
    cmd = { "oxlint", "--lsp" },
    filetypes = web,
    root_markers = {
      { ".oxlintrc.json", ".oxlintrc.jsonc", "oxlint.config.ts", "oxlint.config.mts" },
      "package.json",
      ".git",
    },
  },
  html = {
    cmd = { "vscode-html-language-server", "--stdio" },
    filetypes = { "html" },
    root_markers = { "package.json", ".git" },
    init_options = {
      provideFormatter = true,
      embeddedLanguages = { css = true, javascript = true },
      configurationSection = { "html", "css", "javascript" },
    },
  },
  cssls = {
    cmd = { "vscode-css-language-server", "--stdio" },
    filetypes = { "css", "scss", "less" },
    root_markers = { "package.json", ".git" },
    init_options = { provideFormatter = true },
  },
  emmet_ls = {
    cmd = { "emmet-ls", "--stdio" },
    filetypes = { "html", "typescriptreact", "javascriptreact", "css" },
    root_markers = { ".git" },
  },
  tailwindcss = {
    cmd = { "tailwindcss-language-server", "--stdio" },
    filetypes = vim.list_extend({ "html", "htmldjango", "css", "scss", "less", "astro", "svelte", "templ" }, web),
    root_dir = tailwind_root,
  },
  lua_ls = {
    cmd = { "lua-language-server" },
    filetypes = { "lua" },
    root_markers = {
      { ".luarc.json", ".luarc.jsonc" },
      { ".luacheckrc", ".stylua.toml", "stylua.toml", "selene.toml", "selene.yml" },
      ".git",
    },
    settings = {
      Lua = {
        diagnostics = { globals = { "vim" } },
        completion = { callSnippet = "Replace" },
        workspace = { library = { vim.env.VIMRUNTIME .. "/lua" } },
      },
    },
  },
  pyright = {
    cmd = { "pyright-langserver", "--stdio" },
    filetypes = { "python" },
    root_markers = {
      "pyrightconfig.json",
      { "pyproject.toml", "setup.py", "setup.cfg", "requirements.txt", "Pipfile", ".venv" },
      ".git",
    },
    before_init = python_path,
    settings = {
      pyright = { disableOrganizeImports = true },
      python = {
        analysis = {
          autoSearchPaths = true,
          diagnosticMode = "workspace",
          typeCheckingMode = "basic",
          useLibraryCodeForTypes = true,
        },
      },
    },
  },
  clangd = {
    cmd = { "clangd" },
    filetypes = { "c", "cpp", "objc", "objcpp", "cuda", "c.doxygen", "cpp.doxygen" },
    root_markers = {
      ".clangd",
      ".clang-tidy",
      ".clang-format",
      "compile_commands.json",
      "compile_flags.txt",
      "configure.ac",
      ".git",
    },
    get_language_id = function(_, ft)
      return ({ objc = "objective-c", objcpp = "objective-cpp", cuda = "cuda-cpp" })[ft] or ft
    end,
  },
  yamlls = {
    cmd = { "yaml-language-server", "--stdio" },
    filetypes = { "yaml", "yaml.docker-compose", "yaml.gitlab", "yaml.helm-values" },
    root_markers = { ".git" },
    settings = { redhat = { telemetry = { enabled = false } }, yaml = { format = { enable = true } } },
    on_init = function(client)
      client.server_capabilities.documentFormattingProvider = true
    end,
  },
  gopls = {
    cmd = { "gopls" },
    filetypes = { "go", "gomod", "gowork", "gotmpl" },
    root_markers = { "go.work", "go.mod", ".git" },
    settings = { gopls = { semanticTokens = true } },
  },
  rust_analyzer = {
    cmd = { "rust-analyzer" },
    filetypes = { "rust" },
    root_markers = { "rust-project.json", "Cargo.toml" },
    workspace_required = true,
    settings = { ["rust-analyzer"] = { cargo = { features = "all" }, check = { command = "clippy" } } },
  },
  nixd = { cmd = { "nixd" }, filetypes = { "nix" }, root_markers = { "flake.nix", ".git" } },
}

for name, config in pairs(servers) do
  lsp.config(name, config)
end
lsp.enable(vim.tbl_keys(servers))
