local function find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid and child.name == name then return child end
    local found = child.valid and find(child, name)
    if found then return found end
  end
end
local fixtures = require("fixtures")
local elevator = require("compat-elevator")
local se = "space-exploration"
local checker = "route-elevator-check"
local panel_name = "train-path-check-panel"
local mode = script.test_arg or require("capture-mode")
local ltn = mode == "ltn" and require("ltn")

local function pass(label, condition, detail)
  assert(condition, label .. (detail and ": " .. detail or ""))
  print("PASS " .. label)
end

local function surface(zone_name)
  local zone = assert(remote.call(se, "get_zone_from_name", {zone_name = zone_name}))
  return assert(remote.call(se, "zone_get_make_surface", {zone_index = zone.index}))
end

local function check(stock, code, reason)
  if not remote.interfaces[checker] then return end
  local result = remote.call(checker, "check", stock, game.forces.player)
  pass(code .. (reason and " " .. reason or "") .. " for " .. (type(result.destination) == "string" and result.destination or "selection/waypoint"),
    result.code == code and result.reason == reason, serpent.line(result))
  return result
end

local function schedule(case, records)
  local train = case.stock.train
  train.manual_mode = true
  train.schedule = {current = 1, records = records}
  train.manual_mode = false
end

local function station(surface, name, x, y, direction, prototype)
  local stop = assert(surface.create_entity{
    name = prototype or "train-stop", position = {x, y}, direction = direction, force = "player", raise_built = true
  })
  stop.backer_name = name
  assert(stop.connected_rail, "stop has no rail: " .. name)
  return stop
end

local function setup()
  local ground = surface("Nauvis")
  remote.call(se, "launch_satellite", {force_name = "player", surface = ground, count = 2})
  local case = elevator.setup(ground, surface("Nauvis Orbit"), mode == "down", true)
  local p = case.exit

  case.wagon = fixtures.add(case.source, "space-cargo-wagon", case.stock.position.x, case.stock.position.y + 7)
  for offset = 14, 21, 7 do
    local wagon = fixtures.add(case.source, "space-cargo-wagon", case.stock.position.x, case.stock.position.y + offset)
    assert(wagon.train == case.stock.train)
    case.last_wagon = wagon
  end
  assert(case.wagon.train == case.stock.train)
  if ltn then
    ltn.setup(case)
  else
    case.arrival = station(case.target, "[img=entity/train-stop] " .. case.target.name .. " QA",
      p.x + 68, p.y + 2, defines.direction.east)
    assert(case.wagon.insert{name = "iron-plate", count = 73} == 73)
  end
  storage.case = case
end

local function begin(case)
  local info = remote.call(se, "get_space_elevator_info", {unit_number = case.elevator.unit_number})
  pass("real SE elevator is constructed and powered", info.constructed and info.powered)
  local remote_name = case.remote_stop.backer_name
  local local_name = case.local_stop.backer_name
  pass("SE names retain the icon, zone and direction suffixes",
    remote_name:find("[img=entity/se-space-elevator]", 1, true) and remote_name:find("Nauvis", 1, true)
    and remote_name:find(mode == "down" and " ↑" or " ↓", 1, true)
    and local_name:find(mode == "down" and " ↓" or " ↑", 1, true),
    remote_name .. " / " .. local_name)

  schedule(case, {{station = remote_name}})
  local result = check(case.stock, "unknown", "cross-surface")
  if result then assert(result.destination == remote_name) end

  schedule(case, {{station = case.arrival.backer_name}})
  check(case.stock, "unknown", "cross-surface")
  local x = case.stock.position.x
  for y = -30, 36, 2 do fixtures.add(case.source, "straight-rail", x - 18, y) end
  local duplicate = station(case.source, case.arrival.backer_name, x - 16, 20, defines.direction.north)
  schedule(case, {{station = case.arrival.backer_name}})
  check(case.stock, "unknown", "cross-surface")
  duplicate.destroy()

  local link = case.approach_link
  local position, direction = link.position, link.direction
  link.destroy()
  schedule(case, {{station = local_name}})
  check(case.stock, "disconnected")
  schedule(case, {{station = remote_name}})
  check(case.stock, "unknown", "cross-surface")
  fixtures.add(case.source, "straight-rail", position.x, position.y, direction)
  schedule(case, {{station = local_name}, {station = case.arrival.backer_name,
    wait_conditions = {{type = "time", ticks = 7200, compare_type = "and"}}}})
  pass("restored approach has a native path to the tagged elevator stop", case.stock.train.path_end_stop == case.local_stop)
  check(case.stock, "live-route")
end

local function outcome(case, train)
  local stock = assert(case.target.find_entities_filtered{name = "space-locomotive"}[1])
  local cargo = train.get_item_count("iron-plate")
  local battery = stock.get_fuel_inventory().get_item_count(case.fuel)
  local burner = stock.burner
  local train_schedule = train.get_schedule()
  local records = train_schedule.get_records()
  pass("replacement train arrived with all four carriages and original cargo", #train.carriages == 4 and cargo == 73)
  pass("arrival retained the expected schedule and active index", #records == 2 and train_schedule.current == 2
    and records[1].station == case.local_stop.backer_name and records[2].station == case.arrival.backer_name)
  local burning = burner.currently_burning and burner.currently_burning.name.name
  pass("replacement locomotive retains battery fuel", battery > 0 or burning == case.fuel,
    serpent.line{battery = battery, burning = burning, remaining = burner.remaining_burning_fuel})
  print("OUTCOME " .. serpent.line({
    surface = stock.surface.name, schedule = records, current = train_schedule.current, cargo = cargo,
    battery = battery, fuel = burning, remaining = burner.remaining_burning_fuel,
    manual = train.manual_mode, carriages = #train.carriages
  }, {sortkeys = true, comment = false}))
  print("COMPLETE " .. mode)
  if script.test_arg then script.finish_test(true) end
end

local function started(event)
  local case = storage.case
  if not case or event.old_surface_index ~= case.source.index then return end
  assert(event.train.front_stock.surface == case.target and case.stock.valid)
  case.started = game.tick
  if ltn then ltn.started(case, event.train, check, pass) end
  case.replacement = assert(case.target.find_entities_filtered{name = "space-locomotive"}[1])
  print("PASS SE start event exposes replacement on " .. case.target.name .. " before original destruction at tick " .. game.tick)
end

local function finished(event)
  local case = storage.case
  if not case or event.old_surface_index ~= case.source.index then return end
  pass("SE finish event confirms complete four-carriage transfer", not event.stranded
    and #event.train.carriages == 4 and game.tick > case.started and not case.stock.valid and not case.last_wagon.valid, tostring(game.tick))
  case.finished = true
end

if mode then
  script.on_event(defines.events.se_on_train_teleport_started, started)
  script.on_event(defines.events.se_on_train_teleport_finished, finished)
  script.on_event(defines.events.on_tick, function(event)
    local player = game.get_player(1)
    if mode == "capture" and not player then return end
    assert(player)
    if not storage.first_tick then storage.first_tick = event.tick end
    local tick = event.tick - storage.first_tick + 1
    if mode == "reload" or mode == "remove" then
      if not storage.resumed then
        local case = assert(storage.case)
        pass("loaded a genuine in-progress split across both surfaces", not case.finished
          and case.replacement.valid and case.last_wagon.valid and not case.stock.valid)
        if mode == "reload" then
          pass("snapshot was restored with the saved game", player.gui.screen[panel_name] ~= nil)
          remote.call(checker, "verify_storage")
        else
          pass("removing mod removed its panel and runtime interface",
            not player.gui.screen[panel_name] and not remote.interfaces[checker])
        end
        storage.resumed = true
      end
    elseif tick == 1 then
      setup()
    elseif tick == 2 or tick == 61 then
      for _, surface in ipairs{storage.case.source, storage.case.target} do
        local buffer = assert(surface.find_entities_filtered{name = "se-space-elevator-energy-interface"}[1])
        buffer.energy = buffer.electric_buffer_size
      end
    elseif tick == 120 then
      if ltn then ltn.begin(storage.case) else begin(storage.case) end
    end
    local case = storage.case
    if ltn then
      if tick >= 120 then ltn.tick(case, check, pass) end
      return
    end
    if not case or not case.started then return end
    if not case.examined and event.tick >= case.started and not case.stock.valid then
      pass("mid-crossing fixture has invalid original locomotive and live stock on both surfaces",
        not case.finished and not case.stock.valid and case.last_wagon.valid and case.replacement.valid)
      check(case.stock, "selection")
      if remote.interfaces[checker] then
        player.set_controller{type = defines.controllers.editor}
        game.tick_paused = false
        local position = case.replacement.position
        player.teleport({position.x + 3, position.y}, case.target)
        player.selected = case.replacement
        pass("engine selected the replacement locomotive", player.selected == case.replacement)
        remote.call(checker, "input", player.index)
        print("PASS registered hotkey handler used the selected replacement")
        local panel = assert(player.gui.screen[panel_name])
        pass("replacement diagnosis rendered a destination snapshot mid-crossing",
          find(panel, "tpc-destination").caption[2] == case.arrival.backer_name)
        remote.call(checker, "verify_storage")
      end
      case.examined = true
      if mode == "capture" then
        print("CHECKPOINT mid-transfer at tick " .. event.tick)
        game.auto_save("elevator-mid")
      end
    end
    if case.finished and case.replacement.train.station == case.arrival then
      outcome(case, case.replacement.train)
    end
  end)
end
