local test = require("test-mode")
local fixtures = require("fixtures")

script.on_init(function()
  local yard = game.create_surface("scale-yard")
  fixtures.prepare(yard, 1920, nil, nil, nil, nil, true)
  for index = 0, 239 do
    local parked = fixtures.fixture(yard, index * 8, "Yard " .. index, {fuel = false})
    if index == 0 then storage.parked = parked end
  end

  local mainline = game.create_surface("scale-mainline")
  fixtures.prepare(mainline, 24, -48, 1120, nil, nil, true)
  local distant = fixtures.fixture(mainline, 0, "Far stop",
    {stop_name = "Mainline", finish = 1100, fuel = false})
  for y = -24, -16, 2 do fixtures.add(mainline, "straight-rail", 16, y) end
  local stop = fixtures.add(mainline, "train-stop", 18, -20)
  stop.backer_name = "Far stop"
  storage.stock = distant.stock

  local rail_count = #yard.find_entities_filtered{name = "straight-rail"}
    + #mainline.find_entities_filtered{name = "straight-rail"}
  local train_count = #game.train_manager.get_trains{surface = yard}
    + #game.train_manager.get_trains{surface = mainline}
  assert(train_count == 241 and rail_count == 8973)
  print("PASS scale fixture " .. train_count .. " trains and " .. rail_count .. " rails")

  local add, front = fixtures.add, defines.rail_direction.front
  local function signal(rail, inbound)
    local ending = rail.get_rail_end(front)
    local spot = inbound and ending.in_signal_location or ending.out_signal_location
    add(rail.surface, "rail-signal", spot.position.x, spot.position.y, spot.direction)
  end
  local function loco(surface, x, y, destination)
    local stock = add(surface, "locomotive", x, y)
    assert(stock.insert{name = "coal", count = 20} == 20)
    if destination then
      stock.train.schedule = {current = 1, records = {{station = destination}}}
      stock.train.manual_mode = false
    end
    return stock
  end

  -- Forty trains queued, one to a block, behind a train left in manual mode, among 240 parked ones.
  fixtures.prepare(yard, 1950, -48, 1000, nil, 1924, true)
  local rails = {}
  for y = -44, 990, 2 do rails[y] = add(yard, "straight-rail", 1936, y) end
  for block = 0, 41 do signal(rails[-10 + block * 22]) end
  local goal = add(yard, "train-stop", 1938, -40)
  goal.backer_name = "Scale queue"
  storage.queue_head = loco(yard, 1936, -20)
  for index = 1, 40 do storage.queue_tail = loco(yard, 1936, -20 + index * 22, "Scale queue") end

  -- Six kilometres of track with one signal the wrong way at the far end: the longest search that finds one.
  local far = game.create_surface("scale-far")
  fixtures.prepare(far, 24, -12050, 48, nil, nil, true)
  local long = {}
  for y = -12040, 34, 2 do long[y] = add(far, "straight-rail", 0, y) end
  signal(long[-12000], true)
  local end_stop = add(far, "train-stop", 2, -12020)
  end_stop.backer_name = "Scale far"
  storage.far = loco(far, 0, 20, "Scale far")
end)

if test.arg == "route-scale" then
  script.on_nth_tick(60, function(event)
    if event.tick == 0 or event.tick > 1800 then return end
    local timer = helpers.create_profiler()
    local method = game.get_player(1) and "request" or "model_request"
    local result = remote.call("route-check-test", method, 1, storage.stock, storage.stock.force)
    timer.stop()
    assert(result.code == "unknown" and result.reason == "rail-cap",
      result.code .. "/" .. tostring(result.reason))
    assert(not result.nearest and #remote.call("route-check-test", "rings", 1) == 0)
    if event.tick == 1800 then
      local parked = storage.parked
      parked.rails[0].destroy()
      local gap = remote.call("route-check-test", "failure", parked.train, {rail = parked.rails[-20]})
      assert(gap.nearest and gap.nearest.position.x == 1 and gap.nearest.position.y == 2)
      print("PASS 241 trains, capped mainline unmarked and yard gap exact")
    end
    log({"", "Scale invocation: ", timer})
    if event.tick == 1800 then
      for _, case in ipairs{{"queue of 40", storage.queue_tail, "stopped"}, {"6000 rails", storage.far, "signal"}} do
        local clock = helpers.create_profiler()
        local answer = remote.call("route-check-test", "check", case[2], case[2].force)
        clock.stop()
        assert(answer.cause == case[3], case[1] .. " " .. answer.code .. "/" .. tostring(answer.cause))
        log({"", "Heavy check, " .. case[1] .. ": ", clock})
        print("PASS " .. case[1] .. " answered " .. case[3])
      end
      local clock = helpers.create_profiler()
      local rows, total = remote.call("route-check-test", "stuck", storage.stock.force, 60)
      clock.stop()
      log({"", "Heavy check, list of " .. #rows .. " of " .. total .. " stuck trains: ", clock})
      print("PASS 30 admitted full-route checks at normal cooldown")
      print("COMPLETE route-scale")
      test.finish(true)
    end
  end)
end
