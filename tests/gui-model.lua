-- A 2.0 benchmark has no LuaPlayer. Exercise the real panel builder against
-- this minimal screen tree; the 2.1 test-save suite exercises real GUI objects.
local function node(values, parent)
  local element = values
  element.parent, element.valid, element.children, element.style = parent, true, {}, {}
  element.add = function(spec)
    local child = node(spec, element)
    if spec.name then
      assert(not element[spec.name], "duplicate GUI name")
      element[spec.name] = child
    end
    element.children[#element.children + 1] = child
    return child
  end
  element.destroy = function()
    assert(element.valid)
    element.valid = false
    for _, child in ipairs(element.children) do child.destroy() end
    if element.name then parent[element.name] = nil end
  end
  element.force_auto_center = function() assert(element.auto_center) end
  return element
end

return function(index, force)
  return {index = index, force = force, mod_settings = {["train-path-check-markers"] = {value = false}}, gui = {screen = node({})}}
end
