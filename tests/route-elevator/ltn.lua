local fixtures = require("fixtures")
local ltn = {}
local red = defines.wire_connector_id.circuit_red

local function signal(section, slot, kind, name, amount)
  section.set_slot(slot, {value = {type = kind, name = name, quality = "normal", comparator = "="}, min = amount})
end

local function station(surface, x, y, direction, name, circuit_x, circuit_y)
  local stop = assert(surface.create_entity{
    name = "logistic-train-stop", position = {x, y}, force = "player", direction = direction, raise_built = true
  })
  stop.backer_name = name
  assert(stop.connected_rail)
  local lamp = assert(surface.find_entities_filtered{
    name = "logistic-train-stop-input", position = stop.position, radius = 3
  }[1])
  local combinator = fixtures.add(surface, "constant-combinator", circuit_x, circuit_y)
  assert(combinator.get_wire_connector(red, true).connect_to(lamp.get_wire_connector(red, true)))
  local section = combinator.get_or_create_control_behavior().add_section()
  signal(section, 1, "virtual", "ltn-network-id", 1)
  return stop, section
end

function ltn.setup(case)
  local stock = case.stock.position
  local p = case.exit
  case.depot, case.depot_signals = station(case.source, stock.x + 2, stock.y - 8,
    defines.direction.north, "Elevator QA depot", stock.x + 6, stock.y - 8)
  case.provider, case.provider_signals = station(case.source, stock.x + 2, stock.y - 18,
    defines.direction.north, "Elevator QA provider", stock.x + 6, stock.y - 18)
  case.arrival, case.request_signals = station(case.target, p.x + 68, p.y + 2,
    defines.direction.east, "Elevator QA requester", p.x + 68, p.y + 6)
  signal(case.depot_signals, 2, "virtual", "ltn-depot", 1)
  signal(case.provider_signals, 2, "item", "iron-plate", 4000)
end

function ltn.begin(case)
  remote.call("se-ltn-glue", "connect_elevator", case.elevator, 1)
  local train = case.stock.train
  train.schedule = {current = 1, records = {{station = case.depot.backer_name,
    wait_conditions = {{type = "inactivity", compare_type = "and", ticks = 300}}}}}
  train.manual_mode = false
  print("LTN departure fixture " .. serpent.line{
    position = case.stock.position, depot = case.depot.position, provider = case.provider.position,
    path = train.has_path, state = train.state
  })
end

function ltn.started(case, train, check, pass)
  local schedule = train.get_schedule()
  local record = schedule.get_record{schedule_index = schedule.current}
  print("LTN replacement at start " .. serpent.line{current = schedule.current, records = schedule.get_records(),
    path = train.has_path})
  if record and record.temporary and record.rail then
    pass("glue inserted a requester rail waypoint on the replacement train", record.rail.surface == case.target)
    local result = check(train.front_stock, "live-route")
    assert(result.destination[1] == "train-path-check.temporary-rail")
    case.target_waypoint = true
  end
end

function ltn.tick(case, check, pass)
  local stock = case.replacement or case.stock
  if not stock.valid then return end
  local train = stock.train
  if train.station == case.depot and not case.requested then
    signal(case.request_signals, 2, "item", "iron-plate", -2000)
    case.requested = true
    print("LTN requester signal enabled at tick " .. game.tick)
  end
  local schedule = train.get_schedule()
  if schedule.current == 0 then return end
  local record = schedule.get_record{schedule_index = schedule.current}
  if game.tick % 600 == 0 then
    print("LTN state " .. serpent.line{
      tick = game.tick, current = schedule.current, records = schedule.get_records(),
      state = train.state, position = stock.position, surface = stock.surface.name
    })
  end
  if train.has_path and record and record.temporary and record.rail then
    local key = stock.surface == case.source and "source_waypoint" or "target_waypoint"
    if not case[key] then
      pass("dispatcher created a local rail waypoint on " .. stock.surface.name, record.rail.surface == stock.surface)
      local result = check(stock, "live-route")
      assert(result.destination[1] == "train-path-check.temporary-rail")
      case[key] = true
    end
  end
  if train.station == case.provider and not case.loaded then
    for _, wagon in ipairs(train.cargo_wagons) do
      if train.get_item_count("iron-plate") < 2000 then
        wagon.insert{name = "iron-plate", count = 2000 - train.get_item_count("iron-plate")}
      end
    end
    pass("fixture supplied dispatcher-requested cargo at LTN provider", train.get_item_count("iron-plate") == 2000)
    case.loaded = true
  end
  if case.finished and train.station == case.arrival then
    pass("real cross-surface LTN delivery reached requester after the elevator",
      case.source_waypoint and case.target_waypoint and train.get_item_count("iron-plate") == 2000)
    print("COMPLETE ltn")
    script.finish_test(true)
  end
end

return ltn
