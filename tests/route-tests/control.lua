local function find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid and child.name == name then return child end
    local found = child.valid and find(child, name)
    if found then return found end
  end
end
local test = require("test-mode")
local fixtures = require("fixtures")
local add, prepare, fixture = fixtures.add, fixtures.prepare, fixtures.fixture
local signal_tests = require("signal-tests")
local direction = defines.direction
local rail_direction = defines.rail_direction
local signal_a = {type = "virtual", name = "signal-A"}
local panel_name = "train-path-check-panel"

local function call(method, ...)
  return remote.call("route-check-test", method, ...)
end

local function check(name, passed, detail)
  print((passed and "PASS " or "FAIL ") .. name .. (detail and " [" .. tostring(detail) .. "]" or ""))
  if not passed then storage.failed = true end
end

local function snapshot(train)
  local schedule = train.get_schedule()
  local reservations = {}
  for _, stop in ipairs(game.train_manager.get_train_stops{surface = train.front_stock.surface}) do
    local count = stop.trains_count
    if count ~= 0 then reservations[stop.unit_number] = count end
  end
  return serpent.line({
    train.state, train.manual_mode, train.has_path, train.path_end_stop and train.path_end_stop.unit_number,
    train.speed, schedule.current, schedule.get_records(), schedule.get_interrupts(), reservations
  }, {comment = false})
end

local function expect(name, expected, case, evidence, method, ...)
  local before = snapshot(case.train)
  local result
  if method == "failure" then
    result = call(method, case.train, ...)
  else
    result = call("check", case.stock, game.forces.player)
  end
  local cross_surface = false
  if storage.suites and expected == "disconnected" and type(result.destination) == "string" then
    -- The compatibility matrix creates copies of the same fixture names on multiple surfaces.
    local stock = case.train.front_stock
    for _, stop in ipairs(game.train_manager.get_train_stops{station_name = result.destination, force = stock.force}) do
      if stop.surface ~= stock.surface then
        expected, cross_surface = "unknown", true
        break
      end
    end
  end
  check(name, result.code == expected
    and (not cross_surface or result.physical == false and result.reason == "cross-surface")
    and (not evidence or evidence(result)),
    result.code .. (result.reason and "/" .. result.reason or "") ..
    (result.available and (" available=" .. result.available .. ", full=" .. result.full .. ", disabled=" .. result.disabled) or ""))
  check(name .. " preserves train and reservations", before == snapshot(case.train))
  return result
end

local function active(case)
  local schedule = case.train.get_schedule()
  return schedule.get_record{schedule_index = schedule.current}
end


local function wire(entity, other)
  local red = defines.wire_connector_id.circuit_red
  assert(entity.get_wire_connector(red, true).connect_to(other.get_wire_connector(red, true)))
end

local function add_signal(rail, side, inbound, name)
  local ending = rail.get_rail_end(side)
  local spot = inbound and ending.in_signal_location or ending.out_signal_location
  return add(rail.surface, name or "rail-signal", spot.position.x, spot.position.y, spot.direction)
end

local function extension(rail, side, wanted)
  for _, candidate in ipairs(rail.get_rail_end(side).get_rail_extensions("rail")) do
    if candidate.name == wanted then
      return add(rail.surface, wanted, candidate.position.x, candidate.position.y, candidate.direction)
    end
  end
  error("No extension " .. wanted)
end

local function make_suite(primary, label)
  local tile
  if primary and primary.platform then
    tile = "space-platform-foundation"
  elseif label and label:find("^SE orbit") then
    tile = "se-space-platform-plating"
  end
  local function at_surface(name, max_x, min_y, max_y)
    local suffix = primary and ("-" .. primary.index) or ""
    local surface = game.create_surface(name .. suffix)
    prepare(surface, max_x, min_y, max_y)
    return surface
  end
  local surface = primary or at_surface("route-test", 336)
  if primary then prepare(surface, 372, nil, nil, tile or nil, nil, not surface.platform) end
  local function region(name, start, width, min_y, max_y)
    if not primary then return at_surface(name, width, min_y, max_y), 0 end
    prepare(surface, start + width, min_y, max_y, tile or nil, start - 12, not surface.platform)
    return surface, start
  end
  local other = at_surface("other-side", 96)
  local c = {}
  c.surface, c.other, c.label = surface, other, label
  c.normal = fixture(surface, 0, "Normal", {wagon = true})
  local old_name = "Rename me " .. surface.index
  c.renamed = fixture(surface, 10, "Before renaming " .. surface.index, {stop_name = old_name})
  c.renamed.stop.backer_name = "Renamed " .. surface.index
  -- Request the old name after the rename, independently of schedule propagation.
  c.renamed.train.schedule = {current = 1, records = {{station = old_name}}}
  c.renamed.name = old_name
  c.deleted = fixture(surface, 20, "Delete me")
  c.deleted.stop.destroy()
  c.gap = fixture(surface, 30, "Gap", {gap = 0})
  c.reverse = fixture(surface, 40, "Reverse", {reverse = true})
  c.full = fixture(surface, 50, "Full", {limit = 0})
  c.disabled = fixture(surface, 60, "Disabled", {disabled = true, limit = 5})
  c.disabled_dupe = fixture(surface, 70, "Unused", {stop_name = "Disabled", limit = 0})
  c.remote = fixture(surface, 80, "Remote", {stop_name = "Local"})
  c.remote_stop = fixture(other, 0, "Remote")
  c.unattached = fixture(surface, 90, "Unattached")
  while c.unattached.stop.connected_rail do
    assert(c.unattached.stop.connected_rail.destroy())
  end
  c.literal = fixture(surface, 100, "[item=iron-plate] Café", {temp_name = true, gap = 0})
  c.case = fixture(surface, 110, "CAFÉ", {stop_name = "café"})
  c.foreign = fixture(surface, 120, "Foreign")
  c.foreign.stop.force = game.forces["route-other-force"] or game.create_force("route-other-force")
  c.nofuel = fixture(surface, 130, "No fuel", {fuel = false})
  c.temp = fixture(surface, 140, "Temporary", {temporary = true, gap = 0})
  c.temp.train.schedule = {current = 1, records = {
    {rail = c.temp.rails[-20], temporary = true, wait_conditions = {{type = "time", ticks = 120}}}
  }}
  c.dupe = fixture(surface, 150, "Dupe", {fuel = false})
  c.dupe_broken = fixture(surface, 160, "Unused broken", {stop_name = "Dupe", gap = 0})
  c.dupe_broken2 = fixture(surface, 170, "Unused broken 2", {stop_name = "Dupe", gap = 0})
  c.dupe_remote = fixture(other, 10, "Dupe")
  local reversed, reversed_x = region("reversed-duplicates", 400, 40)
  c.dupe_first = fixture(reversed, reversed_x, "Reversed duplicates", {gap = 0})
  c.dupe_second = fixture(reversed, reversed_x + 10, "Reversed duplicates", {fuel = false})
  c.full_connected = fixture(surface, 180, "Full linked", {limit = 0})
  c.broken_available = fixture(surface, 190, "Unused available", {stop_name = "Full linked", gap = 0})
  c.broken_available.stop.trains_limit = 4
  c.own = fixture(surface, 200, "Own reservation", {limit = 1, fuel = false})
  c.positive_full = fixture(surface, 210, "Own reservation", {stop_name = "Unused"})
  c.manual = fixture(surface, 220, "Manual")
  c.manual.train.manual_mode = true
  c.normal.train.schedule = {current = 1, records = {{station = "Normal", wait_conditions = {{type = "time", ticks = 3600}}}}}
  c.empty = fixture(surface, 230, "Empty")
  c.empty.train.get_schedule().clear_records()
  c.destroyed = fixture(surface, 240, "Destroyed")
  c.destroyed.stock.destroy()
  c.spare = fixture(surface, 250, "Spare", {fuel = false})
  c.twoheaded = fixture(surface, 260, "Rear", {rear = true, fuel = false})
  c.signal = fixture(surface, 270, "Signals")
  local blocker = add_signal(c.signal.rails[0], rail_direction.front, false)
  local block_control = blocker.get_or_create_control_behavior()
  block_control.close_signal = true
  block_control.circuit_condition = {first_signal = signal_a, comparator = "=", constant = 0}
  wire(blocker, add(surface, "medium-electric-pole", 274, 0))
  local edge, edge_x = region("route-qa", 480, 80)
  c.chain_wait = fixture(edge, edge_x, "Occupied block")
  c.chain_signal = add_signal(c.chain_wait.rails[0], rail_direction.front, false, "rail-chain-signal")
  add_signal(c.chain_wait.rails[-8], rail_direction.front, false)
  c.occupier = add(edge, "locomotive", edge_x, -14)
  c.wait_only = fixture(edge, edge_x + 10, "Wait-only source")
  c.rebuild = fixture(edge, edge_x + 20, "Rebuild", {gap = 0, fuel = false})
  c.wrong_track = fixture(edge, edge_x + 30, "Only on the next track", {stop_name = "Wrong track", fuel = false})
  c.next_track = fixture(edge, edge_x + 40, "Only on the next track", {fuel = false})
  for y = 16, 24, 2 do add(edge, "straight-rail", edge_x + 60, y) end
  c.wagon_only = add(edge, "cargo-wagon", edge_x + 60, 20)
  if not primary and game.planets.vulcanus then
    local planet = game.planets.vulcanus.create_surface()
    prepare(planet, 32)
    c.planet_source = fixture(edge, 50, "Only on Vulcanus", {stop_name = "Same surface"})
    c.planet_stop = fixture(planet, 0, "Only on Vulcanus", {fuel = false})
  end
  c.oneway = fixture(surface, 290, "One way")
  c.oneway_signal = add_signal(c.oneway.rails[0], rail_direction.front, true)
  c.dispatch = fixture(surface, 300, "Normal dispatch")
  c.dispatch.train.schedule = {current = 1, records = {
    {station = "Dispatch override", temporary = true}, {station = "Normal dispatch"}
  }}
  c.interrupt = fixture(surface, 310, "Normal interrupt")
  c.interrupt.train.manual_mode = true
  local schedule = c.interrupt.train.get_schedule()
  schedule.add_interrupt{name = "Test interrupt", targets = {{station = "Interrupt override"}}}
  schedule.activate_interrupt(1)
  c.interrupt.train.manual_mode = false
  c.rear_stop = add(surface, "train-stop", 258, 34, direction.south)
  c.rear_stop.backer_name = "Rear departure"
  local spare_stop = add(surface, "train-stop", 248, 32, direction.south)
  spare_stop.backer_name = "Spare rear"
  c.twoheaded.rear.insert{name = "coal", count = 20}
  c.chain = fixture(surface, 280, "Circuit limit")
  local stop_control = c.chain.stop.get_or_create_control_behavior()
  stop_control.set_trains_limit = true
  stop_control.trains_limit_signal = signal_a
  wire(c.chain.stop, add(surface, "medium-electric-pole", 284, -20))
  c.chain.train.manual_mode = true
  c.junction = fixture(surface, 320, "Junction")
  c.branch = extension(c.junction.rails[0], rail_direction.front, "curved-rail-a")
  local loop_surface, loop_x = region("rail-loop", 600, 64, -64, 64)
  c.loop = fixture(loop_surface, loop_x + 48, "Loop", {start = 10})
  c.loop_goal = add(loop_surface, "straight-rail", loop_x + 58, -20)
  local ending = c.loop.rails[10].get_rail_end(rail_direction.front)
  for i = 1, 16 do
    local heading = (ending.location.direction + 15) % 16
    for _, candidate in ipairs(ending.get_rail_extensions("rail")) do
      if candidate.goal.direction == heading then
        local rail = add(loop_surface, candidate.name, candidate.position.x, candidate.position.y, candidate.direction)
        ending = rail.get_rail_end(rail_direction.front)
        if ending.location.direction ~= heading then ending = rail.get_rail_end(rail_direction.back) end
        if i == 1 then c.loop_first = rail end
        if i == 16 then c.loop_last = rail end
        break
      end
    end
  end
  local long, long_x = region("long-rail", 704, 32, -48, 1110)
  c.long_goal = add(long, "straight-rail", long_x + 20, -20)
  c.long = fixture(long, long_x, "Long rail", {finish = 1100, reverse = true})
  if primary then
    -- The topology cap fixture needs every link to survive ambient planet damage.
    for _, rail in pairs(c.long.rails) do rail.destructible = false end
  end
  local cap, cap_x = region("stop-cap", 768, 196, -52, 48)
  c.cap = fixture(cap, cap_x, "Stop cap", {gap = 0})
  c.cap_stops = {}
  for x = 10, 160, 10 do
    local stop = add(cap, "train-stop", cap_x + x + 2, -20)
    stop.backer_name = "Stop cap"
    c.cap_stops[#c.cap_stops + 1] = stop
  end
  local dense, dense_x = region("dense-stops", 1000, 88, -48, 80)
  c.dense = fixture(dense, dense_x, "Dense name", {gap = 0})
  for x = 12, 84, 4 do
    for y = -42, 74, 4 do
      local stop = add(dense, "train-stop", dense_x + x, y)
      stop.backer_name = "Dense name"
    end
  end
  if prototypes.entity["elevated-straight-rail"] then
    c.upper = add(surface, "elevated-straight-rail", 30, 20)
    c.support = add(surface, "rail-support", 30, 20)
    c.ramp = fixture(surface, 330, "Ramp", {start = 10})
    local ramp = extension(c.ramp.rails[10], rail_direction.front, "rail-ramp")
    local upper_side = rail_direction.front
    if ramp.get_rail_end(upper_side).location.rail_layer ~= defines.rail_layer.elevated then
      upper_side = rail_direction.back
    end
    c.upper_segment = extension(ramp, upper_side, "elevated-straight-rail")
    c.upper_goal = extension(c.upper_segment, rail_direction.front, "elevated-straight-rail")
  end
  return c
end

local compat = nil -- COMPAT MODULE

script.on_init(function()
  if compat then
    storage.suites = compat.setup(make_suite)
    storage.cases = assert(storage.suites[1])
  else
    storage.cases = make_suite()
  end
  storage.other = storage.cases.other
  storage.signal_cases = signal_tests.setup()
  -- A separate player index leaves the gameplay fixtures' request clocks untouched.
  if test.arg ~= "route-install" and remote.interfaces["route-check-test"] then
    storage.saved_request_index = 234
    call("seed_render", storage.cases.gap.stock)
    assert(call("admit", storage.saved_request_index, game.tick))
    storage.saved_request_tick = game.tick
  end
end)

local function gui_tests(tick)
  local player = assert(game.get_player(1))
  local case = storage.cases.gap
  if tick == 120 then
    local input = prototypes.custom_input["train-path-check"]
    check("custom input has its default key", input and input.key_sequence == "CONTROL + SHIFT + T")
  elseif tick == 121 then
    call("input", player.index)
    local frame = player.gui.screen[panel_name]
    check("registered input handles empty selection", frame and find(frame, "tpc-reason").caption[1] == "train-path-check.selection")
    call("migrate", nil)
    local result = call("request", player.index, case.stock)
    frame = player.gui.screen[panel_name]
    check("request creates one snapshot panel", result.code == "disconnected" and frame and frame.location.x == 8 and find(frame, "tpc-reason").caption[1] == "train-path-check.disconnected",
      frame and serpent.line(find(frame, "tpc-reason").caption))
    local rings = call("rings", player.index)
    check("two private rings on train surface", #rings == 2 and rings[1].surface == case.stock.surface
      and #rings[1].players == 1 and rings[1].players[1] == player and rings[1].forces[1] == player.force
      and rings[1].time_to_live == 1200)
    check("actual ring positions", rings[1].target.position.x == case.stop.position.x
      and rings[1].target.position.y == case.stop.position.y and rings[2].target.position.y == 2)
    check("rapid same-player request throttled", call("request", player.index, case.stock).code == "throttled")
    check("throttle clears both rings", not rings[1].valid and not rings[2].valid)
    local previous = frame
    frame = player.gui.screen[panel_name]
    check("throttle replaces snapshot with one new panel", not previous.valid and frame.valid
      and find(frame, "tpc-reason").caption[1] == "train-path-check.throttled")
    local unrelated = player.gui.screen.add{type = "frame", name = "route-unrelated"}
    local fake_close = unrelated.add{type = "button", name = "train-path-check-close"}
    call("close", player.index, fake_close)
    check("unrelated close button leaves snapshot in place", player.gui.screen[panel_name] == frame)
    unrelated.destroy()
    call("close", player.index, find(frame, "train-path-check-close"))
    check("close removes panel", not player.gui.screen[panel_name])
    call("request", player.index, case.stock)
    frame = player.gui.screen[panel_name]
    call("closed", player.index, nil)
    check("closing a native GUI leaves the snapshot in place", frame and frame.valid)
    call("closed", player.index, frame)
    check("standard GUI close event destroys the snapshot", not player.gui.screen[panel_name])
    call("panel_test", player, case)
  elseif tick == 182 then
    call("request", player.index, case.stock)
    local rings = call("rings", player.index)
    call("remove", player.index)
    check("player removal destroys rings", #rings == 2 and not rings[1].valid and not rings[2].valid)
    check("reopen after cooldown", player.gui.screen[panel_name] ~= nil)
    call("migrate", 0)
    local schema, last, shared = call("state", player.index)
    check("older schema clears panel and cooldown", schema == 2 and not last and not shared and not player.gui.screen[panel_name])
    call("request", player.index, case.stock)
    call("migrate", nil)
    check("absent schema clears obsolete panel", not player.gui.screen[panel_name])
    call("request", player.index, case.stock)
    player.force = game.forces["route-other-force"]
    check("force change clears panel", not player.gui.screen[panel_name])
    call("remove", player.index)
    local _, last_removed = call("state", player.index)
    check("player removal handler clears cooldown", not last_removed)
    player.force = game.forces.player
    call("request", player.index, case.stock)
    local other = storage.other
    game.delete_surface(other)

    local source = game.create_force("route-test-merge")
    player.force = source
    call("migrate", 0)
    call("request", player.index, case.stock)
    game.merge_forces(source, game.forces.player)

  elseif tick == 188 then
    check("force merge clears previous force's panel", not player.gui.screen[panel_name],
      player.force.name)
    call("migrate", nil)
    local requested = call("request", player.index, case.stock)
    check("new snapshot after merge", requested.code == "disconnected", requested.code)

  elseif tick == 190 then
    check("surface deletion leaves a safe text snapshot",
      not game.get_surface("other-side") and player.gui.screen[panel_name] ~= nil,
      tostring(game.get_surface("other-side")) .. "/" .. tostring(player.gui.screen[panel_name]))
    case.stop.destroy()
    local frame = player.gui.screen[panel_name]
    check("removed endpoint leaves a safe snapshot", frame and find(frame, "tpc-reason").caption[1] == "train-path-check.disconnected")
  elseif tick == 250 then
    check("refresh observes removed endpoint", call("request", player.index, case.stock).code == "missing")
    check("missing has no marker", #call("rings", player.index) == 0)
    call("migrate", 0)
    call("request", player.index, storage.cases.loop.stock)
    storage.deleted_ring = assert(call("rings", player.index)[1])
    game.delete_surface(storage.cases.loop.stock.surface)
  elseif tick == 252 then
    check("marked surface deleted", not storage.deleted_ring.valid and not game.get_surface("rail-loop")
      and not player.gui.screen[panel_name])
    storage.old_ring = call("marker_qa", player, storage.cases)
  elseif tick == 271 then
    check("rebuilt train stale marker removed", not storage.old_ring.valid)
    call("migrate", 0)
    local temp = storage.cases.temp
    call("request", player.index, temp.stock)
    storage.old_ring = assert(call("rings", player.index)[2])
    add(temp.stock.surface, "straight-rail", 140, 0)
  elseif tick == 295 then
    check("repair clears open end", not storage.old_ring.valid)
    storage.old_ring = assert(call("map_test", player, storage.cases))
  elseif tick == 1510 then
    check("TTL removes rendering and storage", not storage.old_ring.valid and not call("has_marker", player.index))
  elseif tick == 1515 or tick == 1580 or tick == 1610 or tick == 1660 or tick == 1690 then
    signal_tests.gui(tick, player, storage.signal_cases, call, check)
  elseif tick == 1695 then
    print("COMPLETE route-gui")
    test.finish(not storage.failed)
  end
end

local function run(c)
  if c.label then
    print("SURFACE classifier " .. c.label)
    call("migrate", 0)
  end
  local access, why = call("accessibility", {accessible = {false, true}, amount_accessible = 0, steps_count = 1}, 1, 1000)
  check("overlong malformed probe response is inconclusive", access == nil and why == "probe-invalid",
    tostring(access) .. "/" .. tostring(why))
  access, why = call("accessibility", {accessible = {}, amount_accessible = 0, steps_count = 1}, 1, 1000)
  check("missing probe flag is inconclusive", access == nil and why == "probe-invalid")
  local physical, reason = call("empty_rail_seeds", c.gap.rails[-20])
  check("empty occupied-rail result is inconclusive", physical == nil and reason == "no-seeds")
  physical, reason = call("unsupported_rail_identity", c.gap.rails[-20])
  check("unidentified occupied rail is inconclusive", physical == nil and reason == "topology")
  local absent = function(r) return not r.other_surface end
  check("first index admitted", call("admit", 1, 120))
  check("second index throttled at the same tick", not call("admit", 2, 120))
  check("second index admitted after six ticks", call("admit", 2, 126))
  check("first index still has a cooldown after shared interval", not call("admit", 1, 132))
  check("first index admitted at sixty ticks", call("admit", 1, 180))
  call("migrate", 0)
  check("no selection", call("check", nil, game.forces.player).code == "selection")
  check("non-rolling selection", call("check", c.normal.stop, game.forces.player).code == "selection")
  check("destroyed stock", call("check", c.destroyed.stock, game.forces.player).code == "selection")
  check("foreign train", call("check", c.normal.stock, game.forces["route-other-force"]).code == "foreign")
  check("wagon resolves same train", c.normal.wagon.train == c.normal.train and
    call("check", c.normal.wagon, game.forces.player).destination == "Normal")
  check("other native state without a path does not trigger failure analysis",
    call("native_without_path", c.gap.stock).code == "native-other")
  expect("manual", "manual", c.manual)
  expect("empty schedule", "no-schedule", c.empty)
  local accepted, message = pcall(function()
    c.wait_only.train.schedule = {current = 1, records = {
      {temporary = true, wait_conditions = {{type = "time", ticks = 120}}}
    }}
  end)
  check("engine rejects an active wait-only schedule entry",
    not accepted and message:find("must specify station or rail", 1, true), message)
  expect("unsupported wait-only input is inconclusive", "unknown", c.wait_only,
    function(r) return r.reason == "target" and r.destination == nil end,
    "failure", {temporary = true, wait_conditions = {{type = "time", ticks = 120}}})
  check("wagon-only consist is manual", call("check", c.wagon_only, game.forces.player).code == "manual")
  expect("fuel-empty train on adjacent wrong track", "disconnected", c.wrong_track)
  expect("initial disconnected stock", "disconnected", c.rebuild)
  local old_train, lost_stock = c.rebuild.train, c.rebuild.stock
  local rebuild_x = c.rebuild.rails[20].position.x
  assert(lost_stock.destroy())
  check("stale train and selection invalid after destruction",
    not old_train.valid and call("check", lost_stock, game.forces.player).code == "selection")
  add(c.rebuild.stop.surface, "straight-rail", rebuild_x, 0)
  c.rebuild.stock = add(c.rebuild.stop.surface, "locomotive", rebuild_x, 20)
  c.rebuild.train = c.rebuild.stock.train
  c.rebuild.train.schedule = {current = 1, records = {{station = "Rebuild"}}}
  c.rebuild.train.manual_mode = false
  -- (No fuel in this one or in "own reservation": "no-fuel" is only said of a train that has a path.)
  expect("rebuilt train uses repaired track", "no-fuel", c.rebuild, function() return c.rebuild.train.has_path end)
  if c.planet_stop then
    check("remote fixture belongs to Vulcanus", c.planet_stop.stop.surface.planet.name == "vulcanus")
    expect("same-force match on another planet", "unknown", c.planet_source, function(r) return r.other_surface and r.reason == "cross-surface" end)
    expect("planet-local train has a valid route", "live-route", c.planet_stop)
  end
  expect("existing path", "live-route", c.normal)
  check("mid-path fixture is moving under automatic control",
    c.normal.train.state == defines.train_state.on_the_path and c.normal.train.speed ~= 0)
  expect("out of fuel with path", "no-fuel", c.nofuel, function(r) return not r.dry and c.nofuel.stock.get_fuel_inventory().is_empty() end)
  expect("renamed stop", "missing", c.renamed, function(r) return absent(r) and r.destination == c.renamed.name end)
  expect("deleted stop", "missing", c.deleted, absent)
  expect("case-sensitive stop names", "missing", c.case, absent)
  expect("same name on a foreign force", "missing", c.foreign, absent, "failure", active(c.foreign))
  expect("same name only on another surface", "unknown", c.remote, function(r) return r.other_surface and r.reason == "cross-surface" end)
  expect("local stop and remote duplicate", "probe-route", c.dupe, function(r) return r.available == 3 end,
    "failure", active(c.dupe))
  expect("named unattached stop", "unattached", c.unattached, function(r) return r.unattached == 1 end)
  expect("limit zero", "unavailable", c.full, function(r) return r.full == 1 and r.limit == 0 and r.native_full end)
  expect("mixed circuit-disabled and full duplicates", "unavailable", c.disabled, function(r) return r.disabled == 1 and r.full == 1 end)
  expect("positive capacity reserved by another train", "unavailable", c.positive_full,
    function(r) return r.full == 1 and r.reserved == 1 and r.limit == 1 end)
  expect("own reservation retains live route", "no-fuel", c.own, function() return c.own.train.has_path and c.own.stop.trains_count == 1 end)
  expect("live full status preserves contradictory availability", "unavailable", c.full_connected,
    function(r) return r.native_full and r.available == 1 and r.full == 1 end,
    "failure", active(c.full_connected), nil, true)
  expect("full connected duplicate with disconnected available stop", "disconnected", c.full_connected,
    function(r) return r.available == 1 and r.full == 1 end)
  expect("circuit-driven train limit", "unavailable", c.chain,
    function(r) return r.full == 1 and r.disabled == 0 and r.limit == 0 end, "failure", active(c.chain))
  expect("circuit-disabled stop with spare numerical capacity", "unavailable", c.disabled,
    function(r) return r.disabled == 1 and c.disabled.stop.trains_count < c.disabled.stop.trains_limit end)
  expect("dispatcher-style current override", "missing", c.dispatch,
    function(r) return r.destination == "Dispatch override" and active(c.dispatch).temporary end)
  expect("generated interrupt row", "missing", c.interrupt,
    function(r) return r.destination == "Interrupt override" and active(c.interrupt).created_by_interrupt end)
  expect("single one-way signal rejects otherwise connected path", "rejected", c.oneway,
    function(r) return r.cause == "signal" and r.count == 1 and r.marks[1] == c.oneway_signal end)
  local side = c.oneway.rails[0].get_rail_end(rail_direction.front)
  local spot = side.out_signal_location
  add(c.oneway.stock.surface, "rail-signal", spot.position.x, spot.position.y, spot.direction)
  expect("paired signal permits the route", "probe-route", c.oneway, nil, "failure", active(c.oneway))
  local branch_route = false
  if c.label then
    local branch = c.branch
    branch_route = game.train_manager.request_train_path{type = "path", train = c.junction.train,
      goals = {branch.get_rail_end(rail_direction.front), branch.get_rail_end(rail_direction.back)}}.found_path
  end
  expect("junction branch connects", branch_route and "probe-route" or "rejected", c.junction,
    function(r) return branch_route or r.physical end, "failure", {rail = c.branch})
  local circular = false
  local turns = defines.rail_connection_direction
  for _, side in ipairs{rail_direction.front, rail_direction.back} do
    for _, turn in ipairs{turns.left, turns.straight, turns.right} do
      if c.loop_last and c.loop_last.get_connected_rail{rail_direction = side, rail_connection_direction = turn} == c.loop_first then
        circular = true
      end
    end
  end
  check("fixture closes the rail loop", circular)
  local tail = call("failure", c.loop.train, {rail = c.loop_goal}).nearest
  check("loop has only its open tail", tail and tail.rail == c.loop.rails[34] and tail.position.y == 36)
  local branch = call("failure", c.junction.train, {rail = c.gap.rails[-20]}).nearest
  check("branch search picks the closest actual end", branch and branch.rail == c.branch
    and branch.position.x == 320 and branch.position.y == -5,
    branch and serpent.line(branch.position))
  local gap = call("failure", c.gap.train, {rail = c.gap.rails[-20]})
  check("straight gap uses edge, never center", gap.nearest and gap.nearest.rail == c.gap.rails[2]
    and gap.nearest.position.x == 31 and gap.nearest.position.y == 2,
    gap.nearest and serpent.line(gap.nearest.position))
  expect("loop search exhausts disconnected component", "disconnected", c.loop, nil, "failure", {rail = c.loop_goal})
  expect("two-headed train can depart from the rear", "probe-route", c.twoheaded, nil,
    "failure", {station = "Rear departure"})
  c.twoheaded.train.schedule = {current = 1, records = {{station = "Rear departure"}}}
  expect("native path uses the rear-facing destination", "live-route", c.twoheaded,
    function(r) return r.destination == "Rear departure" and c.twoheaded.train.path_end_stop == c.rear_stop end)
  expect("front-only train cannot depart from the rear", "rejected", c.spare,
    function(r) return r.cause == "reverse" end,
    "failure", {station = "Spare rear"})
  expect("missing rail", "disconnected", c.gap)
  expect("reverse stop is physically connected but rejected", "rejected", c.reverse,
    function(r) return r.physical and r.cause == "side" end)
  expect("literal UTF-8 icon temporary name", "disconnected", c.literal, function(r) return r.destination == c.literal.name and active(c.literal).temporary end)
  expect("undirected temporary rail", "disconnected", c.temp, nil, "failure", {rail = c.temp.rails[-20]})
  expect("native temporary rail with wait conditions", "disconnected", c.temp,
    function() return #active(c.temp).wait_conditions == 1 end)
  expect("mixed record", "unknown", c.temp, function(r) return r.reason == "target" end,
    "failure", {station = "Gap", rail = c.temp.rails[-20]})
  expect("missing row", "unknown", c.temp, function(r) return r.reason == "target" end, "failure", nil)
  expect("cross-surface rail", "unknown", c.temp, function(r) return r.reason == "invalid-rail" end,
    "failure", {rail = c.remote_stop.rails[-20]})
  expect("non-nil invalid rail handle", "unknown", c.temp, function(r) return r.reason == "invalid-rail" end,
    "failure", {rail = {valid = false}})
  local removed = c.temp.rails[-30]
  removed.destroy()
  expect("removed rail", "unknown", c.temp, function(r) return r.reason == "target" end,
    "failure", {rail = removed})
  expect("front-directed waypoint", "probe-route", c.dupe, nil,
    "failure", {rail = c.dupe.rails[-20], rail_direction = rail_direction.front})
  expect("back-directed waypoint", "rejected", c.dupe, nil,
    "failure", {rail = c.dupe.rails[-20], rail_direction = rail_direction.back})
  expect("connected route positive control", "probe-route", c.dupe, nil, "failure", active(c.dupe))
  expect("disconnected local duplicates with a matching stop on another surface", "unknown", c.dupe_broken,
    function(r) return r.available == 3 and r.physical == false and r.reason == "cross-surface" end,
    "failure", {station = "Dupe"})
  c.dupe_remote.stop.backer_name = "Remote duplicate"
  expect("disconnected duplicates", "disconnected", c.dupe_broken, function(r) return r.available == 3 end,
    "failure", {station = "Dupe"})
  c.dupe.stop.backer_name = "Renamed duplicate"
  expect("two disconnected targets from original train", "disconnected", c.dupe, function(r) return r.available == 2 end,
    "failure", {station = "Dupe"})
  c.dupe.stop.backer_name = "Dupe"
  expect("reachable duplicate wins with renamed stop", "probe-route", c.dupe, nil, "failure", {station = "Dupe"})
  local forward = game.train_manager.get_train_stops{station_name = "Dupe", surface = c.dupe.stock.surface, force = game.forces.player}
  local backward = game.train_manager.get_train_stops{station_name = "Reversed duplicates",
    surface = c.dupe_second.stock.surface, force = game.forces.player}
  check("reachable duplicate occurs in different goal positions", (forward[1] == c.dupe.stop) ~= (backward[1] == c.dupe_second.stop))
  expect("reachable duplicate wins in reversed order", "probe-route", c.dupe_second,
    function(r) return r.available == 2 end, "failure", active(c.dupe_second))
  expect("graph frontier is capped", "unknown", c.long, function(r) return r.reason == "rail-cap" end,
    "failure", {rail = c.long_goal}, {stops = 16, rails = 512, steps = 1})
  expect("exact exhausted rail component", "disconnected", c.gap, nil,
    "failure", active(c.gap), {stops = 16, rails = 17, steps = 1})
  expect("negative engine answer at cap", "unknown", c.reverse, function(r) return r.physical and r.reason == "step-cap" end,
    "failure", active(c.reverse), {stops = 16, rails = 512, steps = 1})
  expect("positive engine answer at cap", "probe-route", c.dupe, function(r) return r.steps == 1 end,
    "failure", active(c.dupe), {stops = 16, rails = 512, steps = 1})
  expect("graph proves disconnect when engine caps", "disconnected", c.gap, function(r) return r.steps == 1 end,
    "failure", active(c.gap), {stops = 16, rails = 512, steps = 1})
  expect("stop cap plus one", "unknown", c.cap, function(r) return r.reason == "stop-cap" end)
  c.cap_stops[16].destroy()
  expect("exact stop cap", "disconnected", c.cap, function(r) return r.available == 16 and r.unattached == 15 end)
  expect("oversized lookup with 571 identical names", "unknown", c.dense, function(r) return r.reason == "stop-cap" end)
  if c.upper then
    check("fixture has valid elevated rail support", c.support.valid)
    check("rail support is not rolling stock", call("check", c.support, game.forces.player).code == "selection")
    expect("path across a ramp", "probe-route", c.ramp, nil, "failure", {rail = c.upper_goal})
    local ramp_end = c.upper_segment.get_rail_end(rail_direction.back).location.position
    c.upper_segment.destroy()
    local edge = call("failure", c.ramp.train, {rail = c.upper_goal}).nearest
    check("ramp ends exactly at removed elevated rail", edge and edge.layer == defines.rail_layer.elevated
      and edge.position.x == ramp_end.x and edge.position.y == ramp_end.y)
    expect("broken elevated segment", "disconnected", c.ramp, nil, "failure", {rail = c.upper_goal})
    expect("coincident ground/elevated rails are disconnected", "disconnected", c.gap, nil,
      "failure", {rail = c.upper})
  else
    check("base-only rail prototype set", not script.active_mods["elevated-rails"] and not script.active_mods["space-age"])
  end
end

local function multiplayer_followup()
  local followup = storage.multiplayer_followup
  local case = storage.cases.gap
  check("second player admitted when shared cooldown expires",
    call("request", followup.second, case.stock).code == "disconnected")
  check("first player still has the individual cooldown",
    call("request", followup.first, case.stock).code == "throttled")
  local second = game.get_player(followup.second)
  check("first player's throttle leaves second's snapshot", second.gui.screen[panel_name].children[2].caption[1] ==
    "train-path-check.disconnected")
  storage.multiplayer_followup = nil
  storage.reload_player = followup.second
  storage.reload_tick = game.tick
  game.server_save("route-multiplayer-panel")
  print("COMPLETE route-multiplayer")
end

local compat_rewrites = nil -- COMPAT REWRITES
local compat_qa = nil -- COMPAT QA

local function tick_suite(c, event)
  if c.signal.train.state == defines.train_state.arrive_signal and not c.braking then
    c.braking = true
    expect("braking for a red signal", "arrive-signal", c.signal)
  elseif event.tick == 120 then
    run(c)
    if c.label then compat_rewrites(c.surface, fixture, expect, check) end
    if compat_qa then compat_qa.surface(c, check) end
  elseif compat_qa and event.tick == 121 then
    compat_qa.verify_deleted(c, check)
  elseif event.tick == 300 then
    local lookup_timer = helpers.create_profiler()
    local capped = 0
    for _ = 1, 100 do
      if call("check", c.dense.stock, game.forces.player).reason == "stop-cap" then capped = capped + 1 end
    end
    lookup_timer.stop()
    log({"", "100 oversized lookups: ", lookup_timer})
    check("oversized identical-name stress batch", capped == 100)
    local graph_timer = helpers.create_profiler()
    local exhausted = 0
    for _ = 1, 100 do
      if call("failure", c.long.train, {rail = c.long_goal}).reason == "rail-cap" then exhausted = exhausted + 1 end
    end
    graph_timer.stop()
    log({"", "100 large-network checks: ", graph_timer})
    check("large network stress batch", exhausted == 100)
  elseif event.tick == 340 then
    if not storage.signals_checked then
      storage.signals_checked = true
      signal_tests.run(storage.signal_cases, call, check)
      check("a reserved block was observed", storage.signal_cases.reserved_done)
    end
    expect("waiting at a station", "wait-station", c.normal, function(r) return not r.dry end)
    expect("waiting at a red signal", "wait-signal", c.signal,
      function(r) return r.cause == "circuit" and r.marks[1].type == "rail-signal" end)
    local blocked = c.chain_wait
    expect("occupied exit behind chain signal remains a valid route", "wait-signal", blocked,
      function(r) return blocked.train.has_path and blocked.train.signal == c.chain_signal
        and r.cause == "stopped" and r.marks[1] == c.occupier end)
    check("observed braking for red signal", c.braking)
  end
end

script.on_event(defines.events.on_tick, function(event)
  if storage.profile_finished then return end
  if storage.multiplayer_followup and event.tick == storage.multiplayer_followup.tick then
    multiplayer_followup()
  elseif storage.reload_tick and event.tick > storage.reload_tick and #game.connected_players == 0 then
    local player = assert(game.get_player(storage.reload_player))
    local frame = player.gui.screen[panel_name]
    check("open snapshot survives save/reload", frame and find(frame, "tpc-reason").caption[1] == "train-path-check.disconnected")
    check("request timestamp survives save/reload", select(2, call("state", player.index)) == storage.reload_tick)
    check("reloaded cooldown still applies", call("request", player.index, storage.cases.gap.stock).code == "throttled")
    storage.reload_tick = nil
    print("COMPLETE route-reload")
  elseif test.arg == "route-install" then
    local schema, last, shared = call("state", 1)
    check("existing save loads current schema with empty cooldowns", schema == 2 and not last and not shared)
    local player = game.get_player(1)
    check("existing save can run a diagnostic request",
      (player and call("request", 1, nil).code == "selection" and player.gui.screen[panel_name] ~= nil)
      or (not player and call("model_request", 1, nil, game.forces.player).code == "selection"))
    print("COMPLETE route-install")
    test.finish(not storage.failed)
  elseif test.arg == "route-upgrade" then
    local case = storage.cases.gap
    if event.tick == 1 then
      local _, last, shared = call("state", storage.saved_request_index)
      check("2.0 to 2.1 upgrade loads updated checker",
        script.active_mods["train-path-check"] == "1.4.0" and last == storage.saved_request_tick
        and shared == storage.saved_request_tick)
      check("2.0 to 2.1 upgrade preserves train and destination", active(case).station == "Gap"
        and case.stock.valid and case.train.state == defines.train_state.no_path)
      check("2.0 throttle still applies immediately after upgrade",
        call("request", 1, case.stock).code == "throttled")
    elseif event.tick == 6 then
      local result = call("request", 1, case.stock)
      local frame = game.get_player(1).gui.screen[panel_name]
      check("updated checker diagnoses the imported train and builds a real panel", result.code == "disconnected"
        and frame and find(frame, "tpc-reason").caption[1] == "train-path-check.disconnected", result.code)
      print("COMPLETE route-upgrade")
      test.finish(not storage.failed)
    end
  elseif test.arg == "route-gui-model" then
    call("model_gui", storage.cases.gap.stock)
    print("COMPLETE route-gui-model")
    test.finish(true)
  elseif test.arg == "route-gui" then
    gui_tests(event.tick)
  elseif test.arg == "route-reload-storage" or test.arg == "route-uninstall" then
    local player = game.get_player(1)
    local frame = player and player.gui.screen[panel_name]
    local case = storage.cases.gap
    check("save round trip retains train, destination and disconnected state",
      case.stock.valid and case.train.valid and case.train.state == defines.train_state.no_path and case.stop.valid
        and active(case).station == "Gap")
    if test.arg == "route-reload-storage" then
      check("saved rendering ID resolves and can be removed", call("restore_render"))
      local schema, last, shared = call("state", storage.saved_request_index)
      check("per-player and shared timestamps survive save/reload",
        schema == 2 and last == storage.saved_request_tick and shared == storage.saved_request_tick)
      check("saved cooldown applies to the stored player index", not call("admit", storage.saved_request_index, game.tick))
    else
      check("save opens after uninstall with train unchanged and input absent",
        not frame and not prototypes.custom_input["train-path-check"] and not script.active_mods["train-path-check"])
    end
    print("COMPLETE " .. test.arg)
    test.finish(not storage.failed)
  else
    signal_tests.tick(storage.signal_cases, call, check)
    if storage.suites then
      for _, c in ipairs(storage.suites) do tick_suite(c, event) end
    else
      tick_suite(storage.cases, event)
    end
    if compat_qa then
      compat_qa.tick(storage.cases, event, check, storage.elevator)
      if event.tick > 0 and test.arg == "route-compat-qa" and script.active_mods.LogisticTrainNetwork then
        if event.tick == 1 then storage.ltn_delivery = compat_qa.ltn.build() end
        compat_qa.ltn.tick(storage.ltn_delivery, event, expect, check)
      end
    end
    if test.arg == "route-compat-se" then
      if event.tick == 1 then
        assert(game.get_player(1), "SE elevator fixture needs a player force initialized by the engine")
        storage.elevator = compat.elevator_setup(storage.suites[1].surface, storage.suites[2].surface)
      end
      compat.elevator_tick(storage.elevator, event.tick, expect, check)
      if event.tick == 401 or event.tick == 481 then
        local suite = storage.suites[event.tick == 401 and 1 or 2]
        local result = call("request", 1, suite.temp.stock)
        local rings = call("rings", 1)
        check("private endpoint and gap rings on " .. suite.label, result.code == "disconnected"
          and #rings == 2 and rings[1].surface == suite.surface and rings[2].surface == suite.surface
          and rings[2].target.position.x == 141 and rings[2].target.position.y == 2
          and rings[2].players[1] == game.get_player(1))
      end
      if event.tick == 840 then
        print("COMPLETE route-tests")
        test.finish(not storage.failed)
      end
    elseif test.arg == "route-compat-qa" then
      if event.tick == (storage.ltn_delivery and 1200 or 380) then
        if storage.ltn_delivery then
          check("observed a complete LTN schedule rewrite", storage.ltn_delivery.rewritten)
        end
        print("COMPLETE route-tests")
        test.finish(not storage.failed)
      end
    elseif event.tick == 340 then
      print("COMPLETE route-tests")
    end
  end
end)

-- These checks run when the scratch test map is hosted with two real clients.
script.on_event(defines.events.on_player_joined_game, function()
  local players = game.connected_players
  if not game.is_multiplayer() or #players ~= 2 or storage.multiplayer_checked then return end
  local first, second = players[1], players[2]
  local case = storage.cases.gap
  local result = call("request", first.index, case.stock)
  local panel = first.gui.screen[panel_name]
  check("first multiplayer request gets a private snapshot", result.code == "disconnected" and
    panel and not second.gui.screen[panel_name])
  check("second player shares the global throttle", call("request", second.index, case.stock).code == "throttled")
  check("second panel leaves first unchanged", panel.valid and
    find(panel, "tpc-reason").caption[1] == "train-path-check.disconnected")
  storage.multiplayer_checked = true
  storage.multiplayer_followup = {tick = game.tick + 6, first = first.index, second = second.index}
end)
