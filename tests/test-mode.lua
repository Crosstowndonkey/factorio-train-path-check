-- The benchmark runner has no test-save API on 2.0.
local override = require("test-override")
local ok, arg = pcall(function() return script.test_arg end)
return {
  arg = override or (ok and arg or nil),
  finish = function(success)
    storage.profile_finished = true
    if ok then script.finish_test(success) else assert(success, "test assertions failed") end
  end
}
