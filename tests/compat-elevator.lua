local fixtures = require("fixtures")
local se = "space-exploration"
local front, back = defines.rail_direction.front, defines.rail_direction.back

local function setup(ground, orbit, descending, extended)
  local x = 1160
  fixtures.prepare(ground, x + (extended and 115 or 24), -48, extended and 100 or 48, "grass-1", x - 24)
  fixtures.prepare(orbit, x + (extended and 115 or 52), -48, extended and 100 or 48, "se-space-platform-plating", x - 24)
  local placement = {
    name = "se-space-elevator", position = {x, 0}, direction = defines.direction.east,
    force = "player", raise_built = true
  }
  local satellites = remote.call(se, "get_satellites_launched", {force = game.forces.player})
  assert(satellites >= 2, "SE elevator unlock requires two launches")
  for _, entity in ipairs(ground.find_entities_filtered{area = {{x - 16, -16}, {x + 16, 16}}}) do
    if entity.valid then entity.destroy() end
  end
  local ground_ok = ground.can_place_entity(placement)
  local orbit_ok = orbit.can_place_entity(placement)
  local elevator = assert(ground.create_entity(placement),
    "SE elevator creation failed (ground placement " .. tostring(ground_ok) ..
    ", orbit placement " .. tostring(orbit_ok) .. ")")
  local info = assert(remote.call(se, "get_space_elevator_info", {unit_number = elevator.unit_number}))
  local opposite = assert(remote.call(se, "get_space_elevator_info", {unit_number = info.opposite.unit_number}))
  assert(info.opposite.surface == orbit)
  assert(info.train_stop.name == "se-space-elevator-train-stop")
  assert(info.train_stop.connected_rail.name == "se-space-elevator-legacy-straight-rail")

  local source, target = ground, orbit
  if descending then
    info, opposite = opposite, info
    source, target = orbit, ground
  end
  local rail = info.train_stop.connected_rail
  local side = rail.get_rail_end(front).location.position.y > rail.get_rail_end(back).location.position.y and front or back
  local approach_link
  for i = 1, extended and 34 or 14 do
    local ending = rail.get_rail_end(side)
    local rail_x = rail.position.x
    local next_rail
    for _, candidate in ipairs(ending.get_rail_extensions("rail")) do
      if candidate.name == "straight-rail" and candidate.position.x == rail_x then
        next_rail = fixtures.add(source, candidate.name, candidate.position.x, candidate.position.y, candidate.direction)
        break
      end
    end
    rail = assert(next_rail, "Could not extend SE elevator approach")
    if i == 3 then approach_link = rail end
    side = rail.get_rail_end(front).location.position.y > rail.get_rail_end(back).location.position.y and front or back
  end
  local exit
  local rail_names = {"se-space-elevator-legacy-straight-rail", "se-space-elevator-legacy-curved-rail"}
  for _, hidden in ipairs(target.find_entities_filtered{name = rail_names, position = info.opposite.position, radius = 18}) do
    for _, ending in ipairs{hidden.get_rail_end(front), hidden.get_rail_end(back)} do
      for _, candidate in ipairs(ending.get_rail_extensions("rail")) do
        if candidate.name == "straight-rail" and candidate.position.x > x + 9 and
          (candidate.direction == defines.direction.east or candidate.direction == defines.direction.west) and
          (not exit or candidate.position.x < exit.position.x) then
          exit = candidate
        end
      end
    end
  end
  assert(exit, "SE elevator needs a straight rail exit on the orbit side")
  for offset = 0, extended and 88 or 20, 2 do
    fixtures.add(target, exit.name, exit.position.x + offset, exit.position.y, exit.direction)
  end
  local space_train = script.active_mods["se-space-trains"]
  local stock_name = space_train and "space-locomotive" or "locomotive"
  local fuel = space_train and "space-train-battery-pack" or "coal"
  local stock = fixtures.add(source, stock_name, rail.position.x, rail.position.y - (extended and 24 or 4))
  assert(stock.insert{name = fuel, count = 20} == 20)
  elevator.products_finished = 20000
  return {stock = stock, stock_name = stock_name, train = stock.train, elevator = elevator, ground = ground, orbit = orbit,
    local_stop = info.train_stop, remote_stop = opposite.train_stop, approach_link = approach_link,
    source = source, target = target, exit = exit.position, fuel = fuel}
end

local function tick(case, tick, expect, check)
  if tick == 1 or tick == 61 then
    for _, surface in ipairs{case.ground, case.orbit} do
      local buffer = assert(surface.find_entities_filtered{name = "se-space-elevator-energy-interface"}[1])
      buffer.energy = buffer.electric_buffer_size
    end
  elseif tick == 120 then
    local info = remote.call(se, "get_space_elevator_info", {unit_number = case.elevator.unit_number})
    check("SE fixture has a constructed and powered elevator", info.constructed and info.powered)
    case.train.schedule = {current = 1, records = {{station = case.remote_stop.backer_name}}}
    case.train.manual_mode = false
    expect("SE orbit-side stop requested from planet", "unknown", case,
      function(r) return r.reason == "cross-surface" end)
    local link = case.approach_link
    local position, direction = link.position, link.direction
    assert(link.destroy())
    case.train.schedule = {current = 1, records = {{station = case.local_stop.backer_name}}}
    expect("SE elevator stop is disconnected after approach rail removal", "disconnected", case)
    fixtures.add(case.ground, "straight-rail", position.x, position.y, direction)
    case.train.manual_mode = true
    case.train.manual_mode = false
    expect("SE train can route to the custom elevator stop on hidden rail", "live-route", case,
      function() return case.train.path_end_stop == case.local_stop end)
  elseif tick == 540 and case.stock.valid then
    local schedule = case.train.get_schedule()
    local record = schedule.get_record{schedule_index = schedule.current}
    local info = remote.call(se, "get_space_elevator_info", {unit_number = case.elevator.unit_number})
    print("SURFACE SE elevator still awaiting transfer: " .. serpent.line{
      position = case.stock.position, state = case.train.state, constructed = info.constructed,
      powered = info.powered, record = record
    })
  elseif tick == 840 then
    local x = case.elevator.position.x
    local moved = case.orbit.find_entities_filtered{name = case.stock_name, area = {{x - 25, -25}, {x + 25, 32}}}[1]
    local where = case.stock.valid and serpent.line{
      position = case.stock.position, state = case.train.state, speed = case.train.speed
    } or "original stock invalid"
    check("SE elevator moved the train to orbit and invalidated the original stock", moved and not case.stock.valid, case.stock_name .. ", " .. where)
    if moved then
      local train = moved.train
      train.schedule = {current = 1, records = {{station = case.local_stop.backer_name}}}
      train.manual_mode = false
      expect("SE moved stock is diagnosed on its new surface", "unknown", {train = train, stock = moved},
        function(r) return r.reason == "cross-surface" end)
    end
  end
end

return {setup = setup, tick = tick}
