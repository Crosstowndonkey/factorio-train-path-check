local diagnose = require("scripts.diagnose")
local gui = require("scripts.gui")
local markers = require("scripts.markers")
local schema = 1

local function initialize()
  storage.markers = storage.markers or {}
  if storage.schema == schema and type(storage.last_request) == "table" then return end
  storage.schema = schema
  storage.last_request = {}
  storage.global_request = nil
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

local function close(event)
  local element = event.element
  if element.valid and (element.name == gui.close_name or element.name == gui.map_name) then
    local player = game.get_player(event.player_index)
    if player and element.parent == player.gui.screen[gui.frame_name] then
      if element.name == gui.close_name then
        gui.clear(player)
      elseif markers.focus(player) and element.valid then
        -- Keep the center of remote view clear of the snapshot.
        element.parent.auto_center = false
        element.parent.location = {8, 80}
      end
    end
  end
end

local function closed(event)
  local element = event.element
  if not (element and element.valid and element.name == gui.frame_name) then return end
  local player = game.get_player(event.player_index)
  if player and element == player.gui.screen[gui.frame_name] then gui.clear(player) end
end

local function remove_player(event)
  markers.clear(event.player_index)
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
