-- Rex keys: cmd shortcuts, a ctrl+x leader tree, and vim-style
-- ctrl+h/j/k/l that hands the key to (n)vim when it is in front.

-- The palette can only be opened by actions loaded from Rex's own config.
dofile(os.getenv("HOME") .. "/.config/rex/neorex.lua")

local L = "ctrl+x>"

-- Program resume -----------------------------------------------------------
-- OMP reports a session file. Only trust the native launcher and default store.
rex.set("resume.trust.omp", {
  command = { "omp", "--restore", rex.match.under("~/.omp/agent/sessions") },
})

-- These programs do not report a session. Relaunch the foreground command
-- without extra arguments. SSH only reconnects to our configured aliases.
rex.set("resume.trust.lazygit", { command = { "lazygit" }, detect = true })
rex.set("resume.trust.htop", { command = { "htop" }, detect = true })
rex.set("resume.trust.ssh", {
  command = { "ssh", { "titan", "titan-2", "nana", "srv-nana", "hatchi", "srv-hatchi" } },
  detect = true,
})

-- Vim-aware pane navigation -------------------------------------------------
-- Plain (n)vim handles its own splits first and hands off at the edge.
-- NeoRex splits are real Rex panes, so Rex moves focus directly.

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

-- Tiling-style swap: trade places with the neighbour in a direction and keep
-- focus on the pane that moved.
local function swap(ctx, direction)
  local sid, me = ctx.session_id, ctx.block_id
  focus(ctx, direction)
  local view = rex.call("session.view", { session_id = sid })
  local other
  for _, w in ipairs(view.windows or {}) do
    if w.window_id == view.active_window_id then
      other = w.focused_block_id
    end
  end
  if other and other ~= me then
    rex.call("session.swap_blocks", { session_id = sid, block_id = me, other_block_id = other })
    rex.call("session.focus_block", { session_id = sid, block_id = me })
  end
  return true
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

-- Every machine that runs a Rex server. Each one lists the others as hosts,
-- so the pickers below see them all; `rex do` scripts reach these hosts.
local REX_HOSTS = { "titan", "titan-2", "srv-hatchi", "srv-nana", "dkumlin-framework" }

local function hostname()
  local f = io.open("/etc/hostname")
  if not f then
    return nil
  end
  local name = f:read("*l")
  f:close()
  return name
end

local this_host = hostname()
for _, label in ipairs(REX_HOSTS) do
  if label ~= this_host then
    -- These hosts accept Rex only over ssh; nothing listens on the network.
    rex.host({ label = label, endpoint = "ssh://" .. label })
  end
end

-- Pickers --------------------------------------------------------------------
-- A key-bound action can't call other servers (rex.servers() is empty there),
-- so the pickers run their cross-host work as `rex do` scripts. The server's
-- PATH is the system default, so find the rex CLI by its full path.

local HERE = "here"

local REX_BIN = "rex"
for _, path in ipairs({
  "/etc/profiles/per-user/" .. (os.getenv("USER") or "") .. "/bin/rex",
  (os.getenv("HOME") or "") .. "/.nix-profile/bin/rex",
  "/run/current-system/sw/bin/rex",
  "/opt/homebrew/bin/rex",
  "/usr/local/bin/rex",
}) do
  local f = io.open(path)
  if f then
    f:close()
    REX_BIN = path
    break
  end
end

local function rex_do(src, env)
  local r, err = rex.exec({ REX_BIN, "do", "-e", src }, { env = env, timeout = 20 })
  if not r then
    error(err, 0)
  end
  if not r.ok then
    error(r.stderr, 0)
  end
  return rex.json.decode(r.stdout)
end

-- Lists sessions, and with REX_SCAN_AGENTS=1 the agents in them, on this
-- server and every host.
local SCAN = [==[
local AGENT_PROCESSES = {
  claude = "claude-code",
  [".claude-wrapped"] = "claude-code",
  codex = "codex",
  opencode = "opencode",
  pi = "pi",
}
local want_agents = os.getenv("REX_SCAN_AGENTS") == "1"
local out = { sessions = {}, agents = {} }

local function scan(api, host)
  for _, s in ipairs(api.call("session.list", {}).sessions or {}) do
    out.sessions[#out.sessions + 1] = { host = host, session_id = s.session_id, label = s.label }
    if want_agents then
      local view = api.session.attach({ session_id = s.session_id }).view or {}
      local tabs = {}
      for _, w in ipairs(view.windows or {}) do
        tabs[w.window_id] = w.label
      end
      for _, b in ipairs((api.call("session.list_blocks", { session_id = s.session_id }) or {}).blocks or {}) do
        if b.creator_name == "com.superlogical.terminal" and b.placement == "placed" then
          local where = { session_id = s.session_id, block_id = b.block_id }
          local status = api.call("com.superlogical.terminal.program_status", where)
          local record = status and status.records and status.records[1]
          local app = record and (record.effective_app or record.app)
          if not app then
            local p = api.call("com.superlogical.terminal.process", where)
            local fg = p and p.foreground
            app = fg and (AGENT_PROCESSES[fg.name] or AGENT_PROCESSES[fg.argv0 or ""])
          end
          if app then
            local t = api.call("com.superlogical.terminal.title", where)
            out.agents[#out.agents + 1] = {
              title = t and t.title ~= "" and t.title or nil,
              msg = record and record.msg,
              host = host,
              session_id = s.session_id,
              session = s.label,
              block_id = b.block_id,
              tab = tabs[b.window_id] or s.label,
              app = app,
              state = record and record.state or "running",
            }
          end
        end
      end
    end
  end
end

scan(rex, "here")
for _, host in ipairs(rex.servers()) do
  local ok, err = pcall(scan, rex.server(host), host)
  if not ok then
    rex.log("warn", host .. " did not answer: " .. tostring(err))
  end
end
return out
]==]

-- Focuses REX_BLOCK (if set) and shows REX_SESSION from host REX_HOST in this app.
local SHOW_REMOTE = [==[
local host, sid, bid = os.getenv("REX_HOST"), os.getenv("REX_SESSION"), os.getenv("REX_BLOCK")
local srv = rex.server(host)
srv.session.attach({ session_id = sid })
if bid and bid ~= "" then
  srv.call("session.focus_block", { session_id = sid, block_id = bid })
end
local labels = {}
for _, c in ipairs(rex.call("client.list", {}).clients or {}) do
  if c.info and c.info.kind == "app" then
    labels[c.info.label] = true
  end
end
for _, c in ipairs(srv.call("client.list", {}).clients or {}) do
  if c.info and c.info.kind == "app" and labels[c.info.label] then
    srv.call("client.perform", { client_id = c.client_id, action = "session.select", args = { session_id = sid } })
    return true
  end
end
error("this app is not connected to " .. host, 0)
]==]

local function show(host, session_id, block_id)
  if host == HERE then
    if block_id then
      rex.call("session.focus_block", { session_id = session_id, block_id = block_id })
    end
    return rex.client.queue("session.select", { session_id = session_id })
  end
  rex_do(SHOW_REMOTE, { REX_HOST = host, REX_SESSION = session_id, REX_BLOCK = block_id or "" })
end

local STATE_ORDER = { blocked = 1, done = 2, working = 3, idle = 4, running = 5 }

rex.action({
  name = "go_to_agent",
  title = "Go to Agent…",
  run = function(ctx)
    local found = {}
    for _, a in ipairs(rex_do(SCAN, { REX_SCAN_AGENTS = "1" }).agents or {}) do
      found[#found + 1] = a
    end
    table.sort(found, function(a, b)
      local sa, sb = STATE_ORDER[a.state] or 9, STATE_ORDER[b.state] or 9
      if sa ~= sb then
        return sa < sb
      end
      return (a.title or a.tab) < (b.title or b.tab)
    end)

    local items, targets = {}, {}
    for i, a in ipairs(found) do
      local id = tostring(i)
      targets[id] = a
      items[#items + 1] = {
        id = id,
        title = a.title or a.tab,
        subtitle = table.concat({ a.state, a.msg or a.app, a.session, a.host }, " · "),
        icon = a.host == HERE and "terminal" or "server",
        selected = a.host == HERE and a.block_id == ctx.block_id,
      }
    end

    local choice = rex.ui.pick({ title = "Go to agent", items = items })
    local target = choice and targets[choice.id or choice]
    if target then
      show(target.host, target.session_id, target.block_id)
    end
  end,
})

-- Direct shortcuts --------------------------------------------------------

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

-- Leader: ctrl+x -----------------------------------------------------------

rex.bind(L .. "shift+l", "pane.split.right")
rex.bind(L .. "shift+j", "pane.split.down")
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

-- p: panes (focus stays on ctrl+h/j/k/l; p h/j/k/l swaps with the neighbour)
rex.bind(L .. "p>x", "pane.close")
rex.bind(L .. "p>z", "pane.zoom")
rex.bind(L .. "p>=", "pane.balance")
rex.bind(L .. "p>f", "pane.float")
rex.bind(L .. "p>t", "pane.move_to_new_tab")
rex.bind(L .. "p>m", "pane.move_to_tab")
rex.bind(L .. "p>r", "pane.rename")
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind(L .. "p>" .. key, function(ctx)
    return swap(ctx, dir)
  end)
end

-- t: tabs
rex.bind(L .. "t>o", "client.tab.new")
rex.bind(L .. "t>x", "client.tab.close")
rex.bind(L .. "t>n", "client.tab.next")
rex.bind(L .. "t>p", "client.tab.previous")

-- s: sessions
rex.bind(L .. "s>n", "session.new")
rex.bind(L .. "s>w", "session.close")
rex.bind(L .. "s>s", "session.switch")

-- f: find
rex.bind(L .. "f>a", "client.sidebar.activity.toggle")
rex.bind(L .. "a", "go_to_agent")
rex.bind(L .. "f>d", "pane.go_to_directory")
rex.bind(L .. "f>t", "pane.go_to")
rex.bind(L .. "f>p", "pane.go_to")
rex.bind(L .. "f>s", "session.switch")
rex.bind(L .. "f>h", "client.palette.toggle")

-- r: resize mode, then h/j/k/l, escape to leave
rex.mode("resize")
rex.bind(L .. "r", "client.mode.enter", { name = "resize" })
-- A key in a mode is written "<mode>/<key>"; outside the mode it does nothing.
for key, dir in pairs({ h = "left", j = "down", k = "up", l = "right" }) do
  rex.bind("resize/" .. key, "pane.resize", { direction = dir, amount = 5 })
end
rex.bind("resize/escape", "client.mode.exit")
