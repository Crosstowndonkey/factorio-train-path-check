"""Run the compatibility matrix with installed mod archives and isolated saves."""

import argparse
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
ENGINE_VERSION = os.environ.get("FACTORIO_VERSION", "2.1")


def default_engine():
    if ENGINE_VERSION == "2.0":
        return os.environ.get("FACTORIO_20", Path.home() /
                              "Projects/factorio-versions/2.0.76-dl/factorio/bin/x64/factorio")
    return os.environ.get("FACTORIO_21",
                          "/mnt/GamingSSD/SteamLibrary/steamapps/common/Factorio/bin/x64/factorio")


def release_archive():
    return Path(subprocess.check_output(
        [ROOT / "tools/package.sh", "--build", ENGINE_VERSION], text=True).strip())


def test_metadata(info):
    return {**info, "factorio_version": ENGINE_VERSION, "dependencies": [
        dep.replace("base >= 2.1.0", f"base >= {ENGINE_VERSION}.0") for dep in info["dependencies"]
    ]}
SA = ("space-age",)
SE = ("space-exploration", "elevated-rails")
PLANETS = ("planet-muluna", "maraxsis", "castra", "Cerys-Moon-of-Fulgora", "corrundum")
MATRIX = {
    "space-age": SA,
    "sa-cybersyn": SA + ("cybersyn",),
    "sa-ltn": SA + ("LogisticTrainNetwork",),
    "sa-ltn-manager": SA + ("LogisticTrainNetwork", "LtnManager"),
    "se": SE,
    "se-trains": SE + ("se-space-trains", "LogisticTrainNetwork"),
    "se-trains-ltn": SE + ("se-space-trains", "se-ltn-glue"),
    "sa-planets": SA + PLANETS,
    "sa-planets-without-castra": SA + tuple(planet for planet in PLANETS if planet != "castra"),
    **{"sa-" + planet.lower(): SA + (planet,) for planet in PLANETS},
    "k2": ("Krastorio2",),
    "sa-k2": SA + ("Krastorio2",),
    "rail-mods": ("elevated-rails", "minimalist-rails", "ElectricTrains"),
}
DEP = re.compile(r"([!?+~]|\(\?\))?\s*([^<>=]+?)(?:\s*(>=|<=|=|>|<)\s*([\d.]+))?")
OPERATORS = {
    ">=": lambda a, b: a >= b, "<=": lambda a, b: a <= b,
    "=": lambda a, b: a == b, ">": lambda a, b: a > b, "<": lambda a, b: a < b,
}


def version(value):
    return tuple(int(i) for i in value.split(".")) + (0,) * (3 - len(value.split(".")))


def catalog(data, source):
    mods = {}
    for info in data.glob("*/info.json"):
        mod = json.loads(info.read_text())
        if "version" not in mod:
            continue
        mods.setdefault(mod["name"], []).append((mod, None))
    for path in sorted(source.glob("*.zip")):
        with ZipFile(path) as package:
            info = next((n for n in package.namelist() if n.count("/") == 1 and n.endswith("/info.json")), None)
            if not info:
                continue
            mod = json.loads(package.read(info))
            if "version" not in mod:
                continue
            mods.setdefault(mod["name"], []).append((mod, path))
    for candidates in mods.values():
        candidates.sort(key=lambda candidate: version(candidate[0]["version"]), reverse=True)
    return mods


def dependencies(mod):
    for dep in mod.get("dependencies", ["base"]):
        match = DEP.fullmatch(dep.strip())
        if not match:
            raise ValueError(f"{mod['name']}: cannot parse dependency {dep!r}")
        flag, name, op, wanted = match.groups()
        yield flag, name.strip(), op, wanted


def resolve(mods, required, chosen=None):
    chosen = {} if chosen is None else chosen
    if not required:
        for mod, _ in chosen.values():
            for flag, name, op, minimum in dependencies(mod):
                if name in chosen and flag == "!":
                    raise ValueError(f"{mod['name']}: incompatible with {name}")
                if name in chosen and op and flag in ("?", "(?)"):
                    if not OPERATORS[op](version(chosen[name][0]["version"]), version(minimum)):
                        raise ValueError(f"{mod['name']}: needs enabled {name} {op} {minimum}")
        return chosen
    (owner, name, op, minimum), *remaining = required
    candidates = [chosen[name]] if name in chosen else mods.get(name, [])
    failure = f"{owner}: missing {name}" + (f" {op} {minimum}" if op else "")
    for mod, path in candidates:
        if op and not OPERATORS[op](version(mod["version"]), version(minimum)):
            continue
        extra = [] if name in chosen else [
            (name, dep, comparator, wanted)
            for flag, dep, comparator, wanted in dependencies(mod) if flag in (None, "+", "~")
        ]
        try:
            return resolve(mods, extra + remaining, {**chosen, name: (mod, path)})
        except ValueError as error:
            failure = str(error)
    raise ValueError(failure)


def execute(args, log):
    with log.open("w") as stream:
        result = subprocess.run(args, stdout=stream, stderr=subprocess.STDOUT)
    lines = log.read_text(errors="replace").splitlines()
    warnings = [
        line for line in lines
        if re.search(r"train[- ]path[- ]check", line, re.IGNORECASE)
        and re.search(r"\b(?:Warning|Error)\b", line)
    ]
    if result.returncode or warnings:
        assertions = [line for line in lines if line.startswith("FAIL ")]
        raise ValueError("\n".join(warnings or assertions or lines[-28:]))
    return lines


def run_set(name, chosen, work, cache, executable, archive, adversarial=False):
    run = work / name
    mods = run / "mods"
    mods.mkdir(parents=True)
    (run / "write").mkdir()
    for _, source in chosen.values():
        if source:
            copy = cache / source.name
            if not copy.exists():
                shutil.copy2(source, copy)
            os.link(copy, mods / copy.name)
    config = run / "config.ini"
    config.write_text(f"[path]\nread-data={executable.parents[2] / 'data'}\nwrite-data={run / 'write'}\n")
    args = [str(executable), "-c", str(config), "--mod-directory", str(mods)]
    create = ["--map-gen-settings", str(ROOT / "tests/map-gen-settings.json"), "--create"]
    shutil.copy2(archive, mods)

    def mod_list(tests, production=True):
        enabled = set(chosen)
        if production:
            enabled.add("train-path-check")
        if tests:
            enabled.add("route-tests")
        disabled = {"space-age", "elevated-rails", "quality", "recycler", "route-tests", "train-path-check"} - enabled
        entries = [{"name": mod, "enabled": True} for mod in sorted(enabled)]
        entries.extend({"name": mod, "enabled": False} for mod in sorted(disabled))
        (mods / "mod-list.json").write_text(json.dumps({"mods": entries}))

    stage = "release"
    try:
        mod_list(False)
        execute(args + create + [str(run / "release.zip")], run / "release.log")
        print(f"LOAD {name} OK", flush=True)

        stage = "fixtures-create"
        (mods / archive.name).unlink()
        with ZipFile(archive) as package:
            package.extractall(mods)
        (mods / archive.stem).rename(mods / "train-path-check")
        shutil.copytree(ROOT / "tests/route-tests", mods / "route-tests")
        shutil.copy2(ROOT / "tests/test-mode.lua", mods / "route-tests")
        (mods / "route-tests/test-override.lua").write_text("return false\n")
        for module in ("compat-surfaces.lua", "compat-rewrites.lua", "compat-elevator.lua"):
            shutil.copy2(ROOT / "tests" / module, mods / "route-tests" / module)
        if adversarial:
            for module in ("compat-adversarial.lua", "compat-ltn-dispatch.lua"):
                shutil.copy2(ROOT / "tests" / module, mods / "route-tests")
        suite = mods / "route-tests/control.lua"
        suite.write_text(suite.read_text().replace("nil -- COMPAT MODULE", 'require("compat-surfaces")')
                         .replace("nil -- COMPAT REWRITES", 'require("compat-rewrites")')
                         .replace("nil -- COMPAT QA", 'require("compat-adversarial")' if adversarial else "nil"))
        metadata = mods / "route-tests/info.json"
        info = test_metadata(json.loads(metadata.read_text()))
        info["dependencies"].extend("? " + mod for mod in sorted(set(chosen) - {"base"}))
        metadata.write_text(json.dumps(info))
        classifier = mods / "train-path-check/scripts/diagnose.lua"
        classifier.write_text(classifier.read_text().replace("return diagnose", """
diagnose.test_failure = failure
diagnose.test_limits = limits
diagnose.test_accessibility = accessibility
diagnose.test_connected = connected
return diagnose"""))
        shutil.copy2(ROOT / "tests/gui-model.lua", mods / "train-path-check")
        with (mods / "train-path-check/control.lua").open("a") as driver:
            driver.write((ROOT / "tests/driver.lua").read_text())
        mod_list(True)
        setup = execute(args + create + [str(run / "fixtures.zip")], run / "fixtures-create.log")

        stage = "fixtures-run"
        mod_list(True)
        save = str(run / "fixtures.zip")
        if "space-exploration" in chosen:
            # A test-save creates the player SE requires to authorize elevator placement.
            test = ["--test-save", save, "--test-ticks", "860", "--test-arg", "route-compat-se"]
        elif adversarial:
            test = ["--test-save", save, "--test-ticks", "1260", "--test-arg", "route-compat-qa"]
        else:
            test = ["--benchmark", save, "--benchmark-ticks", "360", "--benchmark-runs", "1"]
        lines = execute(args + test, run / "fixtures-run.log")
        failures = [line for line in lines if line.startswith("FAIL ")]
        if failures or "COMPLETE route-tests" not in lines:
            raise ValueError("\n".join(failures) or "Missing completion marker")
        expected = {line.removeprefix("SURFACE fixture setup ") for line in setup
                    if line.startswith("SURFACE fixture setup ")}
        exercised = {line.removeprefix("SURFACE classifier ") for line in lines
                     if line.startswith("SURFACE classifier ")}
        required = {"Nauvis"}
        if "space-age" in chosen:
            required = {"planet " + planet for planet in ("nauvis", "vulcanus", "fulgora", "gleba", "aquilo")}
            if any(line.startswith("SURFACE platform rail was script-creatable") for line in setup):
                required.add("platform")
        elif "space-exploration" in chosen:
            required = {"SE zone Nauvis", "SE orbit Nauvis Orbit"}
        if not required <= expected or expected != exercised:
            raise ValueError(f"Expected surface fixtures: {sorted(required | expected)}; ran: {sorted(exercised)}")
        for line in setup + lines:
            if line.startswith(("SURFACE ", "LIMIT ")):
                print(line, flush=True)
        print(f"FIXTURES {name} OK ({sum(line.startswith('PASS ') for line in lines)} PASS)", flush=True)
        return True
    except ValueError as error:
        print(f"FAIL {name} {stage}: {error}", flush=True)
        if stage == "release":
            mod_list(False, production=False)
            try:
                execute(args + create + [str(run / "control.zip")], run / "control.log")
            except ValueError:
                print(f"CONTROL {name} also failed with Train Path Check disabled", flush=True)
            else:
                print(f"CONTROL {name} loads with Train Path Check disabled", flush=True)
        return False
    finally:
        # Third-party archives are shared against the private source cache.
        shutil.rmtree(mods)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--factorio", type=Path, default=Path(os.environ.get(
        "FACTORIO", default_engine())))
    parser.add_argument("--adversarial", action="store_true")
    parser.add_argument("--source", type=Path, default=ROOT / "scratch/mods-src")
    parser.add_argument("sets", nargs="*", metavar="SET", help=", ".join(MATRIX))
    args = parser.parse_args()
    for name in args.sets:
        if name not in MATRIX:
            parser.error(f"unknown set {name}")
    cache = ROOT / "scratch/mods-src"
    cache.mkdir(parents=True, exist_ok=True)
    work = Path(tempfile.mkdtemp(prefix="compat-", dir=cache.parent))
    print(f"Logs and saves: {work}", flush=True)
    executable = args.factorio.resolve()
    mods = catalog(executable.parents[2] / "data", args.source)
    archive = release_archive()
    success = True
    for name in args.sets or MATRIX:
        try:
            required = [("matrix", mod, None, None) for mod in ("base", *MATRIX[name])]
            if ENGINE_VERSION == "2.0":
                compatible = {mod: [entry for entry in entries if entry[1] is None
                                    or entry[0].get("factorio_version") == ENGINE_VERSION]
                              for mod, entries in mods.items()}
                try:
                    chosen = resolve(compatible, required)
                except ValueError as error:
                    print(f"BLOCKED {name} on {ENGINE_VERSION}: {error}", flush=True)
                    chosen = resolve(mods, required)
            else:
                chosen = resolve(mods, required)
        except ValueError as error:
            print(f"SKIP {name}: {error}", flush=True)
            success = False
            continue
        print(f"SET {name} " + " ".join(f"{mod}={info['version']}" for mod, (info, _) in sorted(chosen.items())), flush=True)
        success = run_set(name, chosen, work, cache, executable, archive, args.adversarial) and success
    return 0 if success else 1


if __name__ == "__main__":
    sys.exit(main())
