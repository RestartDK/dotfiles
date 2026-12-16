-- Hyprland key bindings under nixarchy: Spaceman's window keys
-- (config/spaceman/config.toml), with Omarchy's window management moved onto
-- the same keys.
--
-- Cmd becomes Super, so the two chords are the same keys as on the Mac:
--   Hyper = SUPER + CTRL + ALT + SHIFT  (a held Shift, via kanata in
--           modules/desktop/home-row-mods.nix, as Karabiner does on the Mac)
--   Meh   = SUPER + CTRL + ALT          (A+S+D held on the home row)
-- Hyper drives windows and workspaces; Super keeps what Cmd does on the Mac.
--
-- Home Manager writes ~/.config/hypr/bindings.lua as nixarchy's seed followed
-- by this file (modules/desktop/nixarchy.nix), and Omarchy's hyprland.lua loads
-- it after its defaults. `o` and `hl` are the globals Omarchy has set up by then.

local HYPER = "SUPER + CTRL + ALT + SHIFT + "
local MEH = "SUPER + CTRL + ALT + "

local function move(old, keys, description, dispatcher)
  hl.unbind(old)
  o.bind(keys, description, dispatcher)
end

-- Numbered workspaces are Omarchy's per-monitor slots 1-10. Keycodes, not
-- digits, so a held Shift does not turn 1 into !.
for workspace = 1, 10 do
  local key = "code:" .. tostring(workspace + 9)
  hl.unbind("SUPER + " .. key)
  hl.unbind("SUPER + SHIFT + " .. key)
  hl.unbind("SUPER + SHIFT + ALT + " .. key)
  o.bind(HYPER .. key, "Switch to workspace " .. workspace, o.workspaces.focus(workspace))
  o.bind(MEH .. key, "Move window to workspace " .. workspace, o.workspaces.move_window(workspace, false))
end

-- Named workspaces, one letter per app as on the Mac. The bar shows them
-- through the dkumlin.named-workspaces widget.
local named = {
  B = "Helium",
  E = "Rex",
  S = "Slack",
  T = "Ghostty",
}
for letter, app in pairs(named) do
  hl.unbind(MEH .. letter)
  local workspace = "name:" .. letter
  o.bind(
    HYPER .. letter,
    "Switch to workspace " .. letter .. " (" .. app .. ")",
    hl.dsp.focus({ workspace = workspace })
  )
  o.bind(
    MEH .. letter,
    "Move window to workspace " .. letter,
    hl.dsp.window.move({ workspace = workspace, follow = false })
  )
end

-- Spaceman's rules: each app opens on its letter. Rex has no Linux window.
o.window("(helium|Helium)", { workspace = "name:B" })
o.window("(Slack|slack)", { workspace = "name:S" })
o.window("com\\.mitchellh\\.ghostty", { workspace = "name:T" })

-- Omarchy put battery, world clock and time on Meh + B/E/T, which now move
-- windows. Battery and world clock get free Super chords instead.
o.bind("SUPER + CTRL + U", "Show battery remaining", "omarchy-notification-battery")
o.bind("SUPER + CTRL + Y", "World clock", { panel = "omarchy.elsewhen" })

local directions = { H = "l", J = "d", K = "u", L = "r" }
local arrows = { LEFT = "l", DOWN = "d", UP = "u", RIGHT = "r" }
for key, direction in pairs(directions) do
  o.bind(HYPER .. key, "Focus " .. direction, hl.dsp.focus({ direction = direction }))
  o.bind(MEH .. key, "Move window " .. direction, hl.dsp.window.swap({ direction = direction }))
end
for arrow, direction in pairs(arrows) do
  hl.unbind("SUPER + " .. arrow)
  hl.unbind("SUPER + SHIFT + " .. arrow)
  move(
    "SUPER + SHIFT + CTRL + " .. arrow,
    HYPER .. arrow,
    "Move window to " .. direction .. " monitor",
    o.workspaces.move_window_to_monitor(direction)
  )
  move(
    "SUPER + SHIFT + ALT + " .. arrow,
    MEH .. arrow,
    "Move workspace to " .. direction .. " monitor",
    o.workspaces.move_to_monitor(direction)
  )
end

move("SUPER + F", HYPER .. "F", "Full screen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
move("SUPER + T", HYPER .. "SPACE", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))
move("SUPER + J", HYPER .. "V", "Toggle window split", hl.dsp.layout("togglesplit"))
move("SUPER + L", HYPER .. "R", "Cycle workspace layout", "omarchy-hyprland-workspace-layout-toggle")
move("SUPER + O", HYPER .. "O", "Pop window out (float & pin)", "omarchy-hyprland-window-pop")
move("SUPER + G", HYPER .. "G", "Toggle window grouping", hl.dsp.group.toggle())
move("SUPER + ALT + TAB", HYPER .. "N", "Next window in group", hl.dsp.group.next())
move("SUPER + M", HYPER .. "M", "Minimize window to the dock", "omarchy-hyprland-window-minimize")
move("SUPER + S", HYPER .. "Z", "Toggle scratchpad", hl.dsp.workspace.toggle_special("scratchpad"))
move(
  "SUPER + ALT + S",
  HYPER .. "X",
  "Move window to scratchpad",
  hl.dsp.window.move({ workspace = "special:scratchpad", follow = false })
)
move("SUPER + TAB", HYPER .. "TAB", "Next workspace", hl.dsp.focus({ workspace = "m+1" }))
move(
  "SUPER + code:20",
  HYPER .. "code:20",
  "Shrink window width",
  hl.dsp.window.resize({ x = -100, y = 0, relative = true })
)
move(
  "SUPER + code:21",
  HYPER .. "code:21",
  "Grow window width",
  hl.dsp.window.resize({ x = 100, y = 0, relative = true })
)
