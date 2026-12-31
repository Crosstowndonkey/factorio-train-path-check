
-- Appended to the isolated test copy.
remote.add_interface("route-elevator-check", {
  check = diagnose.check,
  input = function(index)
    script.get_event_handler("train-path-check"){player_index = index}
  end,
  verify_storage = function()
    for key, value in pairs(storage) do
      assert(key == "schema" or key == "last_request" or key == "global_request"
        or key == "markers" or key == "selection" or key == "lists"
        or key == "since" or key == "alerting", key)
      if key == "markers" or key == "selection" or key == "lists" then
        -- Both are per player: the rings on screen, the train the open panel is about and the trains in the open list.
        for index, entry in pairs(value) do
          assert(type(index) == "number" and entry ~= nil)
        end
      elseif key == "since" then
        -- When each waiting train started to wait, by train id.
        for id, entry in pairs(value) do
          assert(type(id) == "number" and type(entry.tick) == "number" and entry.state ~= nil)
        end
      elseif key == "alerting" then
        assert(type(value) == "boolean")
      elseif key == "last_request" then
        for index, tick in pairs(value) do
          assert(type(index) == "number" and type(tick) == "number")
        end
      else
        assert(type(value) == "number")
      end
    end
  end
})
