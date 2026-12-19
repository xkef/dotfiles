-- Sets Rex.app to the look of ~/.config/ghostty/config and imports the
-- theme's palette. The app keeps these in its own settings, which no
-- config file reaches, so the theme hook runs this script with `rex do`:
--
--   rex do ~/.config/rex/appearance.lua theme=<palette file> scheme=dark
--
-- theme is the absolute path of a palette in Ghostty's theme format.
-- scheme is light or dark. Ghostty shows one theme whatever the system
-- appearance, so Rex follows the theme's scheme instead of the system's.

local SETTINGS = {
  { "terminal.typography.font", "JetBrainsMono Nerd Font" },
  { "terminal.typography.size", 14 },
  { "terminal.typography.line_height", 20 },
  { "terminal.cursor.style", "bar" },
  { "terminal.cursor.blink", "off" },
  -- warp is the trail of Ghostty's cursor_smear shader.
  { "terminal.cursor.shaders", true },
  { "terminal.cursor.shader", "warp" },
  { "terminal.keyboard.option", "left_sends_alt" },
  -- Lists the keys that can follow the ctrl+space prefix.
  { "terminal.keyboard.sequence_hints", true },
  { "terminal.selection.copy_on_select", true },
  { "interface.pane_padding.horizontal", 12 },
  { "interface.pane_padding.vertical", 0 },
  { "interface.inactive_panes.content_opacity", 90 },
}

for _, setting in ipairs(SETTINGS) do
  rex.client.queue("client.setting." .. setting[1], { value = setting[2] })
end

-- The import replaces a theme of the same name and selects it for the
-- appearance that its background suggests.
rex.client.queue("client.theme.import", { path = rex.args.theme })
rex.client.queue("client.setting.interface.appearance.scheme", { value = rex.args.scheme })
