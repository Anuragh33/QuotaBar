#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
mkdir -p "$tmp/QuotaBar.app/Contents"
plist="$tmp/QuotaBar.app/Contents/Info.plist"
cp dist/QuotaBar.app/Contents/Info.plist "$plist"
cp dist/QuotaBar.dmg "$tmp/"
(cd dist && shasum -a 256 -c QuotaBar.dmg.sha256)
tag=$(python3 Scripts/release_version.py "$plist")
swift -e 'import CryptoKit
let key = Curve25519.Signing.PrivateKey()
print(key.rawRepresentation.base64EncodedString())
print(key.publicKey.rawRepresentation.base64EncodedString())' > "$tmp/keys"
plutil -insert SUPublicEDKey -string "$(tail -1 "$tmp/keys")" "$plist"
plutil -insert SUFeedURL -string https://github.com/example/QuotaBar/releases/latest/download/appcast.xml "$plist"
signer=.derived/SourcePackages/artifacts/sparkle/Sparkle/bin/sign_update
sig=$(head -1 "$tmp/keys" | "$signer" --ed-key-file - -p "$tmp/QuotaBar.dmg")
swiftc -swift-version 6 Scripts/appcast.swift -o "$tmp/feed"
"$tmp/feed" "$tmp" example/QuotaBar "$tag" "$sig"
cp dist/QuotaBar.dmg.sha256 "$tmp/"
python3 Scripts/release-notes.py "$tag" > "$tmp/release-notes.md"
python3 Scripts/check-assets.py "$tmp" example/QuotaBar "$tag"
python3 - "$tmp" "$tag" <<'CHECK'
from pathlib import Path
import subprocess, sys
import xml.etree.ElementTree as ET
path = Path(sys.argv[1]) / "appcast.xml"
original = path.read_bytes()
for field, value in [("version", "999999"), ("minimumSystemVersion", "99.0"), ("channel", "unexpected")]:
    root = ET.fromstring(original)
    item = root.find("channel/item")
    key = "{http://www.andymatuschak.org/xml-namespaces/sparkle}" + field
    node = item.find(key)
    if node is None:
        node = ET.SubElement(item, key)
    node.text = value
    path.write_bytes(ET.tostring(root))
    result = subprocess.run([sys.executable, "Scripts/check-assets.py", sys.argv[1],
                             "example/QuotaBar", sys.argv[2]], capture_output=True, text=True)
    if result.returncode == 0 or "Wrong update " + field not in result.stderr:
        raise SystemExit("Failed rejection check for " + field + result.stderr)
path.write_bytes(original)
print("Mismatched build, macOS requirement and channel rejected")
CHECK
if python3 Scripts/check-assets.py "$tmp" example/Other "$tag"; then exit 1; fi
printf 'Wrong release' > "$tmp/release-notes.md"
if python3 Scripts/check-assets.py "$tmp" example/QuotaBar "$tag"; then exit 1; fi
python3 - "$tmp" "$tag" <<'PY'
import sys, pathlib, xml.etree.ElementTree as ET
p = pathlib.Path(sys.argv[1])
item = ET.parse(p/'appcast.xml').find('channel/item/enclosure')
assert item.get('url') == f'https://github.com/example/QuotaBar/releases/download/{sys.argv[2]}/QuotaBar.dmg'
assert int(item.get('length')) == (p/'QuotaBar.dmg').stat().st_size
PY
if [[ "$tag" == *-rc.* ]]; then
  stable="${tag%-rc.*}"
  if "$tmp/feed" "$tmp" example/QuotaBar "$stable" "$sig"; then exit 1; fi
  plutil -remove QBReleaseSuffix "$plist"
  "$tmp/feed" "$tmp" example/QuotaBar "$stable" "$sig"
  if grep -q 'sparkle:channel' "$tmp/appcast.xml"; then exit 1; fi
  cp dist/QuotaBar.app/Contents/Info.plist "$plist"
  plutil -insert SUPublicEDKey -string "$(tail -1 "$tmp/keys")" "$plist"
  plutil -insert SUFeedURL -string https://github.com/example/QuotaBar/releases/latest/download/appcast.xml "$plist"
fi
if "$tmp/feed" "$tmp" example/QuotaBar v0.0.0 "$sig"; then exit 1; fi
printf x >> "$tmp/QuotaBar.dmg"
if "$tmp/feed" "$tmp" example/QuotaBar "$tag" "$sig"; then exit 1; fi
if (cd "$tmp" && shasum -a 256 -c "$OLDPWD/dist/QuotaBar.dmg.sha256"); then exit 1; fi
echo "Appcast and tamper checks passed"
