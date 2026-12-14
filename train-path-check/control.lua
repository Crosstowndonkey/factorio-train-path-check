local diagnose = require("scripts.diagnose")
local gui = require("scripts.gui")
local markers = require("scripts.markers")
local schema = 2

local function initialize()
  storage.markers = storage.markers or {}
  if storage.schema == schema and type(storage.last_request) == "table" then return end
  storage.schema = schema
  storage.last_request = {}
  storage.global_request = nil
  storage.selection = {}
  for _, player in pairs(game.players) do gui.clear(player) end
end

local function admit(player_index, tick)
  local previous = storage.last_request[player_index]
  local shared = storage.global_request
  if (previous and tick - previous < 60) or (shared and tick - shared < 6) then return false end

  storage.last_request[player_index] = tick
  storage.global_request = tick
  return true
end

local function request(player, selection)
  local result
  if admit(player.index, game.tick) then
    result = diagnose.check(selection, player.force)
  else
    result = {code = "throttled"}
  end
  gui.show(player, result, selection)
  return result
end

-- The player being moved to the map view by one of our buttons. The game "closes" the open window during that
-- move (on_gui_closed), which must not take our panel and rings away.
local moving

local function close(event)
  local element = event.element
  if not element.valid then return end
  local name = element.name
  if name ~= gui.close_name and name ~= gui.refresh_name and name ~= gui.map_name and name ~= gui.destination_name then
    return
  end
  local player = game.get_player(event.player_index)
  local frame = player and player.gui.screen[gui.frame_name]
  -- Another mod may use the same element name: only act on the one inside our panel.
  if not frame or gui.find(frame, name) ~= element then return end
  if name == gui.close_name then
    gui.clear(player)
  elseif name == gui.refresh_name then
    local selection = storage.selection[player.index]
    -- A click inside the cooldown does nothing, so the answer on screen stays.
    if not (selection and selection.valid) then
      gui.show(player, {code = "selection"}, nil)
    elseif admit(player.index, game.tick) then
      gui.show(player, diagnose.check(selection, player.force), selection)
    end
  else
    moving = player.index
    markers.focus(player, name == gui.destination_name)
    moving = nil
    -- Make the panel the open window again, so Esc and E still close it.
    if frame.valid and not player.opened then player.opened = frame end
  end
end

local function closed(event)
  if event.player_index == moving then return end
  local element = event.element
  if not (element and element.valid and element.name == gui.frame_name) then return end
  local player = game.get_player(event.player_index)
  if player and element == player.gui.screen[gui.frame_name] then gui.clear(player) end
end

local function remove_player(event)
  markers.clear(event.player_index)
  storage.selection[event.player_index] = nil
  storage.last_request[event.player_index] = nil
end

local function clear_player(event)
  local player = game.get_player(event.player_index)
  if player then gui.clear(player) end
end

script.on_init(initialize)
script.on_load(markers.resume)
script.on_configuration_changed(initialize)
script.on_event("train-path-check", function(event)
  local player = game.get_player(event.player_index)
  if player then request(player, player.selected) end
end)
script.on_event(defines.events.on_gui_click, close)
script.on_event(defines.events.on_gui_closed, closed)
script.on_event(defines.events.on_player_removed, remove_player)
script.on_event(defines.events.on_player_changed_force, clear_player)
script.on_event(defines.events.on_forces_merged, function(event)
  for _, player in pairs(event.destination.players) do gui.clear(player) end
end)

script.on_event(defines.events.on_player_changed_surface, clear_player)
script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  if event.setting == "train-path-check-markers" then clear_player(event) end
end)
script.on_event({defines.events.on_pre_surface_deleted, defines.events.on_pre_surface_cleared}, function(event)
  for index, entry in pairs(storage.markers) do
    if entry.surface == event.surface_index then clear_player{player_index = index} end
  end
end)
