local function find(element, name)
  for _, child in ipairs(element.children) do
    if child.valid and child.name == name then return child end
    local found = child.valid and find(child, name)
    if found then return found end
  end
end
local fixtures = require("fixtures")
local ltn = require("compat-ltn-dispatch")
local panel_name = "train-path-check-panel"

local function check_train(stock)
  return remote.call("route-check-test", "check", stock, game.forces.player)
end

local function run_surface_churn(case, check)
  local name = "Compat churn destination " .. case.surface.index
  case.gap.train.schedule = {current = 1, records = {{station = name}}}
  check("uncreated surface target is missing", check_train(case.gap.stock).code == "missing")
  local transient = game.create_surface("compat-churn-" .. case.surface.index)
  fixtures.prepare(transient, 12)
  local remote_stop = fixtures.add(transient, "train-stop", 2, -20)
  remote_stop.backer_name = name
  local result = check_train(case.gap.stock)
  check("new remote surface is seen immediately", result.code == "unknown" and result.reason == "cross-surface")
  assert(game.delete_surface(transient))
  case.deleted_stop = remote_stop
end

local function verify_deleted(case, check)
  check("deleted surface is absent from the next tick’s check", not case.deleted_stop.valid
    and check_train(case.gap.stock).code == "missing")
  case.deleted_stop = nil
  case.gap.train.schedule = {current = 1, records = {{station = case.gap.name}}}
  if script.active_mods["space-exploration"] then
    local zone = assert(remote.call("space-exploration", "get_zone_from_surface_index",
      {surface_index = case.surface.index}))
    local distance = zone.radius and math.floor(zone.radius / 64) or 500
    local far = {{0, -distance}, {-distance, 0}, {-distance, -distance}}
    local function ungenerated()
      for _, chunk in ipairs(far) do
        if case.surface.is_chunk_generated(chunk) then return false end
      end
      return true
    end
    local before = ungenerated()
    local gap = check_train(case.gap.stock)
    check("SE local check leaves distant chunks ungenerated", before and gap.code == "disconnected"
      and ungenerated(), zone.name .. ", sampled up to " .. distance * 32 .. " tiles per axis")
  end
end

local function submit(player, entity)
  remote.call("route-check-test", "request", player.index, entity)
  return player.gui.screen[panel_name]
end

local function tick(case, event, check, elevator)
  local player = assert(game.get_player(1))
  local surface = case.surface
  local train = case.gap.train
  local name = "Dispatcher reassigned target"
  local function rewrite(target)
    if script.active_mods.cybersyn then
      remote.call("cybersyn", "set_depot_schedule", train, target)
    else
      train.schedule = {current = 1, records = {{station = target, temporary = true}}}
    end
  end
  if event.tick == 180 then
    rewrite(name)
    local panel = submit(player, case.gap.stock)
    check("request sees dispatcher's immediately preceding rewrite",
      find(panel, "tpc-destination").caption[2] == name
      and find(panel, "tpc-reason").caption[1] == "train-path-check.missing")
    rewrite(case.gap.name)
    check("same-tick later rewrite leaves the open snapshot intact", panel.valid
      and find(panel, "tpc-destination").caption[2] == name and check_train(case.gap.stock).code == "disconnected")
  elseif event.tick == 241 then
    local foreign = assert(game.forces["route-other-force"])
    player.force = foreign
    local panel = submit(player, case.gap.stock)
    check("request refuses a valid train owned by another force",
      find(panel, "tpc-reason").caption[1] == "train-path-check.foreign")
    player.force = game.forces.player
  elseif event.tick == 302 then
    local ghost = assert(surface.create_entity{
      name = "entity-ghost", inner_name = "locomotive", position = {30, 6}, force = player.force
    })
    local panel = submit(player, ghost)
    check("request rejects a locomotive ghost", find(panel, "tpc-reason").caption[1] == "train-path-check.selection")
    ghost.destroy()
  elseif event.tick == 363 then
    local proxy = assert(surface.create_entity{
      name = "item-request-proxy", position = case.gap.stock.position, force = player.force,
      target = case.gap.stock, modules = {{id = {name = "coal", quality = "normal"},
        items = {in_inventory = {{inventory = defines.inventory.fuel, stack = 0}}}}}
    })
    local panel = submit(player, proxy)
    check("request rejects an item request proxy", find(panel, "tpc-reason").caption[1] == "train-path-check.selection"
      and check_train(proxy).code == "selection")
    proxy.destroy()
  elseif event.tick == 424 and elevator then
    local construction = assert(surface.create_entity{
      name = "entity-ghost", inner_name = elevator.elevator.name,
      position = {1140, 32}, direction = defines.direction.east, force = player.force
    })
    local panel = submit(player, construction)
    check("request rejects an SE elevator ghost", find(panel, "tpc-reason").caption[1] == "train-path-check.selection")
    construction.destroy()
  elseif event.tick == 485 and elevator then
    local hidden = elevator.local_stop.connected_rail
    local panel = submit(player, hidden)
    check("request rejects the SE hidden elevator rail", find(panel, "tpc-reason").caption[1] == "train-path-check.selection"
      and check_train(hidden).code == "selection")
  elseif event.tick == 546 and elevator then
    local panel = submit(player, elevator.elevator)
    check("request rejects the SE elevator construction entity", find(panel, "tpc-reason").caption[1] == "train-path-check.selection"
      and check_train(elevator.elevator).code == "selection")
  end
end

return {surface = run_surface_churn, verify_deleted = verify_deleted, tick = tick, ltn = ltn}
