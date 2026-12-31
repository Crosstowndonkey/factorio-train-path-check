data:extend{
  {type = "bool-setting", name = "train-path-check-markers", setting_type = "runtime-per-user",
    default_value = true, order = "a"},
  {type = "int-setting", name = "train-path-check-alert-minutes", setting_type = "runtime-per-user",
    default_value = 0, minimum_value = 0, maximum_value = 600, order = "b"}
}
