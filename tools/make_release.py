#!/usr/bin/env python3
"""Makes the two portal zips in dist/release/: the version in info.json for Factorio 2.0 and the next one for 2.1 (the portal needs
different version numbers). Run tools/package.sh first. The code is identical; only version and changelog differ."""
import json, pathlib, zipfile

ROOT = pathlib.Path(__file__).resolve().parent.parent
OUT = ROOT / "dist" / "release"
OUT.mkdir(parents=True, exist_ok=True)
SEP = "-" * 99 + "\n"
OLD = json.loads((ROOT / "train-path-check" / "info.json").read_text())["version"]
NEW = OLD.rsplit(".", 1)[0] + "." + str(int(OLD.rsplit(".", 1)[1]) + 1)


def repack(source, version):
    target = OUT / f"train-path-check_{version}.zip"
    with zipfile.ZipFile(source) as old, zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as new:
        for name in old.namelist():
            if name.endswith("/"):
                continue
            data = old.read(name)
            rest = name.split("/", 1)[1]
            if rest == "info.json":
                info = json.loads(data)
                info["version"] = version
                data = (json.dumps(info, indent=2) + "\n").encode()
            if rest == "changelog.txt" and version == NEW:
                entry = SEP + f"Version: {NEW}\n  Changes:\n    - The Factorio 2.1 build of {OLD}.\n"
                data = entry.encode() + data
            new.writestr(f"train-path-check_{version}/{rest}", data)
    print(target)


repack(ROOT / "dist" / "2.0" / f"train-path-check_{OLD}.zip", OLD)
repack(ROOT / "dist" / f"train-path-check_{OLD}.zip", NEW)
