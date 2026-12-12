local elevator = require("compat-elevator")

local function surfaces()
  local list, seen = {}, {}
  local function add(surface, label)
    if not seen[surface.index] then
      list[#list + 1] = {surface = surface, label = label}
      seen[surface.index] = true
    end
  end
  if script.active_mods["space-age"] then
    local names = {}
    for name in pairs(game.planets) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do
      add(game.planets[name].create_surface(), "planet " .. name)
    end
    local platform = assert(game.forces.player.create_space_platform{
      name = "Route test platform", planet = "nauvis", starter_pack = "space-platform-starter-pack"
    })
    assert(platform.apply_starter_pack(true))
    platform.schedule = {current = 1, records = {{station = "vulcanus"}, {station = "nauvis"}}}
    assert(platform.schedule.records[1].station == "vulcanus")
    platform.space_connection = "nauvis-vulcanus"
    assert(platform.space_connection.name == "nauvis-vulcanus")
    assert(platform.schedule.records[1].station == "vulcanus")
    assert(prototypes.entity.recycler)
    print("SURFACE platform on Nauvis–Vulcanus connection with a two-stop schedule")
    print("SURFACE recycler prototype present")
    local surface = platform.surface
    local tiles = {}
    for x = -6, 6 do
      for y = 10, 31 do
        tiles[#tiles + 1] = {name = "space-platform-foundation", position = {x, y}}
      end
    end
    surface.set_tiles(tiles)
    assert(surface.get_tile(0, 18).name == "space-platform-foundation")
    local rail_data = {name = "straight-rail", position = {0, 18}, force = "player"}
    local legal = surface.can_place_entity(rail_data)
    local created, rail = pcall(function() return surface.create_entity(rail_data) end)
    if created and rail then
      rail.destroy()
      print("SURFACE platform rail was script-creatable (normal placement " .. tostring(legal) .. ")")
      add(surface, "platform")
    else
      print("LIMIT platform: straight rail placement " .. tostring(legal) .. "; script creation " .. tostring(rail))
    end
  elseif script.active_mods["space-exploration"] then
    local se = "space-exploration"
    local nauvis = assert(remote.call(se, "get_zone_from_name", {zone_name = "Nauvis"}))
    local orbit = assert(remote.call(se, "get_zone_from_name", {zone_name = "Nauvis Orbit"}))
    local ground = assert(remote.call(se, "zone_get_make_surface", {zone_index = nauvis.index}))
    -- Satellite launches generate orbit ruins, so finish them before placing the test tracks.
    remote.call(se, "launch_satellite", {force_name = "player", surface = ground, count = 2})
    add(ground, "SE zone " .. nauvis.name)
    add(assert(remote.call(se, "zone_get_make_surface", {zone_index = orbit.index})), "SE orbit " .. orbit.name)
  else
    add(assert(game.get_surface("nauvis")), "Nauvis")
  end
  return list
end

local function setup(make_suite)
  local suites = {}
  for _, target in ipairs(surfaces()) do
    print("SURFACE fixture setup " .. target.label)
    suites[#suites + 1] = make_suite(target.surface, target.label)
  end
  return suites
end

return {setup = setup, elevator_setup = elevator.setup, elevator_tick = elevator.tick}
