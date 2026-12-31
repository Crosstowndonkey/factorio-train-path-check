-- Which trains are stuck, and since when? The game says when a train changes state, so only the start of a wait
-- is written down and nothing runs in between. Finding the stuck trains happens when a player opens the list.
local waiting = require("scripts.waiting")
local stuck = {}
local states = defines.train_state
-- signal: how long a wait at a signal is normal traffic (ticks). rows: how many trains the list shows.
stuck.limits = {signal = 3600, rows = 40}

local function note(id, state)
  local entry = storage.since[id]
  if not entry or entry.state ~= state then
    entry = {state = state, tick = game.tick}
    storage.since[id] = entry
  end
  return entry
end

function stuck.changed(train)
  local state = train.state
  if state == states.no_path or state == states.wait_signal then
    note(train.id, state)
  else
    storage.since[train.id] = nil
  end
end

-- Trains that were already waiting when the mod was added count from now.
function stuck.scan()
  storage.since = {}
  for _, train in ipairs(game.train_manager.get_trains{}) do stuck.changed(train) end
end

local function problem(train)
  local state = train.state
  if state == states.no_path then return "no-path", note(train.id, state) end
  if state ~= states.wait_signal and state ~= states.on_the_path then return end
  if waiting.out_of_fuel(train) then return "no-fuel", note(train.id, "dry") end
  if state == states.wait_signal then
    local entry = note(train.id, state)
    if game.tick - entry.tick >= stuck.limits.signal then return "signal", entry end
  end
end

-- The force's stuck trains, the longest wait first, and how many there are in all.
function stuck.find(force)
  local rows = {}
  for _, train in ipairs(game.train_manager.get_trains{force = force, is_manual = false, is_moving = false}) do
    local stock = train.front_stock
    if stock and stock.force == force then
      local code, entry = problem(train)
      if code then rows[#rows + 1] = {code = code, tick = entry.tick, stock = stock, id = train.id} end
    end
  end
  table.sort(rows, function(a, b)
    if a.tick ~= b.tick then return a.tick < b.tick end
    return a.id < b.id
  end)
  local total = #rows
  for i = total, stuck.limits.rows + 1, -1 do rows[i] = nil end

  local contexts = {}
  for _, row in ipairs(rows) do
    if row.code == "signal" then
      local surface = row.stock.surface.index
      contexts[surface] = contexts[surface] or waiting.context()
      local result = {}
      waiting.explain(row.stock.train, force, result, contexts[surface])
      row.cause = result.cause
    end
  end
  return rows, total
end

-- Alerts. The game has its own for "no path" and "out of fuel", so these are only about signals. An alert goes
-- away by itself after ten seconds, so it is raised again while the train is still there.
local function minutes(player)
  return player.mod_settings["train-path-check-alert-minutes"].value
end

function stuck.alert()
  local wanted = {}
  for _, player in pairs(game.connected_players) do
    if minutes(player) > 0 then wanted[#wanted + 1] = {player = player, ticks = minutes(player) * 3600} end
  end
  if not wanted[1] then return end
  for id, entry in pairs(storage.since) do
    local train = game.train_manager.get_train_by_id(id)
    if not train then
      storage.since[id] = nil
    elseif entry.state == states.wait_signal and train.state == states.wait_signal then
      local waited = game.tick - entry.tick
      local stock = train.front_stock
      for _, want in ipairs(wanted) do
        if waited >= want.ticks and stock.force == want.player.force then
          want.player.add_custom_alert(stock, {type = "item", name = "rail-signal"},
            {"train-path-check.alert", math.floor(waited / 3600)}, true)
        end
      end
    end
  end
end

function stuck.resume()
  script.on_nth_tick(300, storage.alerting and stuck.alert or nil)
end

-- Runs the alert check only while somebody wants it.
function stuck.settings_changed()
  storage.alerting = false
  for _, player in pairs(game.players) do
    if minutes(player) > 0 then storage.alerting = true end
  end
  stuck.resume()
end

return stuck
