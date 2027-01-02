-- Only plain Neovim has internal splits. At the edge, hand focus to the multiplexer.
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  vim.keymap.set("n", "<C-" .. key .. ">", function()
    local prev = vim.api.nvim_get_current_win()
    vim.cmd.wincmd(key)
    if vim.api.nvim_get_current_win() ~= prev then
      return
    end
    if vim.env.REX_BLOCK and vim.env.REX_BLOCK ~= "" and vim.fn.executable("rex") == 1 then
      local lua = ('rex.call("session.focus_direction", { session_id = rex.session_id, direction = %q })'):format(dir)
      vim.system({ "rex", "do", "-b", vim.env.REX_BLOCK, "-e", lua })
    elseif vim.env.TMUX then
      vim.system({ "tmux", "select-pane", "-" .. dir:sub(1, 1):upper() })
    end
  end, { desc = "Navigate " .. dir })
end
