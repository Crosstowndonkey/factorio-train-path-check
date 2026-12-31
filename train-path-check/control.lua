local diagnose = require("scripts.diagnose")
local gui = require("scripts.gui")
local markers = require("scripts.markers")
local stuck = require("scripts.stuck")
local list = require("scripts.list")
local schema = 2

local function initialize()
  storage.markers = storage.markers or {}
  storage.lists = storage.lists or {}
  if not storage.since then stuck.scan() end
  stuck.settings_changed()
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

-- A click in the list of stuck trains. Returns true if it was one.
local function list_click(player, element)
  local frame = list.frame(player)
  local check, show = element.tags.tpc_check, element.tags.tpc_show
  if not frame or element.get_mod() ~= script.mod_name then return end
  if element.name == list.close_name then
    list.clear(player)
  elseif element.name == list.refresh_name then
    if admit(player.index, game.tick) then list.show(player) end
  elseif check or show then
    local stock = storage.lists[player.index][check or show]
    if not (stock and stock.valid) then
      player.print({"train-path-check.stuck-gone"})
    elseif check then
      request(player, stock)
    else
      moving = player.index
      markers.go(player, stock.surface.index, stock.position)
      moving = nil
      if frame.valid and not player.opened then player.opened = frame end
    end
  else
    return
  end
  return true
end

local function close(event)
  local element = event.element
  if not element.valid then return end
  if list_click(game.get_player(event.player_index), element) then return end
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
  if not (element and element.valid) then return end
  local player = game.get_player(event.player_index)
  if player and element == list.frame(player) then
    list.clear(player)
    -- The check panel is next in line for Esc.
    local panel = player.gui.screen[gui.frame_name]
    if panel then player.opened = panel end
    return
  end
  if player and element == player.gui.screen[gui.frame_name] then gui.clear(player) end
end

local function remove_player(event)
  markers.clear(event.player_index)
  storage.selection[event.player_index] = nil
  storage.last_request[event.player_index] = nil
  storage.lists[event.player_index] = nil
end

local function clear_player(event)
  local player = game.get_player(event.player_index)
  if player then gui.clear(player) end
end

local function changed_force(event)
  clear_player(event)
  list.clear(game.get_player(event.player_index))
end

local function toggle_list(event)
  local player = game.get_player(event.player_index)
  if list.frame(player) then list.clear(player) elseif admit(player.index, game.tick) then list.show(player) end
end

-- The toolbar button puts a cursor in the player's hand: a click on a train checks it.
local function picked(event)
  if event.item ~= "train-path-check-tool" then return end
  local player = game.get_player(event.player_index)
  player.clear_cursor()
  request(player, event.entities[1])
end

script.on_init(initialize)
script.on_load(function()
  markers.resume()
  if storage.alerting then stuck.resume() end
end)
script.on_configuration_changed(initialize)
script.on_event("train-path-check", function(event)
  local player = game.get_player(event.player_index)
  if player then request(player, player.selected) end
end)
script.on_event("train-path-check-list", toggle_list)
script.on_event(defines.events.on_lua_shortcut, function(event)
  if event.prototype_name == "train-path-check-list" then toggle_list(event) end
end)
script.on_event({defines.events.on_player_selected_area, defines.events.on_player_alt_selected_area}, picked)
script.on_event(defines.events.on_train_changed_state, function(event) stuck.changed(event.train) end)
script.on_event(defines.events.on_train_created, function(event)
  -- Coupling and uncoupling make a new train out of the old ones.
  storage.since[event.old_train_id_1 or 0], storage.since[event.old_train_id_2 or 0] = nil, nil
  stuck.changed(event.train)
end)
script.on_event(defines.events.on_player_created, stuck.settings_changed)
script.on_event(defines.events.on_gui_click, close)
script.on_event(defines.events.on_gui_closed, closed)
script.on_event(defines.events.on_player_removed, remove_player)
script.on_event(defines.events.on_player_changed_force, changed_force)
script.on_event(defines.events.on_forces_merged, function(event)
  for _, player in pairs(event.destination.players) do changed_force{player_index = player.index} end
end)

script.on_event(defines.events.on_player_changed_surface, clear_player)
script.on_event(defines.events.on_runtime_mod_setting_changed, function(event)
  if event.setting == "train-path-check-markers" then clear_player(event) end
  if event.setting == "train-path-check-alert-minutes" then stuck.settings_changed() end
end)
script.on_event({defines.events.on_pre_surface_deleted, defines.events.on_pre_surface_cleared}, function(event)
  for index, entry in pairs(storage.markers) do
    if entry.surface == event.surface_index then clear_player{player_index = index} end
  end
end)
