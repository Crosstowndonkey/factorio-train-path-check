"""Verify headless save loads when SE or Cybersyn is added and removed."""

import argparse
import json
import os
from pathlib import Path
import tempfile
from zipfile import ZipFile

from compat_matrix import MATRIX, ROOT, catalog, execute, release_archive, resolve


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--factorio", type=Path, default=Path(os.environ.get(
        "FACTORIO", "/mnt/GamingSSD/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio")))
    options = parser.parse_args()
    executable = options.factorio.resolve()
    work = Path(tempfile.mkdtemp(prefix="compat-reload-", dir=ROOT / "scratch"))
    print(f"Logs and saves: {work}", flush=True)
    mods = work / "mods"
    mods.mkdir()
    (work / "write").mkdir()
    config = work / "config.ini"
    config.write_text(f"[path]\nread-data=__PATH__system-read-data__\nwrite-data={work / 'write'}\n")
    args = [str(executable), "-c", str(config), "--mod-directory", str(mods)]
    source = ROOT / "scratch/mods-src"
    available = catalog(executable.parents[2] / "data", source)
    sets = {name: resolve(available, [("reload", mod, None, None) for mod in ("base", *roots)])
            for name, roots in (("base", ()), ("se", MATRIX["se"]),
                                ("space-age", MATRIX["space-age"]), ("sa-cybersyn", MATRIX["sa-cybersyn"]))}
    names = {"quality", "recycler", "space-age", "elevated-rails", "train-path-check", "route-reload"}
    for chosen in sets.values():
        names.update(chosen)
        for _, archive in chosen.values():
            if archive and not (mods / archive.name).exists():
                os.link(archive, mods / archive.name)

    archive = release_archive()
    with ZipFile(archive) as package:
        package.extractall(mods)
    with (mods / archive.stem / "control.lua").open("a") as driver:
        driver.write('''
remote.add_interface("route-reload", {
  seed = function() assert(admit(234, game.tick)) end,
  verify = function()
    assert(storage.schema == schema and storage.last_request[234] == 0 and storage.global_request == 0)
    local player = assert(game.get_player(1))
    assert(request(player, nil).code == "selection")
    assert(player.gui.screen["train-path-check-panel"].children[1].caption[1] == "train-path-check.selection")
  end
})
''')

    fixture = mods / "route-reload"
    fixture.mkdir()
    (fixture / "info.json").write_text(json.dumps({
        "name": "route-reload", "version": "1.0.0", "title": "Route compatibility reload fixture",
        "author": "Crosstowndonkey", "factorio_version": "2.1", "dependencies": ["train-path-check"]
    }))
    (fixture / "control.lua").write_text('''
script.on_init(function() remote.call("route-reload", "seed") end)
script.on_configuration_changed(function() storage.reconfigured = true end)
if script.test_arg then
  script.on_nth_tick(6, function(event)
    if event.tick == 0 then return end
    assert(storage.reconfigured, "configuration-change event did not run")
    local name, operation = script.test_arg:match("^(.+):(.+)$")
    assert((script.active_mods[name] ~= nil) == (operation == "add"))
    remote.call("route-reload", "verify")
    print("COMPLETE " .. script.test_arg)
    script.finish_test(true)
  end)
end
''')

    def write_mod_list(name):
        enabled = set(sets[name]) | {"train-path-check", "route-reload"}
        (mods / "mod-list.json").write_text(json.dumps({"mods": [
            {"name": mod, "enabled": mod in enabled} for mod in sorted(names)
        ]}))

    for name in sets:
        write_mod_list(name)
        execute(args + ["--create", str(work / f"{name}.zip"), "--map-gen-settings",
                        str(ROOT / "tests/map-gen-settings.json")], work / f"create-{name}.log")
    for original, changed, other_mod in (("base", "se", "space-exploration"),
                                          ("space-age", "sa-cybersyn", "cybersyn")):
        for initial, destination, operation in ((original, changed, "add"), (changed, original, "remove")):
            write_mod_list(destination)
            test = f"{other_mod}:{operation}"
            lines = execute(args + ["--test-save", str(work / f"{initial}.zip"), "--test-ticks", "15",
                                    "--test-arg", test], work / f"{other_mod}-{operation}.log")
            assert f"COMPLETE {test}" in lines
            print(f"PASS {test} {initial} -> {destination}", flush=True)


if __name__ == "__main__":
    main()
