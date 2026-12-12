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
      print("PASS 30 admitted full-route checks at normal cooldown")
      print("COMPLETE route-scale")
      test.finish(true)
    end
  end)
end
