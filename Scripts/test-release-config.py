"""Exercise release policy with temporary copies of the updater fixture metadata."""
import base64
import json
import os
from pathlib import Path
import plistlib
import subprocess
import sys
import tempfile

source = Path(".derived/updateBuild/QuotaBar.app/Contents")
info = plistlib.loads((source / "Info.plist").read_bytes())
actions = Path("Resources/Metadata.appintents/extract.actionsdata")
metadata = json.loads((source / actions).read_bytes())
repo = "example/QuotaBar"
feed = f"https://github.com/{repo}/releases/latest/download/appcast.xml"

with tempfile.TemporaryDirectory() as folder:
    root = Path(folder) / "Contents"
    (root / actions).parent.mkdir(parents=True)
    (root / actions).write_bytes((source / actions).read_bytes())
    (root / "Frameworks").symlink_to((source / "Frameworks").resolve())

    def check(expected=None, **changes):
        (root / "Info.plist").write_bytes(plistlib.dumps({**info, **changes}))
        result = subprocess.run(
            [sys.executable, "Scripts/verify-bundle.py", folder, "distribution"],
            env={**os.environ, "GITHUB_REPOSITORY": repo}, capture_output=True, text=True)
        if expected is None:
            result.check_returncode()
        elif not result.returncode or expected not in result.stderr:
            raise SystemExit(f"Expected rejection for {expected}, got {result.stderr}")

    check("Update feed must match")
    check("Replace fixture settings", SUFeedURL=feed)
    info.update(SUFeedURL=feed, SUPublicEDKey=base64.b64encode(bytes(range(32))).decode())
    check()
    check("Unexpected bundle ID", CFBundleIdentifier="local.quotabar.tests")
    check("Invalid release suffix", QBReleaseSuffix="-rc.0")
    check("Invalid release suffix", QBReleaseSuffix="-rc.1/other")
    check(QBReleaseSuffix="")
    check("Invalid build number", CFBundleVersion="0")
    check("Invalid marketing version", CFBundleShortVersionString="0.24-beta")
    check("Expected HTTPS", SUFeedURL=feed.replace("https:", "http:"))
    check("Update feed must match", SUFeedURL=feed.replace(repo, "example/Other"))
    metadata["actions"]["RefreshQuota"]["authenticationPolicy"] = 0
    (root / actions).write_text(json.dumps(metadata))
    check("Missing shortcut or local authentication policy")
print("Release configuration checks passed")
