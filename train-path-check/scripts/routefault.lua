-- "Track connects, but there is no route": why? Walks the rails the way a train drives them (never reversing
-- on the way) and obeys one-way signals, then asks what it would take to arrive. Finds three causes: signals
-- that only face the other way, a stop on the wrong side of the track, and a train facing the wrong way.
local routefault = {}
local front, back = defines.rail_direction.front, defines.rail_direction.back
local turns = {
  defines.rail_connection_direction.left,
  defines.rail_connection_direction.straight,
  defines.rail_connection_direction.right
}
-- A state is one rail plus the way the train is heading on it.
routefault.limit = 8000

local function other(side)
  return side == front and back or front
end

local function key(rail, side)
  return rail.unit_number * 2 + (side == front and 0 or 1)
end

-- The signal stopping a train from crossing from the end of one rail into the next, or nil. A boundary with a
-- signal only for the other direction is one-way; one with no signals, or signals for both, is open.
local function against(rail, side, into, entry)
  if rail.get_rail_segment_end(side) ~= rail then return end
  if rail.get_rail_segment_signal(side, false) or into.get_rail_segment_signal(entry, true) then return end
  return rail.get_rail_segment_signal(side, true) or into.get_rail_segment_signal(entry, false)
end

-- Cheapest way from the starts to a goal, counting one for every one-way signal driven through. Level by
-- level, so everything reachable lawfully is seen before the first signal is ignored.
-- Returns "clear", "signals" (with the signals in driving order), "none" or "capped".
local function search(starts, goals)
  local level, later = {}, {}
  local best, seen, count = {}, {}, 0
  local wrong_side

  for _, start in ipairs(starts) do
    local node = {rail = start.rail, side = start.direction}
    best[key(node.rail, node.side)] = 0
    level[#level + 1] = node
  end

  local cost = 0
  while level[1] do
    local index = 1
    while level[index] do
      local node = level[index]
      local id = key(node.rail, node.side)
      if not seen[id] and best[id] == cost then
        seen[id] = true
        count = count + 1
        if count > routefault.limit then return "capped" end
        if goals[id] then
          if cost == 0 then return "clear" end
          local signals = {}
          while node do
            if node.signal then table.insert(signals, 1, node.signal) end
            node = node.parent
          end
          return "signals", signals, wrong_side
        end
        if cost == 0 then
          local opposite = goals[key(node.rail, other(node.side))]
          if opposite and opposite ~= true then wrong_side = wrong_side or opposite end
        end
        for _, turn in ipairs(turns) do
          local ending = node.rail.get_rail_end(node.side)
          if ending.move_forward(turn) then
            local rail, side = ending.rail, ending.direction
            if not rail.unit_number then return "capped" end
            local signal = against(node.rail, node.side, rail, other(side))
            local next_cost = signal and cost + 1 or cost
            local next_id = key(rail, side)
            if not seen[next_id] and (not best[next_id] or next_cost < best[next_id]) then
              best[next_id] = next_cost
              local queue = signal and later or level
              queue[#queue + 1] = {rail = rail, side = side, parent = node, signal = signal}
            end
          end
        end
      end
      index = index + 1
    end
    level, later = later, {}
    cost = cost + 1
  end
  return "none", nil, wrong_side
end

-- goals: what the pathfinder was asked about (stops or rail ends). Returns nil when nothing can be shown.
function routefault.find(train, goals)
  local wanted = {}
  for _, goal in ipairs(goals) do
    if goal.object_name == "LuaRailEnd" then
      wanted[key(goal.rail, goal.direction)] = true
    else
      local rail = goal.connected_rail
      -- The stop itself is the value, so it can be marked if it turns out to face the wrong way.
      if rail then wanted[key(rail, goal.connected_rail_direction)] = goal end
    end
  end

  local locomotives = train.locomotives
  local forward, backward = #locomotives.front_movers > 0, #locomotives.back_movers > 0
  local starts = {}
  if forward then starts[#starts + 1] = train.front_end end
  if backward then starts[#starts + 1] = train.back_end end

  local outcome, signals, wrong_side = search(starts, wanted)
  if outcome == "clear" or outcome == "capped" then return end

  -- Would it work if the train could set off the other way?
  if not (forward and backward) then
    local reverse = search({forward and train.back_end or train.front_end}, wanted)
    if reverse == "clear" then return {cause = "reverse"} end
  end
  -- Trains can lawfully pass the stop going the other way: the stop is the mistake, not the signals
  -- that keep them from coming back along the same track.
  if wrong_side then return {cause = "side", stop = wrong_side} end
  if outcome == "signals" then return {cause = "signal", signals = signals} end
end

return routefault
