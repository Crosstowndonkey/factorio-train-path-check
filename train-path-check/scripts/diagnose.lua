local waiting = require("scripts.waiting")
local routefault = require("scripts.routefault")
local diagnose = {}
local states = defines.train_state
local front, back = defines.rail_direction.front, defines.rail_direction.back
local sides = {front, back}
local turns = {
  defines.rail_connection_direction.left,
  defines.rail_connection_direction.straight,
  defines.rail_connection_direction.right
}
local stock_types = {locomotive = true, ["cargo-wagon"] = true, ["fluid-wagon"] = true, ["artillery-wagon"] = true}
local limits = {stops = 16, rails = 512, steps = 10000}

local function identity(rail)
  return rail and rail.valid and rail.unit_number
end

local function connected(train, rails, cap, target)
  local goals = {}
  for _, rail in ipairs(rails) do
    local id = identity(rail)
    if not id then return nil, "topology" end
    goals[id] = true
  end

  local seeds = train.get_rails()
  if #seeds == 0 then return nil, "no-seeds" end
  local queue, seen = {}, {}
  local truncated, unsupported
  local function visit(rail)
    local id = identity(rail)
    if not id then
      unsupported = true
    elseif goals[id] then
      return true
    elseif not seen[id] then
      if #queue == cap then
        truncated = true
      else
        seen[id] = true
        queue[#queue + 1] = rail
      end
    end
    return false
  end

  for _, rail in ipairs(seeds) do
    if visit(rail) then return true end
  end
  local best, distance
  local index = 1
  while queue[index] do
    for _, side in ipairs(sides) do
      local linked = false
      for _, turn in ipairs(turns) do
        local rail = queue[index].get_connected_rail{rail_direction = side, rail_connection_direction = turn}
        if rail then linked = true end
        if rail and visit(rail) then return true end
      end
      if target and not linked then
        local location = queue[index].get_rail_end(side).location
        local pos = location.position
        local d = (pos.x - target.x)^2 + (pos.y - target.y)^2
        if not distance or d < distance then
          distance = d
          best = {position = pos, layer = location.rail_layer, rail = queue[index], side = side}
        end
      end
    end
    index = index + 1
  end

  if unsupported then return nil, "topology" end
  if truncated then return nil, "rail-cap" end
  return false, nil, best
end

local function accessibility(response, count, cap)
  if type(response) ~= "table" or type(response.accessible) ~= "table" then return nil, "probe-invalid" end
  local malformed = false
  for i = 1, count do
    local flag = response.accessible[i]
    if flag == true then return true end
    if flag ~= false then malformed = true end
  end
  local steps = response.steps_count
  if malformed or type(steps) ~= "number" or steps < 0 or response.amount_accessible ~= 0 then
    return nil, "probe-invalid"
  end
  for index in pairs(response.accessible) do
    if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > count then
      return nil, "probe-invalid"
    end
  end
  if steps >= cap then return nil, "step-cap" end
  return false
end

local function endpoint(result, entity)
  result.target = entity
  local position = entity.position
  result.endpoint = {x = position.x, y = position.y}
end

local function has_other_surface_stop(manager, name, force, local_count)
  return #manager.get_train_stops{station_name = name, force = force} > local_count
end

local function named_targets(manager, result, name, surface, force, cap)
  local filter = {station_name = name, surface = surface, force = force}
  local stops = manager.get_train_stops(filter)
  if #stops == 0 then
    result.other_surface = has_other_surface_stop(manager, name, force, 0)
    if result.other_surface then
      result.code, result.reason = "unknown", "cross-surface"
    else
      result.code = "missing"
    end
    return
  end
  if #stops == 1 then endpoint(result, stops[1]) end
  if #stops > cap then
    result.code, result.reason = "unknown", "stop-cap"
    return
  end

  filter.is_full = false
  local eligible = manager.get_train_stops(filter)
  filter.is_full, filter.is_disabled = nil, true
  local disabled = manager.get_train_stops(filter)
  local goals, rails = {}, {}
  for _, stop in ipairs(eligible) do
    local rail = stop.connected_rail
    if rail and rail.valid then
      goals[#goals + 1] = stop
      rails[#rails + 1] = rail
    end
  end
  result.available = #eligible
  result.disabled = #disabled
  result.full = #stops - #eligible - #disabled
  result.unattached = #eligible - #goals
  if #stops == 1 then
    result.reserved, result.limit = stops[1].trains_count, stops[1].trains_limit
  end
  if result.native_full or #eligible == 0 then
    result.code = "unavailable"
  elseif #goals == 0 then
    result.code = "unattached"
  else
    return goals, rails, #stops
  end
end

local function rail_targets(result, rail, direction, surface)
  if not identity(rail) or rail.surface ~= surface then
    result.code, result.reason = "unknown", "invalid-rail"
    return
  end
  result.destination = {"train-path-check.temporary-rail"}
  endpoint(result, rail)
  local goals = {}
  for _, side in ipairs(sides) do
    if direction == nil or direction == side then
      local goal = rail.get_rail_end(side)
      if goal and goal.valid then goals[#goals + 1] = goal end
    end
  end
  if #goals ~= (direction == nil and 2 or 1) then
    result.code, result.reason = "unknown", "invalid-rail"
    return
  end
  return goals, {rail}
end

local function blame(result, fault)
  result.code, result.cause = "rejected", fault.cause
  if fault.signals then
    result.count, result.marks = #fault.signals, {}
    for i = 1, math.min(#fault.signals, 8) do result.marks[i] = fault.signals[i] end
  elseif fault.stop and not result.target then
    endpoint(result, fault.stop)
  end
end

local function failure(train, record, result, surface, force, budget)
  local name, rail = record and record.station, record and record.rail
  local manager = game.train_manager
  local goals, rails, local_count
  if type(name) == "string" and name ~= "" and not rail then
    result.destination = name
    goals, rails, local_count = named_targets(manager, result, name, surface, force, budget.stops)
  elseif rail and not name then
    goals, rails = rail_targets(result, rail, record.rail_direction, surface)
    if goals and result.native_full then
      result.code = "unavailable"
      return result
    end
  else
    result.code, result.reason = "unknown", "target"
  end
  if not goals then return result end

  local response = manager.request_train_path{
    train = train, goals = goals, type = "all-goals-accessible", steps_limit = budget.steps
  }
  local access, probe_reason = accessibility(response, #goals, budget.steps)
  result.steps = type(response) == "table" and response.steps_count or nil
  if access then
    result.code = "probe-route"
    return result
  end

  local physical, graph_reason, nearest = connected(train, rails, budget.rails, result.endpoint)
  result.physical = physical
  result.probe_reason = probe_reason
  if physical == false and probe_reason ~= "probe-invalid" then
    if local_count and has_other_surface_stop(manager, name, force, local_count) then
      result.code, result.reason, result.other_surface = "unknown", "cross-surface", true
    else
      result.code, result.nearest = "disconnected", nearest
    end
    return result
  end

  -- Only when the pathfinder has said no outright, not when it gave up.
  local fault = access == false and routefault.find(train, goals)
  if fault then
    blame(result, fault)
  elseif physical and access == false then
    result.code = "rejected"
  else
    result.code, result.reason = "unknown", graph_reason or probe_reason
  end
  return result
end

function diagnose.check(entity, force)
  if not entity or not entity.valid or not stock_types[entity.type] then return {code = "selection"} end
  local train = entity.train
  local stock = train and train.valid and train.front_stock
  if not stock or not stock.valid then return {code = "selection"} end
  if stock.force ~= force then return {code = "foreign"} end

  local state = train.state
  local schedule = train.get_schedule()
  local current = schedule and schedule.current
  local record = current and current > 0 and schedule.get_record{schedule_index = current}
  local result = {surface = stock.surface.localised_name or stock.surface.name,
    surface_index = stock.surface.index}
  if record then
    if record.station and not record.rail then result.destination = record.station end
    if record.rail and not record.station then result.destination = {"train-path-check.temporary-rail"} end
  end

  local live_stop = train.has_path and train.path_end_stop
  if live_stop and live_stop.valid then result.destination = live_stop.backer_name end
  if state == states.wait_signal then result.code = "wait-signal"
  elseif state == states.arrive_signal then result.code = "arrive-signal"
  elseif state == states.wait_station then result.code = "wait-station"
  elseif train.has_path then
    -- A route is no use to a train that can't move.
    result.code = waiting.out_of_fuel(train) and "no-fuel" or "live-route"
  elseif train.manual_mode then result.code = "manual"
  elseif state == states.no_schedule then result.code = "no-schedule"
  elseif state == states.no_path or state == states.destination_full then
    result.native_full = state == states.destination_full
    return failure(train, record, result, stock.surface, stock.force, limits)
  else result.code = "native-other" end
  if state == states.wait_signal or state == states.arrive_signal then
    waiting.explain(train, stock.force, result)
  end
  -- Not the reason it is standing here, but it won't get away either.
  if state == states.wait_signal or state == states.wait_station or result.code == "manual" then
    result.dry = waiting.out_of_fuel(train)
  end
  return result
end

return diagnose
