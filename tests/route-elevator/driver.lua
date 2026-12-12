
-- Appended to the isolated test copy.
remote.add_interface("route-elevator-check", {
  check = diagnose.check,
  input = function(index)
    script.get_event_handler("train-path-check"){player_index = index}
  end,
  verify_storage = function()
    for key, value in pairs(storage) do
      assert(key == "schema" or key == "last_request" or key == "global_request")
      if key == "last_request" then
        for index, tick in pairs(value) do
          assert(type(index) == "number" and type(tick) == "number")
        end
      else
        assert(type(value) == "number")
      end
    end
  end
})
