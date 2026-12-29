"""Read-only complement to brew outdated. Never download or install apps."""

import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET

CASKROOM = Path("/opt/homebrew/Caskroom")
FEEDS = {
    "Dropzone 5": "https://updates.aptonic.com/dz5/updates.xml",
    "Techtool Pro": "https://micromat.com/updates/pro_21/appcast.xml",
}


def fetch(url):
    return subprocess.check_output([
        "/usr/bin/curl", "-q", "-fsSL", "--proto", "=https", "--compressed",
        "--connect-timeout", "5", "--max-time", "30", url,
    ])


def installed(app):
    with (app / "Contents/Info.plist").open("rb") as f:
        info = plistlib.load(f)
    return str(info.get("CFBundleShortVersionString", "")), str(info.get("CFBundleVersion", ""))


def number(value):
    # Only compare dotted numbers. Ignore packaging suffixes and nonstandard versions.
    if not re.fullmatch(r"v?\d+(?:\.\d+)*", value):
        return None
    parts = [int(n) for n in value.lstrip("v").split(".")]
    while len(parts) > 1 and parts[-1] == 0:
        parts.pop()
    return tuple(parts)


def casks(receipts_only):
    catalog = {c["token"]: c for c in json.loads(fetch("https://formulae.brew.sh/api/cask.json"))}
    checked = 0
    for folder in sorted(CASKROOM.iterdir()):
        cask = catalog.get(folder.name)
        if not cask or not any("app" in a for a in cask["artifacts"]):
            continue
        # Brew skips the bundle entirely if the receipt already matches the catalog.
        receipt = folder / ".metadata/INSTALL_RECEIPT.json"
        if receipts_only and json.loads(receipt.read_bytes())["source"]["version"] != cask["version"]:
            continue
        target = cask["version"].split(",")[0]
        for link in folder.glob("*/*.app"):
            if not link.is_symlink() or not link.is_dir():
                continue
            current, build = installed(link)
            if not number(current) or not number(target):
                continue
            checked += 1
            if number(current) < number(target) and build != target:
                print(f"{link.name}: {current} -> {target} (Homebrew catalog; check in-app)")
    if not checked:
        raise ValueError("no comparable Homebrew app bundles")
    print(f"Compared {checked} numeric app versions with the Homebrew catalog.")


def latest_release(xml):
    # Sparkle 2 uses item elements; older appcasts put versions on the enclosure.
    versions = []
    for item in ET.fromstring(xml).findall("./channel/item"):
        enclosure = item.find("enclosure")
        if enclosure is None or item.findtext("{*}channel"):
            continue
        version = item.findtext("{*}shortVersionString") or enclosure.get(
            "{http://www.andymatuschak.org/xml-namespaces/sparkle}shortVersionString", ""
        )
        if number(version):
            versions.append(version)
    if not versions:
        raise ValueError("no numeric default-channel release")
    return max(versions, key=number)


def vendor(name, url):
    app = Path("/Applications") / (name + ".app")
    if not app.exists() or (app / "Contents/_MASReceipt/receipt").exists():
        return
    current, _ = installed(app)
    latest = latest_release(fetch(url))
    if not number(current):
        raise ValueError("unrecognized installed version")
    if number(current) < number(latest):
        print(f"{name}: {current} -> {latest} (update in the app)")


def bitwarden_upstream():
    # The releases feed also contains other clients and platform-specific fixes.
    releases = json.loads(subprocess.check_output([
        "gh", "api", "repos/bitwarden/clients/releases?per_page=50",
    ], timeout=20))
    versions = []
    for release in releases:
        match = re.fullmatch(r"desktop-v(\d+\.\d+\.\d+)", release["tag_name"])
        if not match or release["draft"] or release["prerelease"]:
            continue
        if any(asset["name"].endswith(".dmg") for asset in release["assets"]):
            versions.append(match[1])
    if not versions:
        raise ValueError("no stable macOS desktop release found")
    return max(versions, key=number)


def bitwarden():
    app = Path("/Applications/Bitwarden.app")
    if not (app / "Contents/_MASReceipt/receipt").is_file():
        return
    current, _ = installed(app)
    listing = json.loads(fetch(
        "https://itunes.apple.com/lookup?id=1352778147&country=sg&entity=macSoftware"
    ))
    store = next((item.get("version") for item in listing["results"]
                  if item.get("bundleId") == "com.bitwarden.desktop"), None)
    if not number(current) or not isinstance(store, str) or not number(store):
        raise ValueError("missing or invalid installed or Singapore App Store version")
    if number(current) < number(store):
        print(f"Bitwarden: {current} -> {store} (update in the Singapore App Store)")

    # A newer DMG is not an installable Store update or necessarily a security fix.
    upstream = bitwarden_upstream()
    if number(upstream) > max(number(current), number(store)):
        print(f"Bitwarden: Singapore App Store {store} trails upstream {upstream} "
              f"(installed {current}; informational only)")
        print(f"  https://github.com/bitwarden/clients/releases/tag/desktop-v{upstream}")


def rootshell():
    app = Path("/Applications/rootshell.app")
    if not app.exists():
        return
    current, build = installed(app)
    # Read the upstream cask as text, not the beta appcast or executable Ruby.
    cask = subprocess.check_output([
        "gh", "api", "repos/kitknox/homebrew-rootshell/contents/Casks/rootshell.rb",
        "--jq", ".content | @base64d",
    ], text=True, timeout=20)
    match = re.search(r'^\s*version "([\d.]+),(\d+)"', cask, re.M)
    if not match or not number(current) or not build.isdecimal() or not number(match[1]):
        raise ValueError("unrecognized version or build")
    latest, new_build = match.groups()
    if (number(current), int(build)) < (number(latest), int(new_build)):
        print(f"rootshell: {current} ({build}) -> {latest} ({new_build}) "
              "(upstream tap; review the flake pin and check in-app)")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--receipts-only", action="store_true",
                        help="only check casks whose receipt matches the catalog")
    args = parser.parse_args()
    checks = [("Homebrew", casks, (args.receipts_only,))]
    if not args.receipts_only:
        checks.extend((name, vendor, (name, url)) for name, url in FEEDS.items())
        checks.append(("Bitwarden", bitwarden, ()))
        checks.append(("rootshell", rootshell, ()))
    failed = False
    for name, check, params in checks:
        try:
            check(*params)
        except (OSError, ValueError, KeyError, ET.ParseError, plistlib.InvalidFileException,
                subprocess.SubprocessError) as error:
            print(f"{name}: check incomplete: {error}", file=sys.stderr)
            failed = True
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
