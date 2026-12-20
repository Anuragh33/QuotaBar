"""Validate the final GitHub release files together without network access."""
import base64
import hashlib
import re
import plistlib
from release_version import release_version
import sys
import xml.etree.ElementTree as ET
from pathlib import Path


def require(valid, message):
    if not valid:
        raise SystemExit(message)


if len(sys.argv) != 4:
    sys.exit("Usage: check-assets.py DIRECTORY OWNER/REPOSITORY vVERSION")
folder = Path(sys.argv[1])
repo, tag = sys.argv[2:]
require(re.fullmatch(r"[A-Za-z0-9-]+/[A-Za-z0-9_.-]+", repo), "Invalid repository")
require(re.fullmatch(r"v[0-9]+\.[0-9]+\.[0-9]+(?:-rc\.[1-9][0-9]*)?", tag), "Invalid tag")
version = tag[1:]
info = plistlib.loads((folder / "QuotaBar.app/Contents/Info.plist").read_bytes())
require(release_version(info) == version, "Wrong packaged version")
build = str(info.get("CFBundleVersion", ""))
minimum = info.get("LSMinimumSystemVersion")
require(re.fullmatch(r"[1-9][0-9]*", build), "Invalid packaged build")
require(minimum in ("14", "14.0", "14.0.0"), "Unexpected macOS requirement")
require(info.get("SUFeedURL") == f"https://github.com/{repo}/releases/latest/download/appcast.xml",
        "The packaged feed points at another repository")
dmg = folder / "QuotaBar.dmg"
for file in (dmg, folder / "QuotaBar.dmg.sha256", folder / "appcast.xml", folder / "release-notes.md"):
    require(file.is_file() and not file.is_symlink() and file.stat().st_size, f"Invalid asset {file}")
digest = hashlib.sha256()
with dmg.open("rb") as stream:
    for block in iter(lambda: stream.read(1024 * 1024), b""):
        digest.update(block)
checksum = digest.hexdigest()
require((folder / "QuotaBar.dmg.sha256").read_text().strip() == checksum + "  QuotaBar.dmg",
        "Wrong installer checksum")
notes = (folder / "release-notes.md").read_text()
require(notes.startswith(f"## What's new in QuotaBar {version}\n") and f"\n{checksum}\n" in notes
        and f"\nBuild {build} · " in notes,
        "Release notes do not match this installer")
root = ET.parse(folder / "appcast.xml").getroot()
require(root.tag == "rss" and len(root.findall("channel")) == 1, "Expected one RSS channel")
items = root.findall("./channel/item")
require(len(items) == 1, "Expected one update")
item = items[0]
ns = "{http://www.andymatuschak.org/xml-namespaces/sparkle}"
channels = [node.text for node in item.findall(ns + "channel")]
require(channels == (["beta"] if "-rc." in tag else []), "Wrong update channel")
for field, expected in [("version", build), ("shortVersionString", version), ("minimumSystemVersion", minimum)]:
    require([node.text for node in item.findall(ns + field)] == [expected], f"Wrong update {field}")
require(len(item.findall("enclosure")) == 1, "Expected one download")
entry = item.find("enclosure")
require(entry.get("url") == f"https://github.com/{repo}/releases/download/{tag}/QuotaBar.dmg",
        "Wrong download URL")
require(entry.get("length") == str(dmg.stat().st_size), "Wrong installer size")
require(len(base64.b64decode(entry.get(ns + "edSignature", ""), validate=True)) == 64,
        "Missing or malformed Sparkle signature")
print(f"Verified release assets for {repo} {tag}")
