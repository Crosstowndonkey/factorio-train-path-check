local markers = {}
local supported = {disconnected = true, unavailable = true, unattached = true, rejected = true}

-- Only the marked side needs rechecking. Never repeat the graph or path search.
local turns = defines.rail_connection_direction
local function stale(entry)
  if not rendering.get_object_by_id(entry.ids[1]) then return true end
  if not entry.stock.valid or not entry.train.valid or entry.stock.train ~= entry.train
    or not entry.target.valid or entry.stock.force ~= entry.force then return true end
  local edge = entry.edge
  if edge then
    if not edge.rail.valid then return true end
    for _, turn in ipairs{turns.left, turns.straight, turns.right} do
      if edge.rail.get_connected_rail{rail_direction = edge.side, rail_connection_direction = turn} then
        return true
      end
    end
  end
end

local function expire()
  for index, entry in pairs(storage.markers) do
    if stale(entry) then markers.clear(index) end
  end
end

function markers.resume()
  if storage.markers and next(storage.markers) then script.on_nth_tick(15, expire) end
end

function markers.clear(index)
  local entry = storage.markers[index]
  if not entry then return end
  storage.markers[index] = nil
  if not next(storage.markers) then script.on_nth_tick(15, nil) end
  for _, id in ipairs(entry.ids) do
    local object = rendering.get_object_by_id(id)
    if object then object.destroy() end
  end
end

function markers.show(player, result, selection)
  if not supported[result.code] or not result.target or
    not player.mod_settings["train-path-check-markers"].value then return end
  local surface = result.target.surface
  local entry = {surface = surface.index, ids = {}, position = result.endpoint, destination = result.endpoint,
    stock = selection, train = selection.train, force = player.force, target = result.target, edge = result.nearest}
  local function ring(position, color, radius)
    local object = rendering.draw_circle{surface = surface, target = position, players = {player},
      forces = {player.force}, color = color, radius = radius, width = 6, filled = false, time_to_live = 1200}
    entry.ids[#entry.ids + 1] = object.id
  end
  ring(result.endpoint, {0.1, 0.85, 1}, 1.6)
  if result.nearest then
    entry.position = result.nearest.position
    ring(entry.position, {1, 0.55, 0.05}, 0.85)
  end
  local first = not next(storage.markers)
  storage.markers[player.index] = entry
  if first then markers.resume() end
  return true
end

function markers.focus(player, destination)
  local entry = storage.markers[player.index]
  local mode = player.controller_type
  if entry and not stale(entry) and (mode == defines.controllers.character or mode == defines.controllers.remote
    or mode == defines.controllers.god) then
    local ok = pcall(player.set_controller, {type = defines.controllers.remote,
      surface = entry.surface, position = destination and entry.destination or entry.position})
    if ok then return true end
  end
  player.print({"train-path-check.no-map"})
end

return markers
