"""Create draft notes from the tagged build and the final DMG checksum."""
import hashlib
import plistlib
from release_version import release_version
import sys
from pathlib import Path

dist = Path("dist")
bundle = plistlib.loads((dist / "QuotaBar.app/Contents/Info.plist").read_bytes())
version = release_version(bundle)
if sys.argv[1:] != ["v" + version]:
    sys.exit("Expected the exact tag for the packaged app")
digest = hashlib.sha256((dist / "QuotaBar.dmg").read_bytes()).hexdigest()
if (dist / "QuotaBar.dmg.sha256").read_text().strip() != digest + "  QuotaBar.dmg":
    sys.exit("Checksum does not match the final disk image")
entry = Path("CHANGELOG.md").read_text().split("\n# ", 1)[0].strip()
title, body = entry.split("\n", 1)
if title != "# " + version or not body.strip():
    sys.exit("Add a matching version and release summary to CHANGELOG.md")
print(f"""## What's new in QuotaBar {version}

Build {bundle["CFBundleVersion"]} · Apple Silicon and Intel

{body.strip()}

## Install on macOS 14 or later

1. Download **QuotaBar.dmg** and **QuotaBar.dmg.sha256** below. The same installer supports Apple Silicon and Intel.
2. In the download folder run `shasum -a 256 -c QuotaBar.dmg.sha256`. Continue only if it prints `QuotaBar.dmg: OK`.
3. Open the disk image, drag QuotaBar into Applications and launch it from there.

Choose a service or review detected logins. Usage history stays on your Mac. Available readings depend on your provider and plan.

**SHA-256** for QuotaBar.dmg

```text
{digest}
```""")
