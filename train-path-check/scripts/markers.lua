local markers = {}
local supported = {disconnected = true, unavailable = true, unattached = true, rejected = true}

-- Only the marked side needs rechecking. Never repeat the graph or path search.
local turns = defines.rail_connection_direction
local function stale(entry)
  if not rendering.get_object_by_id(entry.ids[1]) then return true end
  if not entry.stock.valid or not entry.train.valid or entry.stock.train ~= entry.train
    or (entry.target and not entry.target.valid) or entry.stock.force ~= entry.force then return true end
  for _, entity in ipairs(entry.watch or {}) do
    if not entity.valid then return true end
  end
  -- A ring explaining a wait means nothing once the train has moved on.
  if entry.waiting then
    local state = entry.train.state
    if state ~= defines.train_state.wait_signal and state ~= defines.train_state.arrive_signal then return true end
  end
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
  if not player.mod_settings["train-path-check-markers"].value then return end
  local target = supported[result.code] and result.target or nil
  if not target and not result.marks then return end
  local surface = target and target.surface.index or result.surface_index
  local entry = {surface = surface, ids = {}, stock = selection, train = selection.train, force = player.force,
    target = target, edge = result.nearest, watch = result.marks}
  local function ring(position, color, radius)
    local object = rendering.draw_circle{surface = surface, target = position, players = {player},
      forces = {player.force}, color = color, radius = radius, width = 6, filled = false, time_to_live = 1200}
    entry.ids[#entry.ids + 1] = object.id
  end
  if target then
    entry.position, entry.destination = result.endpoint, result.endpoint
    ring(result.endpoint, {0.1, 0.85, 1}, 1.6)
  end
  if result.nearest then
    entry.position = result.nearest.position
    ring(entry.position, {1, 0.55, 0.05}, 0.85)
  end
  if result.marks then
    local first = result.marks[1]
    entry.position, entry.follow = first.position, first
    entry.waiting = result.code == "wait-signal" or result.code == "arrive-signal"
    -- A ring drawn on the entity moves with a train.
    for _, entity in ipairs(result.marks) do ring(entity, {1, 0.55, 0.05}, 1.2) end
  end
  local first = not next(storage.markers)
  storage.markers[player.index] = entry
  if first then markers.resume() end
  return true
end

-- Moves the player's view there. False if this player can't use the map view just now.
function markers.go(player, surface, position)
  local mode = player.controller_type
  if mode == defines.controllers.character or mode == defines.controllers.remote or mode == defines.controllers.god then
    if pcall(player.set_controller, {type = defines.controllers.remote, surface = surface, position = position}) then
      return true
    end
  end
  player.print({"train-path-check.no-map"})
end

function markers.focus(player, destination)
  local entry = storage.markers[player.index]
  if entry and not stale(entry) then
    return markers.go(player, entry.surface, destination and entry.destination
      or entry.follow and entry.follow.position or entry.position)
  end
  player.print({"train-path-check.no-map"})
end

return markers
