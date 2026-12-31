local tool = "train-path-check-tool"
local locomotive = "__base__/graphics/icons/locomotive.png"
local signal = "__base__/graphics/icons/rail-signal.png"
local stock = {"locomotive", "cargo-wagon", "fluid-wagon", "artillery-wagon"}
local select = {border_color = {1, 0.55, 0.05}, cursor_box_type = "entity", mode = {"any-entity"},
  entity_type_filters = stock}

-- The game's own icons, two on top of each other.
local function shortcut(values, badge)
  values.type = "shortcut"
  values.icons = {{icon = locomotive, icon_size = 64, scale = 0.5}, badge}
  values.small_icons = values.icons
  return values
end

data:extend{
  {type = "custom-input", name = "train-path-check", key_sequence = "CONTROL + SHIFT + T"},
  {type = "custom-input", name = "train-path-check-list", key_sequence = ""},
  {
    type = "selection-tool", name = tool, icon = locomotive, icon_size = 64, stack_size = 1, hidden = true,
    flags = {"only-in-cursor", "spawnable", "not-stackable"}, select = select, alt_select = select
  },
  shortcut({name = tool, order = "t[train-path-check]-a", action = "spawn-item", item_to_spawn = tool,
    associated_control_input = "train-path-check"},
    {icon = "__base__/graphics/icons/signal/signal-question-mark.png", icon_size = 64, scale = 0.28, shift = {8, 8}}),
  shortcut({name = "train-path-check-list", order = "t[train-path-check]-b", action = "lua",
    associated_control_input = "train-path-check-list"},
    {icon = signal, icon_size = 64, scale = 0.28, shift = {8, 8}})
}
