-- Rex keys, mirroring the Herdr app setup (config/herdr-app/keys.json and
-- its leader mod): cmd shortcuts, a ctrl+x leader tree, and vim-style
-- ctrl+h/j/k/l that hands the key to (n)vim when it is in front.

local L = "ctrl+x>"

-- Vim-aware pane navigation -------------------------------------------------
-- In (n)vim the key is typed into the editor, so its own splits move first;
-- config/nvim/lua/daniel/core/terminal_nav.lua hands off to Rex at the edge.
-- Anywhere else the key moves Rex focus, as Herdr's global ctrl+h/j/k/l did.

local VIM = { nvim = true, vim = true, vi = true }
local CTRL_BYTE = { h = "\b", j = "\n", k = "\v", l = "\f" }

local function in_vim(ctx)
  local p = rex.call("com.superlogical.terminal.process", {
    session_id = ctx.session_id,
    block_id = ctx.block_id,
  })
  local fg = p and p.foreground
  return fg ~= nil and (VIM[fg.name] or VIM[fg.argv0 or ""]) == true
end

local function focus(ctx, direction)
  rex.call("session.focus_direction", { session_id = ctx.session_id, direction = direction })
end

for key, direction in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("ctrl+" .. key, function(ctx)
    if in_vim(ctx) then
      rex.call("com.superlogical.terminal.write", {
        session_id = ctx.session_id,
        block_id = ctx.block_id,
        data = CTRL_BYTE[key],
      })
    else
      focus(ctx, direction)
    end
    return true
  end)
end

local HERE = "here"

local function each_host(collect)
  collect(rex, HERE)
  for _, host in ipairs(rex.servers()) do
    local ok, err = pcall(collect, rex.server(host), host)
    if not ok then
      rex.log("warn", host .. " did not answer: " .. tostring(err))
    end
  end
end

local function app_labels()
  local labels = {}
  for _, c in ipairs(rex.call("client.list", {}).clients or {}) do
    if c.info and c.info.kind == "app" then
      labels[c.info.label] = true
    end
  end
  return labels
end

local function show(host, session_id)
  if host == HERE then
    return rex.client.queue("session.select", { session_id = session_id })
  end
  local server = rex.server(host)
  local labels = app_labels()
  for _, c in ipairs(server.call("client.list", {}).clients or {}) do
    if c.info and c.info.kind == "app" and labels[c.info.label] then
      return server.call("client.perform", {
        client_id = c.client_id,
        action = "session.select",
        args = { session_id = session_id },
      })
    end
  end
  rex.log("warn", "this app is not connected to " .. host)
end

rex.action({
  name = "go_to_session",
  title = "Go to Session…",
  run = function(ctx)
    local items, targets = {}, {}
    each_host(function(api, host)
      for _, s in ipairs(api.call("session.list", {}).sessions or {}) do
        local id = host .. "|" .. s.session_id
        targets[id] = { host = host, session_id = s.session_id }
        items[#items + 1] = {
          id = id,
          title = s.label,
          subtitle = host,
          icon = host == HERE and "terminal" or "server",
          selected = s.session_id == ctx.session_id,
        }
      end
    end)

    local choice = rex.ui.pick({ title = "Go to session", items = items })
    local target = choice and targets[choice.id or choice]
    if target then
      show(target.host, target.session_id)
    end
  end,
})

-- Direct shortcuts (Herdr keys.json "global") ---------------------------------

rex.bind("cmd+t", "client.tab.new")
rex.bind("cmd+w", "client.tab.close")
rex.bind("ctrl+tab", "client.tab.next")
rex.bind("ctrl+shift+tab", "client.tab.previous")
rex.bind("cmd+shift+]", "client.tab.next")
rex.bind("cmd+shift+[", "client.tab.previous")
rex.bind("cmd+alt+]", "session.next")
rex.bind("cmd+alt+[", "session.previous")
rex.bind("cmd+n", "session.new")
rex.bind("cmd+p", "pane.go_to")
rex.bind("cmd+shift+p", "client.palette.toggle")
rex.bind("cmd+,", "client.settings")
rex.bind("cmd+b", "client.sidebar.toggle")
rex.bind("f2", "client.tab.rename")
rex.bind("shift+f2", "session.rename")

rex.bind("cmd+d", "pane.split.right")
rex.bind("cmd+shift+d", "pane.split.down")
rex.bind("cmd+shift+w", "pane.close")
rex.bind("cmd+shift+enter", "pane.zoom")
for _, dir in ipairs({ "left", "right", "up", "down" }) do
  rex.bind("cmd+alt+" .. dir, "pane.focus." .. dir)
  rex.bind("cmd+alt+shift+" .. dir, "pane.move." .. dir)
end

rex.bind("cmd+=", "client.font.increase")
rex.bind("cmd+-", "client.font.decrease")
rex.bind("cmd+0", "client.font.reset")

for i = 1, 9 do
  rex.bind("cmd+" .. i, "client.tab.goto", { index = i })
end

-- Leader: ctrl+x (Herdr's leader mod tree) ----------------------------------

rex.bind(L .. "h", "pane.focus.left")
rex.bind(L .. "j", "pane.focus.down")
rex.bind(L .. "k", "pane.focus.up")
rex.bind(L .. "l", "pane.focus.right")
rex.bind(L .. "shift+l", "pane.split.right")
rex.bind(L .. "shift+j", "pane.split.down")
rex.bind(L .. "shift+h", "pane.move.left")
rex.bind(L .. "shift+k", "pane.move.up")
rex.bind(L .. "x", "pane.close")
rex.bind(L .. "z", "pane.zoom")
rex.bind(L .. "c", "client.tab.new")
rex.bind(L .. "w", "client.tab.close")
rex.bind(L .. "n", "session.new")
rex.bind(L .. "[", "pane.copy_mode.enter")
for i = 1, 9 do
  rex.bind(L .. "alt+" .. i, "client.tab.goto", { index = i })
end

-- e: sidebar
rex.bind(L .. "e>e", "client.sidebar.toggle")
rex.bind(L .. "e>w", "client.sidebar.filter.focus")

-- t: tabs
rex.bind(L .. "t>o", "client.tab.new")
rex.bind(L .. "t>x", "client.tab.close")
rex.bind(L .. "t>n", "client.tab.next")
rex.bind(L .. "t>p", "client.tab.previous")

-- s: sessions (Herdr spaces)
rex.bind(L .. "s>n", "session.new")
rex.bind(L .. "s>w", "session.close")
rex.bind(L .. "s>s", "go_to_session")

-- f: find
rex.bind(L .. "f>a", "pane.view_activity")
rex.bind(L .. "a", "pane.view_activity")
rex.bind(L .. "f>w", "go_to_session")
rex.bind(L .. "f>t", "pane.go_to")
rex.bind(L .. "f>p", "pane.go_to")
rex.bind(L .. "f>s", "client.settings")
rex.bind(L .. "f>h", "client.palette.toggle")

-- r: resize mode, then h/j/k/l, escape to leave
rex.mode("resize")
rex.bind(L .. "r", "client.mode.enter", { name = "resize" })
-- A key in a mode is written "<mode>/<key>"; outside the mode it does nothing.
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir, amount = 5 })
end
rex.bind("resize/escape", "client.mode.exit")
