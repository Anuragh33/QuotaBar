"""Keep CFBundleShortVersionString numeric and bind release tags to the packaged build."""
import plistlib
import re
import sys
from pathlib import Path


def release_version(info):
    version = info.get("CFBundleShortVersionString", "")
    suffix = info.get("QBReleaseSuffix", "")
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+", version):
        sys.exit("Invalid marketing version")
    if not re.fullmatch(r"(?:-rc\.[1-9][0-9]*)?", suffix):
        sys.exit("Invalid release suffix")
    return version + suffix


if __name__ == "__main__":
    info = plistlib.loads(Path(sys.argv[1]).read_bytes())
    print("v" + release_version(info))
