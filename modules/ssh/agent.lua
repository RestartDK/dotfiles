-- Both invocations run on the Mac. Only the forwarding worker connects to the remote host.
-- Keep children in their script's top-level scope so Rex reaps them on exit.
local cfg = rex.args
local env = { SSH_AUTH_SOCK = cfg.socket, SSH_ASKPASS_REQUIRE = "never" }

local function publicKey(path)
  local file = assert(io.open(path .. ".pub"))
  local line = file:read("*l")
  file:close()
  return assert(line:match("^(%S+ %S+)"))
end

local github, titan = publicKey(cfg.githubKey), publicKey(cfg.titanKey)

local function identities()
  local result = assert(rex.exec({ "ssh-add", "-L" }, { env = env, timeout = 5 }))
  -- Exit 1 means an empty agent. Exit 2 means the socket isn't ready yet.
  if result.code == 2 then
    return nil
  end
  assert(result.code == 0 or result.code == 1, "Could not query the work agent")
  if result.code == 1 then
    return {}
  end
  local loaded = {}
  for line in result.stdout:gmatch("[^\n]+") do
    local key = line:match("^(%S+ %S+)")
    if key then
      loaded[key] = true
    end
  end
  return loaded
end

local function ready()
  local keys = identities()
  return keys and keys[github] and keys[titan]
end

local function startAgent()
  if assert(rex.exec({ "/bin/test", "-S", cfg.socket })).ok then
    assert(not identities(), "Work agent already running")
    assert(os.remove(cfg.socket))
  end
  local agent = assert(rex.exec.start({ "ssh-agent", "-D", "-a", cfg.socket }))
  local keys
  for _ = 1, 100 do
    keys = identities()
    if keys then
      break
    end
    rex.sleep(0.1)
  end
  assert(keys, "Work SSH agent did not start")

  -- support-access signs with the first matching identity in agent order.
  if not keys[titan] then
    local unlock = assert(rex.exec({ "ssh-add", "-q", cfg.titanKey }, {
      env = { SSH_AUTH_SOCK = cfg.socket, SSH_ASKPASS = cfg.askpass, SSH_ASKPASS_REQUIRE = "force" },
    }))
    if not unlock.ok then
      io.stderr:write("Work key is locked. Unlock it with an interactive login to ", cfg.server, ".\n")
    end
  end
  return agent
end

local function loadGithub(alreadyLoaded)
  -- A GitHub connection can auto-add its key while the work key is locked.
  -- OpenSSH only moves an identity to the end if we remove it first.
  if alreadyLoaded then
    assert(rex.exec({ "ssh-add", "-q", "-d", cfg.githubKey .. ".pub" }, { env = env }).ok)
  end
  local result = assert(rex.exec({ "ssh-add", "-q", cfg.githubKey }, { env = env }))
  if not result.ok then
    io.stderr:write("Could not load the GitHub identity\n")
  end
end

local function remote(...)
  return assert(rex.exec.start({ "rex", "-S", cfg.server, "--autostart=false", ... }, { env = env }))
end

-- Starting a second forward would take over another client's agent. An
-- unowned tunnel, on the other hand, needs a new connection.
local function alreadyForwarded(id)
  local session = { session_id = id }
  assert(rex.session.attach(session))
  local blocks = assert(rex.session.list_blocks(session))
  for _, block in ipairs(blocks.blocks) do
    if block.owner and block.flavor == "com.superlogical.tunnel.listen" then
      local info = assert(rex.call("com.superlogical.tunnel.info", {
        session_id = id,
        block_id = block.block_id,
        args = {},
      }))
      if info.ssh_agent then
        return true
      end
    end
  end
  return false
end

local function watchSessions()
  local forwards = {}
  while ready() do
    local sessions = assert(rex.call("session.list"))
    local live = {}
    for _, session in ipairs(sessions.sessions) do
      local id = session.session_id
      live[id] = true
      if not forwards[id] or not forwards[id]:running() then
        -- A session can disappear mid-query. Don't disturb the other forwards.
        local ok, active = pcall(alreadyForwarded, id)
        if not ok then
          io.stderr:write(tostring(active), "\n")
        elseif not active then
          forwards[id] = remote("forward", "ssh-agent", "--session", id, "--agent", cfg.socket)
        end
      end
    end
    for id, child in pairs(forwards) do
      if not live[id] then
        if child:running() then
          child:kill("SIGINT")
        end
        forwards[id] = nil
      end
    end
    -- New sessions wake us immediately. Recheck lost forwards even without events.
    rex.wait("session_created", 30)
  end
end

if cfg.watch then
  return watchSessions()
end

local agent = startAgent()
while agent:running() do
  local keys = identities()
  if keys and keys[titan] then
    loadGithub(keys[github])
    break
  end
  rex.sleep(5)
end

cfg.watch = true
while agent:running() do
  if ready() then
    local worker = remote("do", "--all", cfg.script, "--args", rex.json.encode(cfg))
    while agent:running() and worker:running() do
      rex.sleep(2)
    end
    if not agent:running() then
      break
    end
    io.stderr:write(worker:wait().stderr)
  end
  rex.sleep(5)
end
