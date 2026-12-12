"""Measure an unchanged, populated save with Train Path Check enabled and disabled."""

import argparse
import json
import os
from pathlib import Path
import shutil
import tempfile

from compat_matrix import MATRIX, ROOT, catalog, execute, release_archive, resolve


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("set", choices=MATRIX)
    parser.add_argument("--source-disabled", action="store_true",
                        help="create the common benchmark save with the checker disabled")
    parser.add_argument("--factorio", type=Path, default=Path(os.environ.get(
        "FACTORIO", "/mnt/GamingSSD/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio")))
    options = parser.parse_args()
    executable = options.factorio.resolve()
    work = Path(tempfile.mkdtemp(prefix="compat-perf-", dir=ROOT / "scratch"))
    print(f"Logs and save: {work}", flush=True)
    mods = work / "mods"
    mods.mkdir()
    (work / "write").mkdir()
    config = work / "config.ini"
    config.write_text(f"[path]\nread-data=__PATH__system-read-data__\nwrite-data={work / 'write'}\n")
    args = [str(executable), "-c", str(config), "--mod-directory", str(mods)]
    source = ROOT / "scratch/mods-src"
    chosen = resolve(catalog(executable.parents[2] / "data", source),
                     [("benchmark", name, None, None) for name in ("base", *MATRIX[options.set])])
    for _, archive in chosen.values():
        if archive:
            os.link(archive, mods / archive.name)
    package = release_archive()
    shutil.copy2(package, mods)
    shutil.copytree(ROOT / "tests/route-scale", mods / "route-scale")
    shutil.copy2(ROOT / "tests/test-mode.lua", mods / "route-scale")
    (mods / "route-scale/test-override.lua").write_text("return false\n")
    shutil.copy2(ROOT / "tests/route-tests/fixtures.lua", mods / "route-scale")
    names = set(chosen) | {"route-scale", "train-path-check", "space-age", "elevated-rails", "quality", "recycler"}

    def set_enabled(checker):
        enabled = set(chosen) | {"route-scale"}
        if checker:
            enabled.add("train-path-check")
        (mods / "mod-list.json").write_text(json.dumps({"mods": [
            {"name": name, "enabled": name in enabled} for name in sorted(names)
        ]}))

    save = str(work / "idle.zip")
    set_enabled(not options.source_disabled)
    lines = execute(args + ["--create", save, "--map-gen-settings", str(ROOT / "tests/map-gen-settings.json")],
                    work / "create.log")
    print(next(line for line in lines if line.startswith("PASS scale fixture")), flush=True)
    for pair in range(1, 6):
        for enabled in ((True, False) if pair % 2 else (False, True)):
            set_enabled(enabled)
            label = f"{pair}-{'enabled' if enabled else 'disabled'}"
            lines = execute(args + ["--benchmark", save, "--benchmark-ticks", "3600", "--benchmark-runs", "1"],
                            work / f"{label}.log")
            print(label, *(line.strip() for line in lines
                           if "Factorio initialised" in line or line.startswith("  avg:")), flush=True)


if __name__ == "__main__":
    main()
