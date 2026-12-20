#!/usr/bin/env python3
"""Check the actual bundle before packaging or distribution testing."""
import base64
import json
from pathlib import Path
import plistlib
import sys
import re
from release_version import release_version
import os
from urllib.parse import urlsplit

def require(condition, message):
    if not condition:
        raise SystemExit(message)

root = Path(sys.argv[1]) / "Contents"
mode = sys.argv[2]
require(mode in ("standalone", "fixture", "distribution"), "Unknown packaging mode")
info = plistlib.loads((root / "Info.plist").read_bytes())
require(info.get("CFBundleIdentifier") == "local.quotabar.desktop", "Unexpected bundle ID")
require(info.get("CFBundleExecutable") == "QuotaBar", "Unexpected executable")
version = release_version(info)
require(re.fullmatch(r"[1-9][0-9]*", str(info.get("CFBundleVersion", ""))), "Invalid build number")
require(info.get("LSMinimumSystemVersion") in ("14", "14.0", "14.0.0"), "Check minimum macOS version")
metadata = json.loads((root / "Resources/Metadata.appintents/extract.actionsdata").read_bytes())
shortcuts = {s["actionIdentifier"] for s in metadata["autoShortcuts"] if s["phraseTemplates"]}
for name in ("PinnedQuota", "RefreshQuota"):
    action = metadata["actions"][name]
    require(name in shortcuts and action["isDiscoverable"] and action["authenticationPolicy"] == 2,
            "Missing shortcut or local authentication policy for " + name)
framework = root / "Frameworks/Sparkle.framework"
feed = info.get("SUFeedURL")
key = info.get("SUPublicEDKey")
if mode == "standalone":
    require(not framework.exists() and not feed and not key, "Unexpected updater in standalone build")
else:
    require((framework / "Sparkle").is_file(), "Missing Sparkle")
    url = urlsplit(feed or "")
    require(url.scheme == "https" and url.hostname and url.username is None and not url.fragment,
            "Expected HTTPS appcast")
    decoded = base64.b64decode(key or "", validate=True)
    require(len(decoded) == 32, "Expected 32-byte Sparkle public key")
    if mode == "distribution":
        repo = os.environ.get("GITHUB_REPOSITORY")
        if repo:
            require(feed == f"https://github.com/{repo}/releases/latest/download/appcast.xml",
                    "Update feed must match this release repository")
        require(any(decoded) and not url.hostname.endswith((".invalid", ".example", ".test", ".localhost")),
                "Replace fixture settings before distribution")
print(mode, version, "shortcut and updater configuration passed")
