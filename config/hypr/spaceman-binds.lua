-- Spaceman's bindings (config/spaceman/config.toml) on Hyprland under nixarchy.
--
-- Cmd becomes Super, so the two chords are the same keys as on the Mac:
--   Hyper = SUPER + CTRL + ALT + SHIFT  (a held Shift, via kanata in
--           modules/desktop/home-row-mods.nix, as Karabiner does on the Mac)
--   Meh   = SUPER + CTRL + ALT
-- Hyper switches workspace and moves focus; Meh moves the window.
--
-- Loaded from ~/.config/hypr/bindings.lua with:
--   pcall(require, "hypr.spaceman-binds")
-- `o` and `hl` are the globals Omarchy has set up by then.

local HYPER = "SUPER + CTRL + ALT + SHIFT + "
local MEH = "SUPER + CTRL + ALT + "

-- Numbered workspaces are Omarchy's per-monitor slots 1-10. Keycodes, not
-- digits, so a held Shift does not turn 1 into !.
for workspace = 1, 10 do
  local key = "code:" .. tostring(workspace + 9)
  o.bind(HYPER .. key, "Switch to workspace " .. workspace, o.workspaces.focus(workspace))
  o.bind(MEH .. key, "Move window to workspace " .. workspace, o.workspaces.move_window(workspace, false))
end

-- Named workspaces, one letter per app as on the Mac.
local named = {
  B = "Helium",
  E = "Rex",
  S = "Slack",
  T = "Ghostty",
}
for letter, app in pairs(named) do
  -- Omarchy puts battery, world clock and time on Meh + B/E/T; both would fire.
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

local directions = { H = "l", J = "d", K = "u", L = "r" }
for key, direction in pairs(directions) do
  o.bind(HYPER .. key, "Focus " .. direction, hl.dsp.focus({ direction = direction }))
  o.bind(MEH .. key, "Move window " .. direction, hl.dsp.window.swap({ direction = direction }))
end

o.bind(HYPER .. "F", "Full screen", hl.dsp.window.fullscreen({ mode = "fullscreen" }))
o.bind(HYPER .. "SPACE", "Toggle window floating/tiling", hl.dsp.window.float({ action = "toggle" }))

-- Spaceman's [[rules]]: each app opens on its letter. Rex has no rule yet;
-- its Linux window class is unknown.
o.window("helium", { workspace = "name:B" })
o.window("Slack", { workspace = "name:S" })
o.window("com.mitchellh.ghostty", { workspace = "name:T" })
