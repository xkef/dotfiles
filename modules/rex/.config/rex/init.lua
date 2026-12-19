-- Rex on the tmux prefix keys of ~/.config/tmux/conf.d/keys.conf. Rex has
-- no status line, pane picker, or last-window action. Its copy mode ships
-- vi keys. The theme and font live in the app's settings, which
-- appearance.lua sets.
-- See https://www.superlogical.com/rex/docs/customize/config

local PREFIX = "ctrl+space>"
local TERMINAL = "com.superlogical.terminal"
local RESIZE_STEP = 5

local DIRECTIONS = { h = "left", j = "down", k = "up", l = "right" }

local CENTER_80 = { 0.1, 0.1, 0.8, 0.8 }
local CENTER_90 = { 0.05, 0.05, 0.9, 0.9 }

-- tmux binds a symbol by the character it types, on any layout. Rex names
-- a key by the U.S. key that types it unshifted, and the Mac switches
-- between the U.S. and Swiss German layouts, so one key types a different
-- symbol on each: shift+8 is * on U.S. and ( on Swiss German. A key that
-- Rex can't name, such as Swiss German's <, goes by its U.S. position in
-- brackets. Each key in these tables runs `symbol`, which looks up the
-- symbol on the layout in use when the key is pressed.
local LAYOUT_KEYS = {
  ["U.S."] = {
    ["|"] = "shift+\\", ["*"] = "shift+8", ["?"] = "shift+/", ["/"] = "/",
    ["<"] = "shift+,", [">"] = "shift+.", ["&"] = "shift+7", ["@"] = "shift+2",
    ["!"] = "shift+1", ["$"] = "shift+4", ["("] = "shift+9", [")"] = "shift+0",
  },
  ["Swiss German"] = {
    ["|"] = "alt+7", ["*"] = "shift+3", ["?"] = "shift+'", ["/"] = "shift+7",
    ["<"] = "[IntlBackslash]", [">"] = "shift+[IntlBackslash]", ["&"] = "shift+6", ["@"] = "alt+g",
    ["!"] = "shift+[BracketRight]", ["$"] = "[Backslash]", ["("] = "shift+8", [")"] = "shift+9",
  },
}
local DEFAULT_LAYOUT = "U.S."

-- The action of each symbol. A name without a dot is an action of this file.
local SYMBOLS = {
  ["|"] = { "pane.split", { direction = "right" } },
  ["*"] = { "float_shell" },
  ["?"] = { "keys" },
  ["/"] = { "search" },
  ["@"] = { "pane.float" },
  ["!"] = { "pane.move_to_new_tab" },
  ["<"] = { "client.tab.move.backward" },
  [">"] = { "client.tab.move.forward" },
  ["&"] = { "client.tab.close" },
  ["$"] = { "session.rename" },
  ["("] = { "session.previous" },
  [")"] = { "session.next" },
}

-- Programs that open in a floating layer in the focused pane's directory.
-- Rex has no modal pane, so the tmux modal tools float too.
local TOOLS = {
  { name = "float_shell", title = "Floating Shell", bounds = CENTER_80 },
  { key = "e", name = "yazi", title = "File Manager (yazi)", command = { "yazi" }, bounds = CENTER_80 },
  { key = "shift+g", name = "jjui", title = "jj UI (jjui)", command = { "jjui" }, bounds = CENTER_80 },
  { key = "g", name = "lazygit", title = "Lazygit", command = { "lazygit" }, bounds = CENTER_90 },
  { key = "shift+r", name = "scooter", title = "Search and Replace", command = { "scooter" }, bounds = CENTER_90 },
  { key = "d", name = "lazydocker", title = "Lazydocker", command = { "lazydocker" }, bounds = CENTER_90 },
  { key = "shift+t", name = "htop", title = "Process Viewer", command = { "htop" }, bounds = { 0.1, 0.02, 0.8, 0.6 } },
  { name = "keys", title = "Key Reference", command = { "dots-ref" }, bounds = { 0.15, 0.075, 0.7, 0.85 } },
}

local function prefix(key, action, args)
  rex.bind(PREFIX .. key, action, args)
end

local function foreground()
  local process = rex.block.call(TERMINAL, "process", {})
  return process and process.foreground
end

-- smart-splits.nvim moves and resizes Neovim splits on Ctrl-hjkl and
-- Alt-Shift-hjkl, so the keys go to Neovim instead of Rex.
local function in_nvim()
  local fg = foreground()
  return fg ~= nil and fg.name == "nvim"
end

local function resize(args)
  if in_nvim() then
    rex.client.queue("pane.send_key", { key = "alt+shift+" .. args.key })
    return
  end

  rex.client.queue("pane.resize", { direction = args.direction, amount = RESIZE_STEP })
end

local MOVE_ARGS = { key = "string", direction = "string" }

rex.action({
  name = "navigate",
  title = "Focus Pane or Neovim Split",
  args = MOVE_ARGS,
  run = function(_, args)
    if in_nvim() then
      rex.client.queue("pane.send_key", { key = "ctrl+" .. args.key })
      return
    end

    rex.client.queue("pane.focus", { direction = args.direction })
  end,
})

rex.action({
  name = "resize",
  title = "Resize Pane or Neovim Split",
  args = MOVE_ARGS,
  run = function(_, args)
    resize(args)
  end,
})

-- Rex has no repeat timer for tmux's `bind -r`. The resize mode keeps
-- hjkl resizing until Escape or Enter.
rex.action({
  name = "resize_repeat",
  title = "Resize Pane and Keep Resizing",
  args = MOVE_ARGS,
  run = function(_, args)
    resize(args)
    rex.client.queue("client.mode.enter", { name = "resize" })
  end,
})

rex.mode("resize", { exclusive = true })
rex.bind("resize/enter", "client.mode.exit")

for key, direction in pairs(DIRECTIONS) do
  local args = { key = key, direction = direction }
  prefix(key, "navigate", args)
  prefix("shift+" .. key, "resize_repeat", args)
  rex.bind("resize/" .. key, "resize", args)
  rex.bind("resize/shift+" .. key, "resize", args)
end

for _, tool in ipairs(TOOLS) do
  rex.action({
    name = tool.name,
    title = tool.title,
    run = function()
      local fg = foreground()
      return assert(rex.session.new_layer({
        bounds = tool.bounds,
        focus = true,
        layout = rex.layout.block({
          flavor = TERMINAL .. ".shell",
          options = { command = tool.command, cwd = fg and fg.cwd },
        }),
      }))
    end,
  })
  if tool.key then
    prefix(tool.key, tool.name)
  end
end

rex.action({
  name = "search",
  title = "Search the Scrollback",
  run = function()
    rex.client.queue("pane.copy_mode.enter")
    rex.client.queue("pane.copy_mode.search", { direction = "forward" })
  end,
})

-- The current layout comes from the Mac's input source on each key press,
-- since the layout can change at any time.
local function current_layout()
  local result = rex.exec({ "defaults", "read", "com.apple.HIToolbox", "AppleSelectedInputSources" })
  local name = result and result.ok and result.stdout:match('"KeyboardLayout Name" = "?([^";]+)')
  if LAYOUT_KEYS[name] then
    return name
  end

  return DEFAULT_LAYOUT
end

rex.action({
  name = "symbol",
  title = "Run the Action of a Symbol Key",
  args = { key = "string" },
  run = function(_, args)
    for symbol, key in pairs(LAYOUT_KEYS[current_layout()]) do
      if key == args.key then
        local action, action_args = SYMBOLS[symbol][1], SYMBOLS[symbol][2]
        if action:find(".", 1, true) then
          rex.client.queue(action, action_args)
        else
          rex.invoke(action, action_args)
        end
        return
      end
    end
  end,
})

local bound = {}
for _, keys in pairs(LAYOUT_KEYS) do
  for _, key in pairs(keys) do
    if not bound[key] then
      bound[key] = true
      prefix(key, "symbol", { key = key })
    end
  end
end

prefix("r", "client.config.reload")
prefix("ctrl+l", TERMINAL .. ".clear")

-- Panes
prefix("-", "pane.split", { direction = "down" })
prefix("z", "pane.zoom")
prefix("x", "pane.close")
prefix("shift+w", "pane.move_to_tab")

-- Windows, which Rex calls tabs
prefix("c", "client.tab.new")
prefix("n", "client.tab.next")
prefix("p", "client.tab.previous")
prefix(",", "client.tab.rename")
prefix("w", "client.sidebar.filter.focus")
for index = 1, 9 do
  prefix(tostring(index), "client.tab.goto", { index = index })
end

-- Sessions
prefix("f", "session.switch")
prefix("s", "session.switch")
prefix("shift+s", "session.new")

-- Scrollback
prefix("enter", "pane.copy_mode.enter")
prefix("o", "client.prompt.previous")
prefix("i", "client.prompt.next")
