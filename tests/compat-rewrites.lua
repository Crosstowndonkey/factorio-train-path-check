return function(surface, fixture, expect, check)
  local prefix = "Compat " .. surface.index .. " "
  local function make(x, name, options)
    return fixture(surface, x, prefix .. name, options)
  end
  local records = make(340, "Schedule", {gap = 0, fuel = false})
  local schedule = records.train.get_schedule()
  local function rewrite(record, code)
    records.train.schedule = {current = 1, records = {record}}
    expect("schedule rewrite " .. code, code, records)
  end
  rewrite({station = prefix .. "Missing", temporary = true}, "missing")
  rewrite({rail = records.rails[-20], temporary = true, wait_conditions = {
    {type = "time", compare_type = "and", ticks = 180}
  }}, "disconnected")
  assert(schedule.valid)
  rewrite({station = records.name, temporary = true}, "disconnected")
  local stop = prototypes.entity["logistic-train-stop"] and "logistic-train-stop" or "train-stop"
  local locomotive = prototypes.entity["space-locomotive"] and "space-locomotive"
    or prototypes.entity["deg-electric-locomotive"] and "deg-electric-locomotive" or "locomotive"
  local quality = script.active_mods.quality and "rare" or nil
  local healthy = make(350, "Custom healthy", {stop = stop, locomotive = locomotive, quality = quality, fuel = false})
  local broken = make(360, "Custom gap", {stop = stop, locomotive = locomotive, quality = quality, fuel = false, gap = 0})
  if quality then
    check("rare rolling stock and stop created", healthy.stock.quality.name == quality and healthy.stop.quality.name == quality)
  end
  expect("custom healthy " .. locomotive .. "/" .. stop, "no-fuel", healthy, function() return healthy.train.has_path end)
  healthy.train.schedule = {current = 1, records = {{station = prefix .. "Reassigned", temporary = true}}}
  expect("dispatch rewrite supersedes a live route", "missing", healthy)
  healthy.train.schedule = {current = 1, records = {{station = healthy.name}}}
  expect("dispatch rewrite restores a live route", "no-fuel", healthy, function() return healthy.train.has_path end)
  expect("custom gap " .. locomotive .. "/" .. stop, "disconnected", broken)
end
