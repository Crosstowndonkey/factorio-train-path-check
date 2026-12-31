#!/usr/bin/env python3
"""First publication of Train Path Check on the mod portal. Run tools/package.sh and tools/make_release.py first.
Reads the API key from ~/.config/factorio/modportal-api-key; it goes to curl through stdin, never the command line.
Usage: tools/publish.py --first    (the first publication only)
       tools/publish.py --update   (a new version: both zips, then the page text and the gallery)
       tools/publish.py --details  (the page text only)
       tools/publish.py --gallery  (the gallery only)"""
import hashlib, json, pathlib, subprocess, sys, urllib.request

ROOT = pathlib.Path(__file__).resolve().parent.parent
MOD = "train-path-check"
API = "https://mods.factorio.com/api/v2/mods"
KEY_FILE = pathlib.Path.home() / ".config/factorio/modportal-api-key"
PAGE = ROOT / "publish/portal-description.md"
SUMMARY = ROOT / "publish/summary.txt"
RELEASE = ROOT / "dist/release"
GALLERY = ["1-disconnected", "4-stuck-trains", "5-buttons-and-alert", "2-show-break", "3-full-stop"]
VERSIONS = ["1.4.0", "1.4.1"]  # Factorio 2.0, then 2.1 (tools/make_release.py)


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


def gallery():
    # The portal names each image by its SHA-1 and refuses one it already has, so reuse those.
    with urllib.request.urlopen(f"https://mods.factorio.com/api/mods/{MOD}/full") as answer:
        existing = {image["id"] for image in json.load(answer).get("images", [])}
    images = []
    for name in GALLERY:
        sha = hashlib.sha1((ROOT / f"publish/gallery/{name}.png").read_bytes()).hexdigest()
        if sha in existing:
            images.append(sha)
            continue
        url = curl(f"{API}/images/add", [("mod", MOD)])["upload_url"]
        images.append(curl(url, [("image", f"@{ROOT}/publish/gallery/{name}.png")], auth=False)["id"])
    curl(f"{API}/images/edit", [("mod", MOD), ("images", ",".join(images))])
    print(f"Gallery set. https://mods.factorio.com/mod/{MOD}")


def release(version):
    url = curl(f"{API}/releases/init_upload", [("mod", MOD)])["upload_url"]
    print(version, curl(url, [("file", f"@{RELEASE}/{MOD}_{version}.zip")], auth=False))


def main():
    if "--update" in sys.argv:
        for version in VERSIONS:
            release(version)
        details()
        return gallery()
    if "--gallery" in sys.argv:
        return gallery()
    if "--details" in sys.argv:
        return details()
    if "--first" not in sys.argv:
        sys.exit(__doc__)
    url = curl(f"{API}/init_publish", [("mod", MOD)])["upload_url"]
    print("2.0 build:", curl(url, [("file", f"@{RELEASE}/{MOD}_{VERSIONS[0]}.zip"), ("description", f"<{PAGE}"),
                                   ("category", "utilities"), ("license", "default_mit")], auth=False))
    release(VERSIONS[1])
    details()
    gallery()


if __name__ == "__main__":
    main()
