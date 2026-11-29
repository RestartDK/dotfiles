local function nav(wincmd, dir)
  local prev = vim.api.nvim_get_current_win()
  vim.cmd("wincmd " .. wincmd)
  if vim.api.nvim_get_current_win() ~= prev then
    return
  end

  if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" and vim.fn.executable("rex") == 1 then
    -- config/rex/init.lua types ctrl+h/j/k/l into nvim; at the edge, move Rex focus.
    local lua =
      string.format('rex.call("session.focus_direction", { session_id = rex.session_id, direction = %q })', dir)
    vim.fn.jobstart({ "rex", "do", "-b", vim.env.REX_BLOCK, "-e", lua }, { detach = true })
  elseif vim.env.TMUX and vim.env.TMUX ~= "" then
    local tmux = { left = "Left", down = "Down", up = "Up", right = "Right" }
    pcall(vim.cmd, "TmuxNavigate" .. tmux[dir])
  end
end

local function map(lhs, wincmd, dir, desc)
  vim.keymap.set("n", lhs, function()
    nav(wincmd, dir)
  end, { silent = true, noremap = true, desc = desc })
end

map("<C-h>", "h", "left", "Navigate left")
map("<C-j>", "j", "down", "Navigate down")
map("<C-k>", "k", "up", "Navigate up")
map("<C-l>", "l", "right", "Navigate right")
