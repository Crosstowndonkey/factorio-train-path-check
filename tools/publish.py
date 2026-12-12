#!/usr/bin/env python3
"""First publication of Train Path Check on the mod portal. Run tools/package.sh and tools/make_release.py first.
Reads the API key from ~/.config/factorio/modportal-api-key; it goes to curl through stdin, never the command line.
Usage: tools/publish.py --first   (do not run again after it has published; use --details to change the page text)"""
import json, pathlib, subprocess, sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = "train-path-check"
API = "https://mods.factorio.com/api/v2/mods"
KEY_FILE = pathlib.Path.home() / ".config/factorio/modportal-api-key"
PAGE = ROOT / "publish/portal-description.md"
SUMMARY = ROOT / "publish/summary.txt"
RELEASE = ROOT / "dist/release"
GALLERY = ["C150-missing-loco", "C150-disconnected-loco", "F-after"]


def curl(url, fields, auth=True):
    args = ["curl", "-sS", "-X", "POST", url] + (["-H", "@-"] if auth else [])
    for name, value in fields:
        args += ["-F", f"{name}={value}"]
    header = f"Authorization: Bearer {KEY_FILE.read_text().strip()}\n" if auth else ""
    out = subprocess.run(args, input=header, capture_output=True, text=True, check=True).stdout
    try:
        result = json.loads(out)
    except json.JSONDecodeError:
        sys.exit(f"Unexpected answer from {url}: {out[:500]}")
    if result.get("error"):
        sys.exit(f"{url}: {result['error']} - {result.get('message')}")
    return result


def details():
    print(curl(f"{API}/edit_details", [("mod", MOD), ("description", f"<{PAGE}"), ("summary", f"<{SUMMARY}"),
                                       ("tags", "trains"), ("source_url", "https://github.com/Crosstowndonkey/factorio-train-path-check")]))


def main():
    if "--details" in sys.argv:
        return details()
    if "--first" not in sys.argv:
        sys.exit(__doc__)
    url = curl(f"{API}/init_publish", [("mod", MOD)])["upload_url"]
    print("2.0 build:", curl(url, [("file", f"@{RELEASE}/{MOD}_1.1.0.zip"), ("description", f"<{PAGE}"),
                                   ("category", "utilities"), ("license", "default_mit")], auth=False))
    url = curl(f"{API}/releases/init_upload", [("mod", MOD)])["upload_url"]
    print("2.1 build:", curl(url, [("file", f"@{RELEASE}/{MOD}_1.1.1.zip")], auth=False))
    details()
    images = []
    for name in GALLERY:
        url = curl(f"{API}/images/add", [("mod", MOD)])["upload_url"]
        images.append(curl(url, [("image", f"@{ROOT}/publish/gallery/{name}.png")], auth=False)["id"])
    curl(f"{API}/images/edit", [("mod", MOD), ("images", ",".join(images))])
    print(f"Gallery set. https://mods.factorio.com/mod/{MOD}")


if __name__ == "__main__":
    main()
