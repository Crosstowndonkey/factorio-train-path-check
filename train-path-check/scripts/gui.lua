local markers = require("scripts.markers")
local gui = {map_name = "train-path-check-map"}
gui.frame_name = "train-path-check-panel"
gui.close_name = "train-path-check-close"

function gui.clear(player)
  markers.clear(player.index)
  local frame = player.gui.screen[gui.frame_name]
  if frame then frame.destroy() end
end

local function label(frame, caption)
  local element = frame.add{type = "label", caption = caption}
  element.style.single_line = false
  element.style.maximal_width = 420
end

function gui.show(player, result, selection)
  gui.clear(player)
  local frame = player.gui.screen.add{type = "frame", name = gui.frame_name, direction = "vertical",
    caption = {"train-path-check.title"}}
  frame.auto_center = true
  if result.surface then
    label(frame, {"train-path-check.destination", result.destination or {"train-path-check.unspecified"}, result.surface})
  end
  label(frame, {"train-path-check." .. result.code})

  local evidence = {""}
  local function detail(caption)
    if #evidence > 1 then evidence[#evidence + 1] = "  " end
    evidence[#evidence + 1] = caption
  end
  if result.native_full then detail({"train-path-check.native-full"}) end
  if result.other_surface then detail({"train-path-check.other-surface"}) end
  if result.available then
    detail({"train-path-check.availability", result.available, result.full, result.disabled, result.unattached})
  end
  if result.reserved and result.limit < 4294967295 then
    detail({"train-path-check.reservations", result.reserved, result.limit})
  end
  if result.reason then detail({"train-path-check." .. result.reason}) end
  if result.code == "unknown" and result.probe_reason and result.probe_reason ~= result.reason then
    detail({"train-path-check." .. result.probe_reason})
  end
  if result.code == "unknown" and result.physical then detail({"train-path-check.connected"}) end
  if result.endpoint and result.code ~= "probe-route" then
    detail({"train-path-check.endpoint", result.endpoint.x, result.endpoint.y})
  end
  if #evidence > 1 then label(frame, evidence) end
  if markers.show(player, result, selection) then
    if result.nearest then
      local pos = result.nearest.position
      local layer = result.nearest.layer == defines.rail_layer.elevated and
        {"train-path-check.elevated"} or {"train-path-check.ground"}
      label(frame, {"train-path-check.open-end", pos.x, pos.y, layer})
    else
      label(frame, {"train-path-check.stop-ring"})
    end
    frame.add{type = "button", name = gui.map_name, caption = {"train-path-check.map"}}
  end
  frame.add{type = "button", name = gui.close_name, caption = {"gui.close"}}
  frame.force_auto_center()
  if not player.opened then player.opened = frame end
end

return gui
