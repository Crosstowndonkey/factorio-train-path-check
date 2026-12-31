
-- Appended only to the scratch copy used by the test harness.
local function find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid and child.name == name then return child end
    local found = child.valid and find(child, name)
    if found then return found end
  end
end
local model = require("gui-model")
local routefault = require("scripts.routefault")
local waiting = require("scripts.waiting")

remote.add_interface("route-check-test", {
  seed_render = function(stock)
    local obj = rendering.draw_circle{target = stock.position, surface = stock.surface, color = {1,1,1},
      width = 6, radius = 1, filled = false, time_to_live = 1200}
    storage.markers[234] = {ids = {obj.id}, surface = stock.surface.index,
      stock = stock, train = stock.train, target = stock, force = stock.force}
    markers.resume()
  end,
  restore_render = function()
    local obj = rendering.get_object_by_id(storage.markers[234].ids[1])
    markers.clear(234)
    return obj and not obj.valid
  end,
  rings = function(index)
    local objects = {}
    for _, id in ipairs(storage.markers[index] and storage.markers[index].ids or {}) do
      objects[#objects + 1] = rendering.get_object_by_id(id)
    end
    return objects
  end,
  marker_qa = function(player, c)
    local i = player.index
    local function show(case)
      storage.global_request, storage.last_request[i] = nil, nil
      local result = request(player, case.stock)
      local entry = storage.markers[i]
      return entry and rendering.get_object_by_id(entry.ids[1]), result
    end
    c.disabled_dupe.stop.backer_name = "Other disabled"
    for _, case in ipairs{c.full, c.disabled, c.unattached, c.reverse} do
      local ring, result = show(case)
      assert(ring and #storage.markers[i].ids == 1 and ring.target.position.x == case.stop.position.x, result.code)
      close{player_index = i, element = find(player.gui.screen[gui.frame_name], gui.close_name)}
      assert(not ring.valid)
      print("PASS single destination ring and close "..result.code)
    end
    c.foreign.stock.force = c.foreign.stop.force
    assert(not show(c.foreign) and not show(c.dense))
    print("PASS foreign and capped results suppress markers")
    local setting = "train-path-check-markers"
    player.mod_settings[setting] = {value = false}
    assert(not show(c.reverse))
    player.mod_settings[setting] = {value = true}
    print("PASS per-user opt out")
    player.set_controller{type = defines.controllers.god}
    local ring = show(c.rebuild)
    assert(request(model(42, player.force), c.reverse.stock).code == "throttled" and ring.valid)
    print("PASS second same-tick player cannot replace first player's rings")
    script.get_event_handler(defines.events.on_player_changed_surface){player_index = i}
    assert(not ring.valid)
    local old = show(c.rebuild)
    local stock = c.rebuild.stock
    stock.destroy()
    return old
  end,
  panel_test = function(player, case)
    local i = player.index
    local screen = player.gui.screen
    local function reset() storage.global_request, storage.last_request[i] = nil, nil end
    local function panel() return screen[gui.frame_name] end
    local function click(name) close{player_index = i, element = find(panel(), name)} end
    reset()
    request(player, case.stock)
    local first = panel()
    assert(find(first, "tpc-headline").caption[1] == "train-path-check.head-disconnected")
    assert(find(first, "tpc-light").sprite == "utility/status_not_working")
    assert(find(first, "tpc-next").caption[1] == "train-path-check.next-disconnected")
    print("PASS panel shows headline, red light and next step")
    click(gui.refresh_name)
    assert(first.valid and panel() == first)
    print("PASS refresh inside the cooldown keeps the answer")
    local ring = rendering.get_object_by_id(storage.markers[i].ids[1])
    first.location = {200, 150}
    reset()
    click(gui.refresh_name)
    assert(not first.valid and not ring.valid and #storage.markers[i].ids == 2)
    assert(panel().location.x == 200 and panel().location.y == 150)
    print("PASS refresh re-checks the same train and keeps the panel where it was dragged")
    -- A real client raises on_gui_closed for our panel from inside the change to the map view. Headless
    -- Factorio doesn't, so the event is raised here the same way.
    local real_focus = markers.focus
    markers.focus = function(who, destination)
      local moved = real_focus(who, destination)
      closed{player_index = who.index, element = panel()}
      return moved
    end
    player.set_controller{type = defines.controllers.god}
    click(gui.map_name)
    markers.focus = real_focus
    assert(panel() and storage.markers[i] and rendering.get_object_by_id(storage.markers[i].ids[1]))
    print("PASS show break keeps the panel and rings when the map view closes our window")
    local stop = storage.markers[i].destination
    player.set_controller{type = defines.controllers.god}
    click(gui.destination_name)
    assert(player.controller_type == defines.controllers.remote, "remote view did not open")
    assert(math.abs(player.position.x - stop.x) < 0.1 and math.abs(player.position.y - stop.y) < 0.1)
    print("PASS destination button targets the stop, not the break")
    local at = case.stock.position
    local gone = case.stock.surface.create_entity{name = "wooden-chest", position = {at.x + 6, at.y}, force = player.force}
    gone.destroy()
    storage.selection[i] = gone
    click(gui.refresh_name)
    assert(find(panel(), "tpc-reason").caption[1] == "train-path-check.selection")
    assert(not storage.selection[i] and not storage.markers[i])
    print("PASS refresh after the train is gone says there is nothing to check")
    gui.show(player, {code = "unavailable", native_full = true}, nil)
    assert(not find(panel(), "tpc-next"))
    print("PASS a full temporary rail gives no advice about a stop")
    gui.clear(player)
    reset()
  end,
  map_test = function(player, c)
    storage.global_request, storage.last_request[player.index] = nil, nil
    local zoom = pcall(function() return player.zoom_to_world end)
    assert(not zoom)
    print("PASS zoom_to_world absent on LuaPlayer")
    request(player, c.reverse.stock)
    close{player_index = player.index, element = find(player.gui.screen[gui.frame_name], gui.map_name)}
    assert(player.controller_type == defines.controllers.remote and player.surface == c.surface)
    print("PASS remote map controller on train surface")
    storage.global_request, storage.last_request[player.index] = nil, nil
    request(player, c.reverse.stock)
    local entry = assert(storage.markers[player.index])
    close{player_index = player.index, element = find(player.gui.screen[gui.frame_name], gui.map_name)}
    assert(math.abs(player.position.x - entry.position.x) < 0.1 and math.abs(player.position.y - entry.position.y) < 0.1)
    local frame = player.gui.screen[gui.frame_name]
    assert(frame and frame.location.x == 8)
    print("PASS remote map targets exact destination")
    return rendering.get_object_by_id(entry.ids[1])
  end,
  stuck = function(force, minimum, most)
    local normal = stuck.limits
    stuck.limits = {signal = minimum, rows = most or normal.rows}
    local rows, total = stuck.find(force)
    stuck.limits = normal
    return rows, total
  end,
  list_test = function(player, c)
    local i, screen = player.index, player.gui.screen
    local function reset() storage.global_request, storage.last_request[i] = nil, nil end
    local function press() script.get_event_handler("train-path-check-list"){player_index = i} end
    local function click(element) close{player_index = i, element = element} end
    local function tagged(element, tag, stock)
      for _, child in ipairs(element.children) do
        if child.tags[tag] and storage.lists[i][child.tags[tag]] == stock then return child end
        local found = tagged(child, tag, stock)
        if found then return found end
      end
    end
    local normal = stuck.limits.signal
    stuck.limits.signal = 60
    gui.clear(player)
    reset()
    press()
    local frame = list.frame(player)
    assert(frame and player.opened == frame and find(frame, "tpc-rows"))
    print("PASS the key opens the list")
    local rows, total = stuck.find(player.force)
    assert(#storage.lists[i] == #rows and #find(frame, "tpc-rows").children == 6 * #rows)
    assert((find(frame, "tpc-more") ~= nil) == (total > #rows))
    print("PASS one line for each stuck train")
    local stock
    for _, row in ipairs(rows) do if row.stock.surface == c.surface then stock = row.stock end end
    assert(stock)
    reset()
    click(tagged(frame, "tpc_check", stock))
    assert(frame.valid and screen[gui.frame_name] and storage.selection[i] == stock and player.opened == frame)
    print("PASS Check opens the check panel beside the list")
    player.set_controller{type = defines.controllers.god}
    if not frame.valid then reset() press() frame = list.frame(player) end
    click(tagged(frame, "tpc_show", stock))
    assert(player.controller_type == defines.controllers.remote and player.surface == stock.surface)
    assert(math.abs(player.position.y - stock.position.y) < 1 and list.frame(player))
    print("PASS Show goes to the train and keeps the list")
    reset()
    request(player, stock)
    frame = list.frame(player)
    closed{player_index = i, element = frame}
    assert(not list.frame(player) and not storage.lists[i] and player.opened == screen[gui.frame_name])
    print("PASS closing the list leaves the check panel, next in line for Esc")
    gui.clear(player)
    reset()
    script.get_event_handler(defines.events.on_lua_shortcut){player_index = i, prototype_name = "train-path-check-list"}
    assert(list.frame(player))
    storage.lists[i][1] = {valid = false}
    local gone
    for _, child in ipairs(find(list.frame(player), "tpc-rows").children) do
      if child.tags.tpc_check == 1 then gone = child end
    end
    click(gone)
    assert(not screen[gui.frame_name] and list.frame(player))
    script.get_event_handler(defines.events.on_lua_shortcut){player_index = i, prototype_name = "train-path-check-list"}
    assert(not list.frame(player))
    print("PASS the toolbar button opens and closes it, and a line for a removed train does nothing")
    stuck.limits.signal = normal

    reset()
    assert(player.cursor_stack.set_stack("train-path-check-tool"))
    script.get_event_handler(defines.events.on_player_selected_area){player_index = i, item = "train-path-check-tool",
      entities = {stock}, tiles = {}, surface = stock.surface, area = {{0, 0}, {0, 0}}}
    assert(storage.selection[i] == stock and screen[gui.frame_name] and not player.cursor_stack.valid_for_read)
    gui.clear(player)
    script.get_event_handler(defines.events.on_player_selected_area){player_index = i, item = "blueprint",
      entities = {stock}, tiles = {}, surface = stock.surface, area = {{0, 0}, {0, 0}}}
    assert(not screen[gui.frame_name])
    print("PASS a click with the toolbar cursor checks that train, and other tools are left alone")
    assert(prototypes.item["train-path-check-tool"].hidden and prototypes.shortcut["train-path-check-tool"]
      and prototypes.shortcut["train-path-check-list"])

    local setting = "train-path-check-alert-minutes"
    local function alerts()
      local count = 0
      for _, surface in pairs(player.get_alerts{type = defines.alert_type.custom}) do
        for _, kind in pairs(surface) do count = count + #kind end
      end
      return count
    end
    assert(not storage.alerting and script.get_event_handler and alerts() == 0)
    player.mod_settings[setting] = {value = 1}
    stuck.settings_changed()
    assert(storage.alerting)
    stuck.alert()
    assert(alerts() == 0)
    print("PASS no alert before the wait is that long")
    local waiting_trains = 0
    for id, entry in pairs(storage.since) do
      local train = game.train_manager.get_train_by_id(id)
      if entry.state == defines.train_state.wait_signal and train and train.front_stock.force == player.force then
        entry.tick, waiting_trains = game.tick - 7200, waiting_trains + 1
      end
    end
    storage.since[4000000000] = {state = defines.train_state.wait_signal, tick = 0}
    stuck.alert()
    assert(waiting_trains > 0 and alerts() == waiting_trains, alerts() .. " of " .. waiting_trains)
    stuck.alert()
    assert(alerts() == waiting_trains and not storage.since[4000000000])
    print("PASS one alert for each train at a signal that long, and none twice")
    player.mod_settings[setting] = {value = 0}
    stuck.settings_changed()
    assert(not storage.alerting)
    print("PASS the alert check stops when nobody wants it")
    print("DONE list and alerts")
    reset()
  end,
  has_marker = function(index) return storage.markers[index] ~= nil end,
  check = diagnose.check,
  -- Only the mod that made a setting can change it.
  set_markers = function(index, on)
    game.get_player(index).mod_settings["train-path-check-markers"] = {value = on}
  end,
  limits = function(search, trains)
    routefault.limit = search
    waiting.limits.trains = trains
  end,
  accessibility = diagnose.test_accessibility,
  empty_rail_seeds = function(rail)
    return diagnose.test_connected({get_rails = function() return {} end}, {rail}, diagnose.test_limits.rails)
  end,
  unsupported_rail_identity = function(rail)
    return diagnose.test_connected({get_rails = function() return {{valid = true}} end}, {rail}, diagnose.test_limits.rails)
  end,
  native_without_path = function(stock)
    local train = {
      valid = true,
      front_stock = stock,
      state = defines.train_state.on_the_path,
      has_path = false,
      manual_mode = false,
      get_schedule = function() return stock.train.get_schedule() end
    }
    return diagnose.check({valid = true, type = stock.type, train = train}, stock.force)
  end,
  admit = admit,
  failure = function(train, record, budget, native_full)
    local stock = train.front_stock
    return diagnose.test_failure(train, record, {native_full = native_full}, stock.surface, stock.force, budget or diagnose.test_limits)
  end,
  input = function(index)
    script.get_event_handler("train-path-check"){player_index = index}
  end,
  request = function(index, entity) return request(game.get_player(index), entity) end,
  model_request = function(index, entity, force) return request(model(index, force), entity) end,
  model_gui = function(stock)
    initialize()
    storage.last_request, storage.global_request = {}, nil
    local player = model(1, stock.force)
    local screen = player.gui.screen
    local name = "train-path-check-panel"
    local close_name = gui.close_name
    assert(request(player, stock).code == "disconnected")
    local first = assert(screen[name])
    assert(find(first, "tpc-reason").caption[1] == "train-path-check.disconnected")
    print("PASS GUI model shows the diagnostic from real rails")
    assert(request(player, stock).code == "throttled")
    local second = assert(screen[name])
    assert(not first.valid and find(second, "tpc-reason").caption[1] == "train-path-check.throttled")
    print("PASS GUI model replaces the old snapshot on throttle")
    local unrelated = screen.add{type = "frame", name = "unrelated"}
    assert(unrelated.add{type = "button", name = close_name})
    assert(screen[name] == second and find(second, close_name).valid)
    gui.clear(player)
    assert(not screen[name] and not second.valid and unrelated.valid)
    print("PASS GUI model clears only the diagnostic snapshot")
  end,
  close = function(index, element) close{player_index = index, element = element} end,
  closed = function(index, element)
    script.get_event_handler(defines.events.on_gui_closed){player_index = index, element = element}
  end,
  state = function(index) return storage.schema, storage.last_request[index], storage.global_request end,
  remove = function(index) remove_player{player_index = index} end,
  migrate = function(previous)
    storage.schema = previous
    initialize()
  end
})
