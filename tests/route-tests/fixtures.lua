local direction = defines.direction

local function add(surface, name, x, y, facing, quality)
  return assert(surface.create_entity{
    name = name, position = {x, y}, direction = facing or direction.north, force = "player", quality = quality
  }, name .. " at " .. x .. "," .. y)
end

local function prepare(surface, max_x, min_y, max_y, tile, min_x, clear)
  for x = min_x or 0, max_x or 120, 32 do
    for y = min_y or -48, max_y or 48, 32 do
      surface.request_to_generate_chunks({x, y}, 1)
    end
  end
  surface.force_generate_chunk_requests()
  if clear then
    local area = {{min_x or -12, min_y or -48}, {max_x or 120, max_y or 48}}
    for _, entity in ipairs(surface.find_entities_filtered{area = area}) do
      if entity.valid then entity.destroy() end
    end
  end
  local tiles = {}
  for x = min_x or -12, max_x or 120 do
    for y = min_y or -48, max_y or 48 do
      tiles[#tiles + 1] = {name = tile or "landfill", position = {x, y}}
    end
  end
  surface.set_tiles(tiles)
end

local function fixture(surface, x, name, options)
  options = options or {}
  local rails = {}
  for y = options.start or -34, options.finish or 34, 2 do
    if y ~= options.gap then rails[y] = add(surface, "straight-rail", x, y) end
  end
  local stock = add(surface, options.locomotive or "locomotive", x, 20, nil, options.quality)
  local wagon, rear
  if options.wagon then wagon = add(surface, "cargo-wagon", x, 27) end
  if options.rear then rear = add(surface, "locomotive", x, 27, direction.south) end
  if options.fuel ~= false then assert(stock.insert{name = "coal", count = 20} == 20) end
  local stop = add(surface, options.stop or "train-stop", x + (options.reverse and -2 or 2), -20,
    options.reverse and direction.south or direction.north, options.quality)
  stop.backer_name = options.stop_name or name
  if options.limit then stop.trains_limit = options.limit end
  if options.disabled then
    local control = stop.get_or_create_control_behavior()
    control.circuit_enable_disable = true
    control.circuit_condition = {
      first_signal = {type = "virtual", name = "signal-A"}, comparator = ">", constant = 0
    }
    local pole = add(surface, "medium-electric-pole", x + 4, -20)
    local red = defines.wire_connector_id.circuit_red
    assert(stop.get_wire_connector(red, true).connect_to(pole.get_wire_connector(red, true)))
  end
  local train = assert(stock.train)
  local record = {station = name}
  if options.temporary then
    record = {rail = rails[-20], temporary = true}
  elseif options.temp_name then
    record.temporary = true
  end
  train.schedule = {current = 1, records = {record}}
  train.manual_mode = false
  return {name = name, train = train, stop = stop, rails = rails, stock = stock, wagon = wagon, rear = rear}
end


return {add = add, prepare = prepare, fixture = fixture}
