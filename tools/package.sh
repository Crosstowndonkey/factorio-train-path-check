#!/usr/bin/env bash
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
source "$root/tools/engine.sh"
name=train-path-check
release="$(python3 -c 'import json, sys; print(json.load(open(sys.argv[1]))["version"])' "$root/$name/info.json")"
folder="${name}_${release}"
work="$(mktemp -d)"
trap 'rm -rf -- "$work"' EXIT

build() {
  local version="$1" output="$root/dist"
  [[ "$version" != 2.0 ]] || output="$output/2.0"
  mkdir -p "$output" "$work/$version"
  cp -R "$root/$name" "$work/$version/$folder"
  if [[ "$version" == 2.0 ]]; then
    sed -i 's/"2.1"/"2.0"/g; s/base >= 2.1.0/base >= 2.0.36/g' "$work/$version/$folder/info.json"
  fi
  local archive="$work/$version/$folder.zip"
  (cd "$work/$version" && python3 -m zipfile -c "$folder.zip" "$folder")
unzip -tq "$archive" >&2
python3 - "$archive" "$version" <<'PYZIP'
import json
import configparser
from pathlib import Path
import re
import struct
import sys
from zipfile import ZipFile

archive = Path(sys.argv[1])
folder = archive.stem + "/"
with ZipFile(archive) as package:
    assert all(name.startswith(folder) for name in package.namelist())
    info = json.loads(package.read(folder + "info.json"))
    assert archive.stem == f"{info['name']}_{info['version']}"
    assert info["author"] == "Crosstowndonkey"
    assert info["factorio_version"] == sys.argv[2]
    assert info["dependencies"] == ["base >= " + {"2.0": "2.0.36", "2.1": "2.1.0"}[sys.argv[2]]]
    assert re.fullmatch(r"[A-Za-z0-9_-]{4,49}", info["name"])
    assert re.fullmatch(r"\d+\.\d+\.\d+", info["version"])
    assert info["title"].strip() and info["description"].strip()
    assert "route-check-test" not in package.read(folder + "control.lua").decode()
    changelog = package.read(folder + "changelog.txt").decode().splitlines()
    assert changelog[0] == "-" * 99 and changelog[1] == f"Version: {info['version']}"
    thumbnail = folder + "thumbnail.png"
    if thumbnail in package.namelist():
        png = package.read(thumbnail)
        assert png[:16] == b"\x89PNG\r\n\x1a\n\x00\x00\x00\rIHDR"
        assert struct.unpack(">II", png[16:24]) == (144, 144)

    locale = configparser.ConfigParser(interpolation=None)
    locale.read_string(package.read(folder + "locale/en/train-path-check.cfg").decode())
    assert locale["controls"][info["name"]].strip()
    messages = locale["train-path-check"]
    sources = ("control.lua", "scripts/diagnose.lua", "scripts/gui.lua", "scripts/markers.lua",
        "scripts/waiting.lua", "scripts/routefault.lua",
        "scripts/stuck.lua", "scripts/list.lua")
    expected = set()
    for source in sources:
        lua = package.read(folder + source).decode()
        expected.update(re.findall(r'"train-path-check\.([a-z-]+)"', lua))
    expected.update("""
        selection foreign wait-signal arrive-signal wait-station live-route manual no-schedule native-other
        missing unavailable unattached probe-route disconnected rejected unknown throttled target invalid-rail
        stop-cap rail-cap step-cap probe-invalid topology no-seeds cross-surface
        no-fuel head-no-fuel next-no-fuel stuck-no-path stuck-no-fuel
    """.split())
    # The headline and next-step keys are built from the result code.
    expected -= {"head-", "next-", "head-cause-", "next-cause-", "cause-", "doing-", "stuck-"}
    causes = "deadlock queue-deadlock stopped circuit queue-circuit train reserved signal side reverse".split()
    expected.update(prefix + cause for prefix in ("head-cause-", "cause-") for cause in causes)
    expected.update("next-cause-" + cause for cause in causes if cause not in ("train", "reserved"))
    expected.update("doing-" + doing for doing in
        "moving manual no-schedule no-path full station no-fuel queued foreign".split())
    expected.update("head-" + code for code in """selection foreign wait-signal arrive-signal wait-station live-route
        manual no-schedule native-other missing unavailable unattached probe-route disconnected rejected unknown
        throttled""".split())
    expected.update("next-" + code for code in """missing unavailable unattached disconnected gap rejected manual
        no-schedule""".split())
    assert expected <= messages.keys(), sorted(expected - messages.keys())
    assert all(messages[key].strip() for key in expected)
    # The limits named in the messages are the ones the code uses.
    limits = re.search(r"local limits = \{stops = (\d+), rails = (\d+), steps = (\d+)\}",
        package.read(folder + "scripts/diagnose.lua").decode())
    for key, limit in zip(("stop-cap", "rail-cap", "step-cap"), limits.groups()):
        assert re.search(r"[\d,]+", messages[key]).group().replace(",", "") == limit, (key, messages[key], limit)
    for key, count in {"destination": 2, "availability": 4, "reservations": 2, "endpoint": 2}.items():
        assert set(re.findall(r"__(\d+)__", messages[key])) == {str(n) for n in range(1, count + 1)}
PYZIP


  mv -f "$archive" "$output/$folder.zip"
  echo "$output/$folder.zip"
}

if [[ ${1:-} == --build && ( ${2:-} == 2.0 || ${2:-} == 2.1 ) ]]; then
  build "$2"
  exit
fi
[[ $# == 0 ]] || { echo "Usage: $0 [--build 2.0|2.1]" >&2; exit 2; }

for version in 2.0 2.1; do build "$version"; done
for runtime in 2.0 2.1; do
  select_engine "$runtime"
  for version in 2.0 2.1; do
    run="$work/load-$runtime-$version"
    mkdir -p "$run/write" "$run/mods"
    printf '[path]\nread-data=%s\nwrite-data=%s/write\n' "$read_data" "$run" > "$run/config.ini"
    archive="$root/dist/$folder.zip"
    [[ "$version" != 2.0 ]] || archive="$root/dist/2.0/$folder.zip"
    cp "$archive" "$run/mods/"
    cat > "$run/mods/mod-list.json" <<'JSON'
{"mods":[{"name":"base","enabled":true},{"name":"train-path-check","enabled":true},{"name":"elevated-rails","enabled":false},{"name":"space-age","enabled":false},{"name":"quality","enabled":false},{"name":"recycler","enabled":false}]}
JSON
    status=0
    "$engine" -c "$run/config.ini" --mod-directory "$run/mods" --create "$run/map.zip" \
      --map-gen-settings "$root/tests/map-gen-settings.json" > "$run/load.log" 2>&1 || status=$?
    if [[ "$runtime" == "$version" && "$status" == 0 && -s "$run/map.zip" ]] &&
        rg -q "Loading mod $name $release" "$run/load.log"; then
      echo "PASS Factorio $runtime loads $version archive (exit $status)"
    elif [[ "$runtime" != "$version" && "$status" == 1 ]] &&
        rg -q "Failed to load mod \"$name\"" "$run/load.log" &&
        rg -Fq "Incompatible Factorio version (current: $runtime, required: $version)" "$run/load.log"; then
      echo "PASS Factorio $runtime rejects $version archive (exit $status)"
    else
      cat "$run/load.log" >&2
      exit 1
    fi
  done
done
