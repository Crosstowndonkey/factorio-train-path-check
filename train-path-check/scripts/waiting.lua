-- Why is a train standing at a signal? Reads the signals on its path, finds the trains in the blocks it needs
-- and follows who is waiting for whom. Only runs when the player asks; nothing is kept between checks.
local waiting = {}
local states = defines.train_state
local signal_states = defines.signal_state
-- path: rails walked along one path. trains: how far the queue is followed. scan: trains looked through.
local limits = {path = 2000, trains = 64, scan = 2000}

local function circuit_held(signal)
  return signal.signal_state == signal_states.reserved_by_circuit_network
end

local function listed(list, wanted)
  for _, entity in ipairs(list) do
    if entity == wanted then return true end
  end
  return false
end

-- The signal between two rails of a path, in the direction of travel.
local function boundary(before, after)
  local leaving = before.get_outbound_signals()
  local fallback
  for _, signal in ipairs(after.get_inbound_signals()) do
    if listed(leaving, signal) then
      local rails = signal.get_connected_rails()
      if listed(rails, before) or listed(rails, after) then return signal end
      fallback = fallback or signal
    end
  end
  return fallback
end

-- The blocks the train has to get into before it can move past its signal: the next one, and for chain
-- signals every one up to and including the first block entered past an ordinary rail signal.
local function needed_blocks(train)
  local signal, path = train.signal, train.has_path and train.path
  if not (signal and signal.valid and path) then return {} end
  local rails, size = path.rails, path.size
  local index = math.max(path.current, 1)
  local last = math.min(size, index + limits.path)

  while index <= last and not listed(rails[index].get_inbound_signals(), signal) do
    index = index + 1
  end
  if index > last then return {} end

  local blocks = {{rail = rails[index], signal = signal}}
  while signal.type == "rail-chain-signal" do
    local rail = blocks[#blocks].rail
    repeat index = index + 1 until index > last or not rails[index].is_rail_in_same_rail_block_as(rail)
    if index > last then break end
    signal = boundary(rails[index - 1], rails[index])
    if not signal then break end
    blocks[#blocks + 1] = {rail = rails[index], signal = signal}
  end
  return blocks
end

-- Other trains standing on any rail of this block.
local function occupants(rail, train, context)
  local expected = rail.trains_in_block
  if expected == 0 then return {} end
  context.trains = context.trains or game.train_manager.get_trains{surface = rail.surface}
  local found = {}
  for index, other in ipairs(context.trains) do
    if index > limits.scan or #found >= expected then break end
    if other.id ~= train.id then
      local rails = context.rails[other.id]
      if not rails then
        rails = other.get_rails()
        context.rails[other.id] = rails
      end
      for _, under in ipairs(rails) do
        if rail.is_rail_in_same_rail_block_as(under) then
          found[#found + 1] = other
          break
        end
      end
    end
  end
  return found
end

-- What a signal is holding this train back for. Remembered in the context: a list of trains asks about the same
-- queue many times over.
local function holds(train, context)
  if context.holds[train.id] then return context.holds[train.id] end
  local hold = {blockers = {}}
  context.holds[train.id] = hold
  local seen = {}
  for _, block in ipairs(needed_blocks(train)) do
    local signal = block.signal
    if circuit_held(signal) then hold.circuit = hold.circuit or signal end
    local others = occupants(block.rail, train, context)
    for _, other in ipairs(others) do
      if not seen[other.id] then
        seen[other.id] = true
        hold.blockers[#hold.blockers + 1] = other
      end
    end
    -- A rail signal closed onto an empty block: somebody else has reserved it. ("reserved" is only what the
    -- train holding the reservation sees.) Chain signals also close for what lies further on.
    if #others == 0 and signal.type == "rail-signal" and not circuit_held(signal)
      and signal.signal_state ~= signal_states.open then
      hold.reserved = signal
    end
  end
  return hold
end

local function out_of_fuel(train)
  local burners = 0
  for _, movers in pairs(train.locomotives) do
    for _, locomotive in ipairs(movers) do
      local burner = locomotive.burner
      if not burner or burner.currently_burning or not burner.inventory.is_empty() then return false end
      burners = burners + 1
    end
  end
  return burners > 0
end

-- What a train in the way is doing. "queued" means it is itself held at a signal.
local function activity(train)
  if train.speed ~= 0 then return "moving" end
  local state = train.state
  if train.manual_mode then return "manual" end
  if state == states.no_schedule then return "no-schedule" end
  if state == states.no_path then return "no-path" end
  if state == states.destination_full then return "full" end
  if state == states.wait_station then return "station" end
  if out_of_fuel(train) then return "no-fuel" end
  if state == states.wait_signal then return "queued" end
  return "moving"
end

-- These don't sort themselves out.
local stopped = {manual = true, ["no-schedule"] = true, ["no-path"] = true, ["no-fuel"] = true}

-- Follows the queue ahead. A train held at a signal needs every block to clear, so any loop of trains
-- waiting on each other is a deadlock, and it doesn't matter which of the blockers leads there.
local function follow(train, context)
  local queue = {stack = {}, depth = {}, done = {}, count = 0}
  local function walk(current)
    queue.count = queue.count + 1
    if queue.count > limits.trains then
      queue.truncated = true
      return
    end
    local hold = holds(current, context)
    if current == train then queue.own = hold end
    queue.depth[current.id] = #queue.stack + 1
    queue.stack[#queue.stack + 1] = current
    for _, other in ipairs(hold.blockers) do
      local from = queue.depth[other.id]
      if from then
        local cycle = {}
        for i = from, #queue.stack do cycle[#cycle + 1] = queue.stack[i] end
        -- A loop through the selected train beats one further up the queue.
        if not queue.cycle or (from == 1 and not queue.own_cycle) then
          queue.cycle, queue.own_cycle = cycle, from == 1
        end
      elseif not queue.done[other.id] then
        local doing = activity(other)
        if doing == "queued" then
          walk(other)
        else
          queue.done[other.id] = true
          if stopped[doing] then queue.stopped = queue.stopped or {train = other, doing = doing} end
        end
      end
    end
    if hold.circuit and current ~= train then queue.circuit = queue.circuit or hold.circuit end
    queue.stack[#queue.stack] = nil
    queue.depth[current.id] = nil
    queue.done[current.id] = true
  end
  walk(train)
  return queue
end

local function friendly(train, force)
  local stock = train.front_stock
  return stock and (stock.force == force or force.get_friend(stock.force))
end

-- Adds a ring to the result. Trains of an unfriendly force are never pointed at.
local function mark(result, entity, force)
  if entity.type ~= "rail-signal" and entity.type ~= "rail-chain-signal" then
    local train = entity.train
    if not friendly(train, force) then
      result.foreign_blocker = true
      return
    end
  end
  result.marks = result.marks or {}
  result.marks[#result.marks + 1] = entity
end

local function describe(train, force)
  return friendly(train, force) and {"train-path-check.doing-" .. activity(train)}
    or {"train-path-check.doing-foreign"}
end

-- What the checks of one surface in one tick can share.
function waiting.context()
  return {rails = {}, holds = {}}
end

-- Adds cause, marks and counts to the result of a train waiting or braking at a signal.
function waiting.explain(train, force, result, context)
  context = context or waiting.context()
  local queue = follow(train, context)
  local own = queue.own
  if not own then return end

  if queue.own_cycle or (queue.cycle and not own.circuit) then
    result.cause = queue.own_cycle and "deadlock" or "queue-deadlock"
    result.count = #queue.cycle
    for i = 1, math.min(#queue.cycle, 8) do
      local other = queue.cycle[i]
      if other ~= train then mark(result, other.front_stock, force) end
    end
  elseif own.circuit then
    result.cause = "circuit"
    mark(result, own.circuit, force)
  elseif queue.stopped then
    result.cause = "stopped"
    result.blocker = describe(queue.stopped.train, force)
    mark(result, queue.stopped.train.front_stock, force)
  elseif queue.circuit then
    result.cause = "queue-circuit"
    mark(result, queue.circuit, force)
  elseif own.blockers[1] then
    result.cause = "train"
    result.blocker = describe(own.blockers[1], force)
    mark(result, own.blockers[1].front_stock, force)
  elseif own.reserved then
    result.cause = "reserved"
  end
end

waiting.limits = limits
waiting.out_of_fuel = out_of_fuel
return waiting
