-- Real layouts for the two signal checks, on their own surface. Each runs north along its own straight line.
local fixtures = require("fixtures")
local add, prepare = fixtures.add, fixtures.prepare
local direction = defines.direction
local front = defines.rail_direction.front
local tests = {}

local function line(surface, x, from, to)
  local rails = {}
  for y = from or -44, to or 40, 2 do rails[y] = add(surface, "straight-rail", x, y) end
  return rails
end

-- A signal at the north end of a rail: "north" lets northbound trains through, "south" southbound ones.
local function signal(rail, way, name)
  local ending = rail.get_rail_end(front)
  local spot = way == "north" and ending.out_signal_location or ending.in_signal_location
  return add(rail.surface, name or "rail-signal", spot.position.x, spot.position.y, spot.direction)
end

local function both(rail)
  return signal(rail, "north"), signal(rail, "south")
end

local function stop(surface, x, y, name, southbound)
  local entity = add(surface, "train-stop", x + (southbound and -2 or 2), y,
    southbound and direction.south or direction.north)
  entity.backer_name = name
  return entity
end

local function train(surface, x, y, destination, options)
  options = options or {}
  local stock = add(surface, "locomotive", x, y, options.south and direction.south or direction.north)
  if options.fuel ~= false then assert(stock.insert{name = "coal", count = 20} == 20) end
  if options.force then stock.force = options.force end
  if destination then
    stock.train.schedule = {current = 1, records = {
      {station = destination, wait_conditions = {{type = "time", ticks = 100000}}}}}
    stock.train.manual_mode = false
  end
  return stock
end

function tests.setup()
  local surface = game.create_surface("signal-tests")
  prepare(surface, 170, -1100, 70)
  local c = {surface = surface}

  -- A train waiting at a station in the block ahead.
  local rails = line(surface, 0)
  signal(rails[0], "north")
  stop(surface, 0, -40, "Sig far")
  stop(surface, 0, -20, "Sig mid")
  c.parked = train(surface, 0, -14, "Sig mid")
  c.behind_parked = train(surface, 0, 20, "Sig far")

  -- A queue two deep behind a train left in manual mode, then behind one with no fuel.
  local function queue(x, name, head_options, head_destination)
    local track = line(surface, x)
    signal(track[0], "north")
    signal(track[22], "north")
    stop(surface, x, -40, name)
    return train(surface, x, -14, head_destination, head_options), train(surface, x, 12, name),
      train(surface, x, 34, name)
  end
  c.manual_head, c.manual_middle, c.manual_tail = queue(10, "Sig manual queue")
  c.dry_head, c.dry_middle, c.dry_tail = queue(20, "Sig dry queue", {fuel = false}, "Sig dry queue")

  -- Two trains head on, each needing the other's block, and a third queued behind one of them.
  local head_on = line(surface, 30, -44, 60)
  both(head_on[0])
  both(head_on[26])
  stop(surface, 30, -34, "Sig north end")
  stop(surface, 30, 54, "Sig south end", true)
  c.north = train(surface, 30, 18, "Sig north end")
  c.south = train(surface, 30, -14, "Sig south end", {south = true})
  c.late = train(surface, 30, 40, "Sig north end")

  -- Somebody else's train in the way.
  local foreign = line(surface, 40)
  signal(foreign[0], "north")
  stop(surface, 40, -40, "Sig foreign")
  local enemy = game.forces["route-other-force"] or game.create_force("route-other-force")
  c.foreign_head = train(surface, 40, -14, nil, {force = enemy})
  c.foreign_tail = train(surface, 40, 20, "Sig foreign")

  -- Chain signals: everything up to the first block past a rail signal has to clear, and no further.
  local chained = line(surface, 50)
  c.first_chain = signal(chained[12], "north", "rail-chain-signal")
  signal(chained[0], "north", "rail-chain-signal")
  signal(chained[-10], "north")
  signal(chained[-28], "north")
  stop(surface, 50, -42, "Sig chained")
  c.chain_far = train(surface, 50, -34, nil)
  c.chain_near = train(surface, 50, -20, nil)
  c.chain_tail = train(surface, 50, 24, "Sig chained")

  -- Two signals facing the wrong way.
  local twice = line(surface, 60)
  c.against_near = signal(twice[10], "south")
  c.against_far = signal(twice[-14], "south")
  c.against_stop = stop(surface, 60, -36, "Sig against")
  c.against = train(surface, 60, 24, "Sig against")

  -- A one-way track with the stop on the wrong side of it.
  local wrong = line(surface, 70)
  signal(wrong[10], "north")
  signal(wrong[-14], "north")
  c.wrong_stop = stop(surface, 70, -20, "Sig wrong side", true)
  c.wrong_side = train(surface, 70, 24, "Sig wrong side")

  -- More track than the physical search will walk, with one wrong signal at the far end.
  local long = line(surface, 80, -1080, 34)
  c.long_signal = signal(long[-1050], "south")
  stop(surface, 80, -1070, "Sig long")
  c.long = train(surface, 80, 20, "Sig long")

  -- A train on its way reserves the block another one then needs, from the other side.
  local shared = line(surface, 90, -140, 40)
  both(shared[0])
  both(shared[-24])
  stop(surface, 90, -130, "Sig run north")
  stop(surface, 90, 34, "Sig run south", true)
  c.runner = train(surface, 90, 36, "Sig run north")
  c.opposite = train(surface, 90, -27, nil, {south = true})
  c.opposite_signal_rail = shared[-24]
  return c
end

-- Starts the second train the moment the first one's reservation shows, then checks while the block is empty.
function tests.tick(c, call, check)
  if c.reserved_done then return end
  local other = c.opposite.train
  if not c.released then
    local held = false
    for _, entity in ipairs(c.surface.find_entities_filtered{name = "rail-signal",
      area = {{86, -2}, {94, 3}}}) do
      if entity.signal_state == defines.signal_state.reserved then held = true end
    end
    if held then
      c.released = true
      other.schedule = {current = 1, records = {{station = "Sig run south"}}}
      other.manual_mode = false
    end
  elseif other.state == defines.train_state.wait_signal then
    local result = call("check", c.opposite, game.forces.player)
    check("a reserved block with nobody in it yet", result.cause == "reserved" and not result.marks, result.cause)
    c.reserved_done = true
  end
end

local function doing(result, what)
  return result.blocker and result.blocker[1] == "train-path-check.doing-" .. what
end

local function marks(result, ...)
  local wanted = {...}
  if #(result.marks or {}) ~= #wanted then return false end
  for index, entity in ipairs(wanted) do
    if result.marks[index] ~= entity then return false end
  end
  return true
end

-- The panel, rings and buttons for the new results, with a real player standing on another surface.
function tests.gui(tick, player, c, call, check)
  local name = "train-path-check-panel"
  local function find(element, wanted)
    for _, child in ipairs(element.children) do
      if child.name == wanted then return child end
      local found = find(child, wanted)
      if found then return found end
    end
  end
  local function part(wanted)
    local frame = player.gui.screen[name]
    return frame and find(frame, wanted)
  end
  local function key(element) return element and element.caption and element.caption[1] end
  local function at(position)
    return math.abs(player.position.x - position.x) < 1 and math.abs(player.position.y - position.y) < 1
  end

  if tick == 1515 then
    player.set_controller{type = defines.controllers.god}
    check("the player starts away from the train", player.surface ~= c.surface)
    call("request", player.index, c.north)
    check("deadlock panel", key(part("tpc-headline")) == "train-path-check.head-cause-deadlock"
      and key(part("tpc-reason")) == "train-path-check.cause-deadlock"
      and part("tpc-light").sprite == "utility/status_not_working"
      and key(part("tpc-next")) == "train-path-check.next-cause-deadlock")
    local rings = call("rings", player.index)
    check("one ring, on the other train", #rings == 1 and rings[1].target.entity == c.south)
    check("only a Show train button", key(part("train-path-check-map")) == "train-path-check.map-train"
      and not part("train-path-check-destination"))
    call("close", player.index, part("train-path-check-map"))
    check("Show train goes to that train", player.surface == c.surface and at(c.south.position))
    check("the panel survives the move between surfaces", player.gui.screen[name] ~= nil)
    check("the ring survives it too", call("has_marker", player.index))
    storage.signal_ring = rings[1]
    -- Once the selected train is no longer held, the ring means nothing.
    c.north.train.manual_mode = true
  elseif tick == 1580 then
    check("ring goes when the train stops waiting", not storage.signal_ring.valid
      and not call("has_marker", player.index))
    player.set_controller{type = defines.controllers.god}
    call("request", player.index, c.against)
    check("signal panel", key(part("tpc-headline")) == "train-path-check.head-cause-signal"
      and key(part("tpc-next")) == "train-path-check.next-cause-signal")
    check("blue ring and two signal rings", #call("rings", player.index) == 3)
    check("Show signal and Show destination", key(part("train-path-check-map")) == "train-path-check.map-signal"
      and part("train-path-check-destination") ~= nil)
    call("close", player.index, part("train-path-check-map"))
    check("Show signal goes to the nearest one", at(c.against_near.position))
    call("close", player.index, part("train-path-check-destination"))
    check("Show destination goes to the stop", at(c.against_stop.position))
    storage.signal_ring = call("rings", player.index)[2]
    c.against_near.destroy()
  elseif tick == 1610 then
    check("removing a marked signal clears its ring", not storage.signal_ring.valid)
  elseif tick == 1690 then
    player.set_controller{type = defines.controllers.god}
    call("list_test", player, c)
  elseif tick == 1660 then
    call("set_markers", player.index, false)
    call("request", player.index, c.behind_parked)
    local where = part("tpc-position")
    check("with rings off the panel gives the position", where and tonumber(where.caption[2]) == c.parked.position.x
      and tonumber(where.caption[3]) == c.parked.position.y and #call("rings", player.index) == 0)
    call("set_markers", player.index, true)
  end
end

function tests.run(c, call, check)
  local function ask(stock) return call("check", stock, game.forces.player) end
  local function detail(result)
    return tostring(result.code) .. "/" .. tostring(result.cause) .. " marks=" .. #(result.marks or {})
      .. " count=" .. tostring(result.count) .. " blocker=" .. tostring(result.blocker and result.blocker[1])
  end
  local function case(name, stock, code, cause, more)
    local before = serpent.line{stock.train.state, stock.train.manual_mode, stock.train.schedule}
    local result = ask(stock)
    check(name, result.code == code and result.cause == cause and (not more or more(result)), detail(result))
    check(name .. " leaves the train alone",
      before == serpent.line{stock.train.state, stock.train.manual_mode, stock.train.schedule})
    return result
  end

  case("a train parked at a station ahead", c.behind_parked, "wait-signal", "train",
    function(r) return doing(r, "station") and marks(r, c.parked) end)
  case("first in a queue behind a manual train", c.manual_middle, "wait-signal", "stopped",
    function(r) return doing(r, "manual") and marks(r, c.manual_head) end)
  case("second in that queue finds the same train", c.manual_tail, "wait-signal", "stopped",
    function(r) return doing(r, "manual") and marks(r, c.manual_head) end)
  case("queue behind a train with no fuel", c.dry_tail, "wait-signal", "stopped",
    function(r) return doing(r, "no-fuel") and marks(r, c.dry_head) end)
  case("head-on deadlock from one side", c.north, "wait-signal", "deadlock",
    function(r) return r.count == 2 and marks(r, c.south) end)
  case("head-on deadlock from the other", c.south, "wait-signal", "deadlock",
    function(r) return r.count == 2 and marks(r, c.north) end)
  case("queued behind a deadlock", c.late, "wait-signal", "queue-deadlock",
    function(r) return r.count == 2 and #r.marks == 2 end)
  case("another force's train is not pointed at", c.foreign_tail, "wait-signal", "stopped",
    function(r) return doing(r, "foreign") and not r.marks and r.foreign_blocker end)
  case("chain signals look through to the first rail signal", c.chain_tail, "wait-signal", "stopped",
    function(r) return c.chain_tail.train.signal == c.first_chain and marks(r, c.chain_near) end)

  case("two signals facing the wrong way", c.against, "rejected", "signal",
    function(r) return r.count == 2 and marks(r, c.against_near, c.against_far) end)
  case("stop on the wrong side of a one-way track", c.wrong_side, "rejected", "side",
    function(r) return not r.marks and r.target == c.wrong_stop end)
  case("wrong signal beyond the rail limit", c.long, "rejected", "signal",
    function(r) return r.physical == nil and marks(r, c.long_signal) end)

  -- The list of stuck trains.
  local function listed(minimum)
    local by_stock = {}
    local rows, total = call("stuck", game.forces.player, minimum, 1000)
    for _, row in ipairs(rows) do by_stock[row.stock.unit_number] = row end
    return by_stock, rows, total
  end
  local early = listed(3600)
  check("a short wait at a signal is not stuck", not early[c.north.unit_number] and not early[c.behind_parked.unit_number])
  local found, rows, total = listed(60)
  local function row(stock) return found[stock.unit_number] or {} end
  check("a long one is, with its cause", row(c.north).cause == "deadlock" and row(c.south).cause == "deadlock"
    and row(c.late).cause == "queue-deadlock" and row(c.manual_tail).cause == "stopped"
    and row(c.behind_parked).cause == "train")
  check("a train out of fuel is listed as that", row(c.dry_head).code == "no-fuel")
  check("a train with no path is listed, waiting since it lost it", row(c.against).code == "no-path"
    and row(c.against).tick < 200, row(c.against).tick)
  check("parked, manual and foreign trains are not", not found[c.parked.unit_number]
    and not found[c.manual_head.unit_number] and not found[c.foreign_tail.unit_number] == (c.foreign_tail.force ~= game.forces.player))
  local agree, sorted = true, true
  for i, entry in ipairs(rows) do
    if entry.code == "signal" and ask(entry.stock).cause ~= entry.cause then agree = false end
    if i > 1 and rows[i - 1].tick > entry.tick then sorted = false end
  end
  check("every listed cause is what a check of that train says", agree)
  check("the longest wait comes first", sorted and total == #rows, total)
  local shown, all = call("stuck", game.forces.player, 60)
  check("the window shows 40 at most and counts them all", all == total and #shown == math.min(40, total)
    and shown[1].stock == rows[1].stock, #shown .. " of " .. all)
  local fuel = c.behind_parked.get_fuel_inventory()
  local coal = fuel.get_contents()[1].count
  local burner = c.behind_parked.burner
  local burning, left = burner.currently_burning, burner.remaining_burning_fuel
  fuel.clear()
  burner.currently_burning = nil
  local dry = ask(c.behind_parked)
  check("a waiting train that is also out of fuel says so", dry.code == "wait-signal" and dry.cause == "train" and dry.dry)
  fuel.insert{name = "coal", count = coal}
  burner.currently_burning = burning
  burner.remaining_burning_fuel = left

  call("limits", 5, 64)
  case("capped route search blames nothing", c.against, "rejected", nil, function(r) return not r.marks end)
  case("capped route search stays inconclusive", c.long, "unknown", nil, function(r) return r.reason == "rail-cap" end)
  call("limits", 8000, 1)
  case("a queue too long to follow claims no deadlock", c.north, "wait-signal", "train",
    function(r) return marks(r, c.south) end)
  call("limits", 8000, 64)
end

return tests
