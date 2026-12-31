local markers = require("scripts.markers")
local gui = {map_name = "train-path-check-map"}
gui.frame_name = "train-path-check-panel"
gui.close_name = "train-path-check-close"
gui.refresh_name = "train-path-check-refresh"
gui.destination_name = "train-path-check-destination"

local width = 340
-- Anything not listed is yellow: we don't know that it's fine or broken.
local lights = {
  ["live-route"] = "green", ["wait-signal"] = "green", ["arrive-signal"] = "green", ["wait-station"] = "green",
  ["no-fuel"] = "red", missing = "red", unavailable = "red", unattached = "red", disconnected = "red", rejected = "red"
}
-- A cause says more than the code it belongs to, so it decides the light where it has one.
local cause_lights = {deadlock = "red", ["queue-deadlock"] = "red", stopped = "red",
  circuit = "yellow", ["queue-circuit"] = "yellow"}
-- Causes that come with their own next step.
local cause_advised = {deadlock = true, ["queue-deadlock"] = true, stopped = true, circuit = true,
  ["queue-circuit"] = true, signal = true, side = true, reverse = true}
local sprites = {green = "utility/status_working", yellow = "utility/status_yellow", red = "utility/status_not_working"}
gui.sprites = sprites
-- For these the headline already says all there is to say.
local headline_only = {["wait-signal"] = true, ["arrive-signal"] = true, ["wait-station"] = true}
local advised = {missing = true, unavailable = true, unattached = true, disconnected = true, rejected = true,
  manual = true, ["no-schedule"] = true, ["no-fuel"] = true}

function gui.find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid then
      if child.name == name then return child end
      local found = gui.find(child, name)
      if found then return found end
    end
  end
end

local function drop(player)
  markers.clear(player.index)
  local frame = player.gui.screen[gui.frame_name]
  if not frame then return end
  local location = frame.location
  frame.destroy()
  return location
end

function gui.clear(player)
  drop(player)
  if storage.selection then storage.selection[player.index] = nil end
end

local function label(parent, caption, name, style)
  local element = parent.add{type = "label", name = name, caption = caption, style = style}
  element.style.single_line = false
  element.style.maximal_width = width
  return element
end

function gui.titlebar(frame, caption, refresh_name, close_name, refresh_tip)
  local bar = frame.add{type = "flow", direction = "horizontal"}
  bar.drag_target = frame
  bar.style.horizontal_spacing = 8
  local title = bar.add{type = "label", caption = caption, style = "frame_title"}
  title.ignored_by_interaction = true
  local drag = bar.add{type = "empty-widget", style = "draggable_space_header"}
  drag.style.horizontally_stretchable = true
  drag.style.height = 24
  drag.ignored_by_interaction = true
  bar.add{type = "sprite-button", name = refresh_name, style = "frame_action_button",
    sprite = "utility/reset_white", tooltip = refresh_tip}
  bar.add{type = "sprite-button", name = close_name, style = "frame_action_button",
    sprite = "utility/close", tooltip = {"gui.close"}}
end

function gui.show(player, result, selection)
  local location = drop(player)
  local frame = player.gui.screen.add{type = "frame", name = gui.frame_name, direction = "vertical"}
  -- At the side, so it never hides the train being checked. A dragged panel stays put.
  frame.location = location or {8, 80}
  gui.titlebar(frame, {"train-path-check.title"}, gui.refresh_name, gui.close_name, {"train-path-check.refresh"})
  local body = frame.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  body.style.minimal_width = width + 24

  local status = body.add{type = "flow", direction = "horizontal"}
  status.style.vertical_align = "center"
  local light = result.dry and "red" or cause_lights[result.cause] or lights[result.code] or "yellow"
  status.add{type = "sprite", name = "tpc-light", sprite = sprites[light]}
  local head = result.cause and "head-cause-" .. result.cause or "head-" .. result.code
  label(status, {"train-path-check." .. head}, "tpc-headline", "caption_label")
  if result.surface then
    label(body, {"train-path-check.destination", result.destination or {"train-path-check.unspecified"}, result.surface},
      "tpc-destination")
  end
  if result.cause or not headline_only[result.code] then
    body.add{type = "line"}
    local reason = result.cause and "cause-" .. result.cause or result.code
    label(body, {"train-path-check." .. reason, result.blocker or result.count or ""}, "tpc-reason")
  end
  if result.dry then label(body, {"train-path-check.also-no-fuel"}, "tpc-dry") end
  if result.foreign_blocker then label(body, {"train-path-check.foreign-blocker"}) end

  if result.native_full then label(body, {"train-path-check.native-full"}) end
  if result.other_surface then label(body, {"train-path-check.other-surface"}) end
  if result.available then
    label(body, {"train-path-check.availability", result.available, result.full, result.disabled, result.unattached},
      "tpc-stops")
  end
  if result.reserved and result.limit < 4294967295 then
    label(body, {"train-path-check.reservations", result.reserved, result.limit})
  end
  if result.reason then label(body, {"train-path-check." .. result.reason}) end
  if result.code == "unknown" and result.probe_reason and result.probe_reason ~= result.reason then
    label(body, {"train-path-check." .. result.probe_reason})
  end
  if result.code == "unknown" and result.physical then label(body, {"train-path-check.connected"}) end

  local marked = markers.show(player, result, selection)
  -- "Unavailable" without stop counts is a temporary rail stop: there is no named stop to free up.
  -- No advice about "the marked train" when it belongs to someone else and isn't marked.
  if cause_advised[result.cause] and not (result.foreign_blocker and not result.marks) then
    label(body, {"train-path-check.next-cause-" .. result.cause}, "tpc-next", "bold_label")
  elseif not result.cause and advised[result.code]
    and not (result.code == "unavailable" and not result.available) then
    local key = "next-" .. result.code
    if result.code == "disconnected" and not (marked and result.nearest) then key = "next-gap" end
    label(body, {"train-path-check." .. key}, "tpc-next", "bold_label")
  end
  if marked and result.marks then
    local signals = result.cause == "signal" or result.cause == "circuit" or result.cause == "queue-circuit"
    label(body, {"train-path-check." .. (signals and "signal-ring" or "train-ring"), #result.marks})
    if result.target then label(body, {"train-path-check.stop-ring"}) end
    local buttons = body.add{type = "flow", direction = "horizontal"}
    buttons.add{type = "button", name = gui.map_name,
      caption = {"train-path-check." .. (signals and "map-signal" or "map-train")}}
    if result.target then
      buttons.add{type = "button", name = gui.destination_name, caption = {"train-path-check.map"}}
    end
  elseif marked then
    if result.nearest then
      local layer = result.nearest.layer == defines.rail_layer.elevated and
        {"train-path-check.elevated"} or {"train-path-check.ground"}
      label(body, {"train-path-check.open-end", layer})
    else
      label(body, {"train-path-check.stop-ring"})
    end
    local buttons = body.add{type = "flow", direction = "horizontal"}
    buttons.add{type = "button", name = gui.map_name,
      caption = {result.nearest and "train-path-check.map-break" or "train-path-check.map"}}
    if result.nearest then
      buttons.add{type = "button", name = gui.destination_name, caption = {"train-path-check.map"}}
    end
  elseif result.marks then
    -- Rings are turned off: say where to look.
    local position = result.marks[1].position
    label(body, {"train-path-check.mark-position", position.x, position.y}, "tpc-position")
  elseif result.endpoint and result.code ~= "probe-route" then
    -- No rings (turned off, or nothing proven): the position is the only pointer left.
    label(body, {"train-path-check.endpoint", result.endpoint.x, result.endpoint.y})
  end
  storage.selection = storage.selection or {}
  storage.selection[player.index] = selection
  if not player.opened then player.opened = frame end
end

return gui
