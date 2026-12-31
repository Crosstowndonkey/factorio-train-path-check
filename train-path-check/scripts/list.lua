-- The window with every stuck train.
local gui = require("scripts.gui")
local stuck = require("scripts.stuck")
local list = {frame_name = "train-path-check-stuck", close_name = "train-path-check-stuck-close",
  refresh_name = "train-path-check-stuck-refresh"}

local red = {deadlock = true, ["queue-deadlock"] = true, stopped = true}

function list.frame(player)
  return player.gui.screen[list.frame_name]
end

function list.clear(player)
  local frame = list.frame(player)
  storage.lists[player.index] = nil
  if not frame then return end
  local location = frame.location
  frame.destroy()
  return location
end

local function status(row)
  if row.code ~= "signal" then return {"train-path-check.stuck-" .. row.code} end
  return {row.cause and "train-path-check.head-cause-" .. row.cause or "train-path-check.head-wait-signal"}
end

local function name(row)
  local train = row.stock.train
  if train.group and train.group ~= "" then return train.group end
  for _, movers in pairs(train.locomotives) do
    if movers[1] then return movers[1].backer_name end
  end
  return "#" .. row.id
end

function list.show(player)
  local location = list.clear(player)
  local rows, total = stuck.find(player.force)
  local frame = player.gui.screen.add{type = "frame", name = list.frame_name, direction = "vertical"}
  -- Beside the check panel, which opens at the left edge.
  frame.location = location or {math.floor(8 + 410 * (player.display_scale or 1)), 80}
  gui.titlebar(frame, {"train-path-check.stuck-title", total}, list.refresh_name, list.close_name,
    {"train-path-check.stuck-refresh"})
  local body = frame.add{type = "frame", direction = "vertical", style = "inside_shallow_frame_with_padding"}
  local stocks = {}
  if total == 0 then
    body.add{type = "label", name = "tpc-none", caption = {"train-path-check.stuck-none"}}
  else
    local pane = body.add{type = "scroll-pane", name = "tpc-pane", horizontal_scroll_policy = "never"}
    pane.style.maximal_height = 480
    local rows_table = pane.add{type = "table", name = "tpc-rows", column_count = 6}
    rows_table.style.horizontal_spacing = 10
    rows_table.style.vertical_align = "center"
    for i, row in ipairs(rows) do
      stocks[i] = row.stock
      local light = (row.code ~= "signal" or red[row.cause]) and "red" or "yellow"
      rows_table.add{type = "sprite", sprite = gui.sprites[light]}
      local label = rows_table.add{type = "label", caption = name(row), tooltip = row.stock.surface.localised_name
        or row.stock.surface.name}
      label.style.maximal_width = 180
      rows_table.add{type = "label", caption = status(row)}
      local waited = math.floor((game.tick - row.tick) / 3600)
      rows_table.add{type = "label", caption = waited > 0 and {"train-path-check.stuck-minutes", waited}
        or {"train-path-check.stuck-new"}}
      rows_table.add{type = "button", caption = {"train-path-check.stuck-check"}, tags = {tpc_check = i}}
      rows_table.add{type = "button", caption = {"train-path-check.stuck-show"}, tags = {tpc_show = i}}
    end
    if total > #rows then
      body.add{type = "label", name = "tpc-more", caption = {"train-path-check.stuck-more", total - #rows}}
    end
  end
  storage.lists[player.index] = stocks
  player.opened = frame
end

return list
