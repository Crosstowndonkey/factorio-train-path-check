"""Exercise real Space Exploration elevator transfers in isolated headless saves."""

import argparse
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
from zipfile import ZipFile

from compat_matrix import ENGINE_VERSION, ROOT, MATRIX, catalog, default_engine, execute, release_archive, resolve, test_metadata


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--factorio", type=Path, default=Path(os.environ.get(
        "FACTORIO", default_engine())))
    parser.add_argument("--source", type=Path, default=Path.home() / ".factorio/mods")
    parser.add_argument("--probe-glue", action="store_true",
                        help="Run the LTN fixture with a scratch-only 2.1 metadata override for se-ltn-glue 0.7.1")
    parser.add_argument("--capture", action="store_true",
                        help="Open one isolated game to save a checkpoint, then reload it headless")
    parser.add_argument("--checkpoint", type=Path, help="Reload a previously captured elevator checkpoint")
    options = parser.parse_args()
    if sum((options.capture, options.probe_glue, options.checkpoint is not None)) > 1:
        parser.error("select at most one of --capture, --checkpoint, and --probe-glue")
    factorio = options.factorio.resolve()
    work = Path(tempfile.mkdtemp(prefix="elevator-", dir=ROOT / "scratch"))
    print(f"Elevator logs and saves: {work}", flush=True)
    mods = work / "mods"
    mods.mkdir()
    (work / "write").mkdir()
    config = work / "config.ini"
    config.write_text(f"[path]\nread-data={factorio.parents[2] / 'data'}\nwrite-data={work / 'write'}\n")
    args = [str(factorio), "-c", str(config), "--mod-directory", str(mods)]
    mod_set = "se-trains-ltn" if options.probe_glue else "se-trains"
    chosen = resolve(catalog(factorio.parents[2] / "data", options.source),
                     [("elevator", mod, None, None) for mod in ("base", *MATRIX[mod_set])])
    for mod, (info, source) in sorted(chosen.items()):
        print(f"MOD {mod} {info['version']}", flush=True)
        if options.probe_glue and ENGINE_VERSION == "2.1" and mod == "se-ltn-glue":
            assert info["version"] == "0.7.1" and info["factorio_version"] == "2.0"
            with ZipFile(source) as package:
                package.extractall(mods)
                metadata = mods / next(name for name in package.namelist()
                                       if name.count("/") == 1 and name.endswith("/info.json"))
            metadata.write_text(json.dumps({**info, "factorio_version": "2.1"}))
            print("PROBE se-ltn-glue metadata overridden in scratch only", flush=True)
        elif source:
            cached = ROOT / "scratch/mods-src" / source.name
            cached.parent.mkdir(exist_ok=True)
            if not cached.exists():
                shutil.copy2(source, cached)
            os.link(cached, mods / source.name)
    archive = release_archive()
    with ZipFile(archive) as package:
        package.extractall(mods)
    control = mods / archive.stem / "control.lua"
    with control.open("a") as driver:
        driver.write((ROOT / "tests/route-elevator/driver.lua").read_text())
    fixture = mods / "route-elevator"
    shutil.copytree(ROOT / "tests/route-elevator", fixture, ignore=shutil.ignore_patterns("driver.lua"))
    metadata = fixture / "info.json"
    metadata.write_text(json.dumps(test_metadata(json.loads(metadata.read_text()))))
    capture_mode = fixture / "capture-mode.lua"
    capture_mode.write_text("return false\n")
    for source in ("compat-elevator.lua", "route-tests/fixtures.lua"):
        shutil.copy2(ROOT / "tests" / source, fixture)

    def mod_list(checker):
        enabled = set(chosen) | {"route-elevator"}
        if checker:
            enabled.add("train-path-check")
        names = enabled | {"space-age", "quality", "recycler", "train-path-check"}
        (mods / "mod-list.json").write_text(json.dumps({"mods": [
            {"name": name, "enabled": name in enabled} for name in sorted(names)]}))

    def run(mode, enabled, start):
        mod_list(enabled)
        label = f"{mode}-{'on' if enabled else 'off'}"
        lines = execute(args + ["--test-save", str(start), "--test-ticks", "5000", "--test-arg", mode],
                        work / f"{label}.log")
        for line in lines:
            if line.startswith(("PASS ", "OUTCOME ", "CHECKPOINT ")):
                print(f"{label} {line}", flush=True)
        if f"COMPLETE {mode}" not in lines:
            raise ValueError(f"{label}: missing completion marker")
        return [line for line in lines if line.startswith("OUTCOME ")]

    mod_list(options.probe_glue)
    initial = work / "initial.zip"
    execute(args + ["--create", str(initial), "--map-gen-settings", str(ROOT / "tests/map-gen-settings.json")],
            work / "create.log")
    if options.probe_glue:
        run("ltn", True, initial)
        return
    outcomes = {}
    for direction in ("up", "down"):
        outcomes[direction] = run(direction, False, initial)
        if len(outcomes[direction]) != 1 or outcomes[direction] != run(direction, True, initial):
            raise ValueError(f"{direction}: enabled and disabled outcomes differ")
        print(f"PASS {direction} crossing outcome matches disabled control", flush=True)
    checkpoint = options.checkpoint
    if options.capture:
        mod_list(True)
        capture_mode.write_text('return "capture"\n')
        checkpoint = capture_checkpoint(args, initial, work)
    if not checkpoint:
        print("SKIP checkpoint reload: use --capture or --checkpoint", flush=True)
        return
    for mode, enabled in (("reload", True), ("remove", False)):
        if run(mode, enabled, checkpoint) != outcomes["up"]:
            raise ValueError(f"{mode}: outcome differs from uninterrupted disabled control")
        print(f"PASS {mode} outcome matches uninterrupted disabled control", flush=True)


def capture_checkpoint(args, initial, work):
    checkpoint = work / "write/saves/_autosave-elevator-mid.zip"
    log = work / "capture.log"
    command = args + ["--load-game", str(initial), "--window-size", "960x540", "--disable-audio",
                      "--force-graphics-preset", "very-low", "--disable-migration-window"]
    with log.open("w") as stream:
        process = subprocess.Popen(command, stdout=stream, stderr=subprocess.STDOUT)
        try:
            deadline = time.monotonic() + 120
            while time.monotonic() < deadline and process.poll() is None:
                if checkpoint.exists():
                    with ZipFile(checkpoint) as package:
                        if any(name.endswith("/level.dat") for name in package.namelist()):
                            print(f"PASS captured {checkpoint}", flush=True)
                            return checkpoint
                time.sleep(0.25)
            raise ValueError(f"checkpoint not saved; see {log}")
        finally:
            if process.poll() is None:
                process.terminate()
                try:
                    process.wait(timeout=10)
                except subprocess.TimeoutExpired:
                    process.kill()
                    process.wait()


if __name__ == "__main__":
    try:
        main()
    except (ValueError, AssertionError) as error:
        raise SystemExit(f"FAIL elevator {error}") from error
