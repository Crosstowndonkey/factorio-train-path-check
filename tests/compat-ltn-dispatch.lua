local function find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid and child.name == name then return child end
    local found = child.valid and find(child, name)
    if found then return found end
  end
end
local fixtures = require("fixtures")
local red = defines.wire_connector_id.circuit_red

local function set_signal(section, slot, kind, name, count)
  section.set_slot(slot, {value = {type = kind, name = name, quality = "normal", comparator = "="}, min = count})
end

local function build()
  local surface = game.create_surface("compat-ltn-delivery")
  fixtures.prepare(surface, 16, -128, 64)
  local function station(y, name)
    local stop = assert(surface.create_entity{
      name = "logistic-train-stop", position = {2, y}, force = "player", raise_built = true
    })
    stop.backer_name = name
    local lamp = assert(surface.find_entities_filtered{
      name = "logistic-train-stop-input", position = stop.position, radius = 3
    }[1])
    local combinator = fixtures.add(surface, "constant-combinator", 6, y)
    assert(combinator.get_wire_connector(red, true).connect_to(lamp.get_wire_connector(red, true)))
    local section = combinator.get_or_create_control_behavior().add_section()
    set_signal(section, 1, "virtual", "ltn-network-id", 1)
    return stop, section
  end

  for y = -110, 52, 2 do fixtures.add(surface, "straight-rail", 0, y) end
  local depot, depot_signal = station(10, "QA LTN depot")
  set_signal(depot_signal, 2, "virtual", "ltn-depot", 1)
  local provider, supply = station(-30, "QA LTN provider")
  set_signal(supply, 2, "item", "iron-plate", 4000)
  local _, demand = station(-70, "QA LTN requester")
  local stock = fixtures.add(surface, "locomotive", 0, 38)
  fixtures.add(surface, "cargo-wagon", 0, 45)
  assert(stock.insert{name = "coal", count = 20} == 20)
  local train = stock.train
  train.schedule = {current = 1, records = {{station = depot.backer_name, wait_conditions = {
    {type = "inactivity", compare_type = "and", ticks = 300}
  }}}}
  train.manual_mode = false
  return {stock = stock, train = train, depot = depot, provider = provider, demand = demand}
end

local function tick(case, event, expect, check)
  if case.rewritten then return end
  local player = assert(game.get_player(1))
  local train = case.train
  if not case.panel and event.tick > 430 and train.station == case.depot then
    local result = remote.call("route-check-test", "request", player.index, case.stock)
    case.panel = player.gui.screen["train-path-check-panel"]
    check("real LTN train has a depot snapshot before a delivery is requested",
      result.code == "wait-station" and result.destination == case.depot.backer_name)
    set_signal(case.demand, 2, "item", "iron-plate", -2000)
  elseif case.panel and train.has_path and train.station ~= case.depot then
    local schedule = train.get_schedule()
    local records = schedule.get_records()
    local current = schedule.get_record{schedule_index = schedule.current}
    case.rewritten = #records > 1
    if case.rewritten then
      check("real LTN dispatcher inserted a provider target",
        current.station == case.provider.backer_name or current.rail == case.provider.connected_rail)
      expect("check after native LTN dispatch", "live-route", case, function(result)
        return result.destination == case.provider.backer_name
          or type(result.destination) == "table" and result.destination[1] == "train-path-check.temporary-rail"
      end)
      check("LTN dispatch leaves the pre-dispatch panel intact", case.panel.valid
        and find(case.panel, "tpc-destination").caption[2] == case.depot.backer_name)
    end
  end
end

return {build = build, tick = tick}
